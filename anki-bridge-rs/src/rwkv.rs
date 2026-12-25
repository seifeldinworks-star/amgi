//! The RWKV network at work on the open collection: whether it beats FSRS, what
//! it expects of each card now, and when a card should come back.
//!
//! Its memory is kept while the app runs and only follows what changed today.
//! Once a day, or when the past itself changed, it starts over and has to prove
//! itself again. Going through all past answers takes seconds, so the memory of
//! a few days ago is also kept in a file, and only the answers since are new.
//! Nobody waits for that: until it is done, FSRS sets the dates. Changes nothing
//! in the collection: a date is only saved when the card is answered with it.

use crate::aux::{error, query, rows, timing, ErrorKind};
use crate::memory_trial::name;
use crate::study_log::{self, kept, Entry, Home, Part};
use anki::backend::Backend;
use anki::scheduler::fsrs::memory_state::OTHER_INTERVAL;
use anki_proto::deck_config::UpdateDeckConfigsRequest;
use anki_proto::scheduler::scheduling_state::{filtered, Kind};
use anki_proto::scheduler::SchedulingState;
use memory_layers::duel::{self, Contest, Duel, Outcome, Promise};
use memory_layers::rwkv::{Before, Curve, Model, Replay, Review};
use memory_layers::trial::Verdict;
use prost::Message;
use serde::Deserialize;
use serde_json::{json, Map, Value};
use std::collections::{HashMap, HashSet};
use std::path::Path;
use std::sync::{Arc, Mutex, MutexGuard, PoisonError};
use std::thread;
use std::time::{SystemTime, UNIX_EPOCH};

/// Only held for moments, since a card may be waiting.
static ENGINE: Mutex<Option<Engine>> = Mutex::new(None);
/// Held by whoever goes through the answers, so that nobody else does it too.
static START: Mutex<()> = Mutex::new(());
/// What the engine was last asked to work with, also while it gets ready.
static FILES: Mutex<Option<Request>> = Mutex::new(None);

#[derive(Clone, Deserialize)]
struct Request {
    /// The path of the weight file.
    weights: String,
    /// The path of the file that keeps the memory for the next time. Each
    /// collection needs one of its own.
    memory: String,
}

/// Gets the engine ready, so that it can set the dates of the cards that are
/// answered from now on.
pub fn start(backend: &Backend, input: &[u8]) -> Result<Vec<u8>, Vec<u8>> {
    ready(backend, decode(input)?).map(|_| Vec::new())
}

/// Tests on past answers whether RWKV predicts better than FSRS, and if so
/// says what it expects of each card now.
pub fn duel(backend: &Backend, input: &[u8]) -> Result<Vec<u8>, Vec<u8>> {
    let mut engine = ready(backend, decode(input)?)?;
    let mut response = engine.as_mut().map(Engine::response).unwrap_or_default();
    let is_on = query(backend, "select cast(val as text) = 'true' from config where key = 'fsrs'", json!([]))?;
    response["isFsrsOn"] = json!(rows::<(i64,)>(&is_on)?.first().is_some_and(|row| row.0 != 0));
    Ok(response.to_string().into_bytes())
}

/// The engine as it is after the last answer.
fn ready(backend: &Backend, files: Request) -> Result<MutexGuard<'static, Option<Engine>>, Vec<u8>> {
    let find = || -> Result<_, Vec<u8>> {
        let mut engine = lock(&ENGINE);
        Ok(current(&mut engine, backend, &files.weights)?.is_some().then_some(engine))
    };
    *lock(&FILES) = Some(files.clone());
    // The past may change on the way, as when a sync ends.
    loop {
        if let Some(engine) = find()? {
            return Ok(engine);
        }
        let _start = lock(&START);
        // Somebody else may just have done it.
        if let Some(engine) = find()? {
            return Ok(engine);
        }
        *lock(&ENGINE) = None;
        let engine = Engine::start(backend, &files)?;
        *lock(&ENGINE) = Some(engine);
    }
}

/// The engine after the answers of today. None while it is not ready: before it
/// has gone through the answers, and when the past is another one now.
fn current<'a>(
    engine: &'a mut Option<Engine>, backend: &Backend, weights: &str,
) -> Result<Option<&'a mut Engine>, Vec<u8>> {
    let Some(engine) = engine.as_mut().filter(|engine| engine.weights == weights) else { return Ok(None) };
    if engine.past != Past::of(backend)? {
        return Ok(None);
    }
    engine.follow(&log(backend, &engine.past, Part::Since(engine.past.end))?);
    Ok(Some(engine))
}

fn lock<T>(mutex: &Mutex<T>) -> MutexGuard<'_, T> {
    mutex.lock().unwrap_or_else(PoisonError::into_inner)
}

#[derive(Deserialize)]
struct StatesRequest {
    weights: String,
    card: i64,
    /// How long the answer took, in milliseconds. None before it is given.
    taken: Option<u32>,
}

/// What each button does to a card, as `SchedulingStates` with the days of
/// RWKV. The options of the deck count as always: its desired retention, steps
/// and limits. Empty while RWKV does not set the dates: before it has gone
/// through the answers, when it is not proven to be better at it, for cards
/// whose past it does not know, and when FSRS is off.
pub fn states(backend: &Backend, input: &[u8]) -> Result<Vec<u8>, Vec<u8>> {
    let request: StatesRequest = decode(input)?;
    let mut engine = lock(&ENGINE);
    let Some(engine) = current(&mut engine, backend, &request.weights)? else { return Ok(Vec::new()) };
    if !engine.sets_dates() {
        return Ok(Vec::new());
    }
    let Some(card) = engine.card(backend, request.card)? else { return Ok(Vec::new()) };
    let taken = request.taken.unwrap_or(engine.usual_time);
    let mut is_fsrs_on = false;
    let states = backend.scheduling_states_with_intervals(request.card, |retention, longest_secs| {
        is_fsrs_on = true;
        Some(engine.waits(Review { taken: taken.min(longest_secs * 1000), ..card }, retention))
    });
    let mut states = states.map_err(|e| error(ErrorKind::InvalidInput, format!("{e:?}")))?;
    if !is_fsrs_on {
        return Ok(Vec::new());
    }
    if let Some(signed) = Signature::of(backend, request.card)?.and_then(|it| it.signed()) {
        for state in [&mut states.again, &mut states.hard, &mut states.good, &mut states.easy].into_iter().flatten() {
            if !is_cramming(state) {
                state.custom_data = Some(signed.clone());
            }
        }
    }
    Ok(states.encode_to_vec())
}

/// Such an answer moves no date.
fn is_cramming(state: &SchedulingState) -> bool {
    matches!(&state.kind, Some(Kind::Filtered(state)) if matches!(state.kind, Some(filtered::Kind::Preview(_))))
}

// MARK: - Who set the date

/// Under this key the custom data of a card has the number of its answers when
/// RWKV last set its date. After any other answer the number no longer fits,
/// wherever that was given.
const SIGNATURE: &str = "rwkv";
/// More does not fit into the custom data.
const LONGEST_CUSTOM_DATA: usize = 100;

/// What a card says about its date.
struct Signature {
    answers: i64,
    is_in_review: bool,
    /// None if somebody else wrote something there that is no object.
    custom_data: Option<Map<String, Value>>,
}

impl Signature {
    fn of(backend: &Backend, card: i64) -> Result<Option<Self>, Vec<u8>> {
        let found = query(backend, "select reps, type, data from cards where id = ?", json!([card]))?;
        Ok(rows::<(i64, i64, String)>(&found)?.pop().map(|(answers, kind, data)| {
            let data: Value = serde_json::from_str(&data).unwrap_or_default();
            let custom_data = data["cd"].as_str().filter(|text| !text.is_empty()).unwrap_or("{}");
            Self { answers, is_in_review: kind == 2, custom_data: serde_json::from_str(custom_data).ok() }
        }))
    }

    /// The custom data once RWKV has set the next date. None if it does not fit.
    fn signed(self) -> Option<String> {
        let mut data = self.custom_data?;
        data.insert(SIGNATURE.into(), json!(self.answers + 1));
        Some(Value::Object(data).to_string()).filter(|data| data.len() <= LONGEST_CUSTOM_DATA)
    }

    fn is_by_rwkv(&self) -> bool {
        self.custom_data.as_ref().and_then(|data| data.get(SIGNATURE)?.as_i64()) == Some(self.answers)
    }
}

/// The engine that set the date of a card. None if it has no date from an
/// answer, or if the date was moved since.
fn date_by(backend: &Backend, card: i64) -> Result<Option<&'static str>, Vec<u8>> {
    let moved = query(backend, "select ease = 0 from revlog where cid = ? order by id desc limit 1", json!([card]))?;
    let is_moved = rows::<(i64,)>(&moved)?.first().is_none_or(|row| row.0 != 0);
    let signature = Signature::of(backend, card)?.filter(|it| it.is_in_review && !is_moved);
    Ok(signature.map(|it| if it.is_by_rwkv() { "rwkv" } else { "fsrs" }))
}

// MARK: - Looking at cards

/// The chance at which a card counts as fading.
const FADING: f64 = 0.9;

#[derive(Deserialize)]
struct CardRequest {
    weights: String,
    card: i64,
}

/// What RWKV knows about one card. Empty while it is not ready or not proven,
/// and for cards whose past it does not know.
pub fn card(backend: &Backend, input: &[u8]) -> Result<Vec<u8>, Vec<u8>> {
    let request: CardRequest = decode(input)?;
    let mut engine = lock(&ENGINE);
    let Some(engine) = current(&mut engine, backend, &request.weights)? else { return Ok(Vec::new()) };
    if !engine.sets_dates() && !engine.knows() {
        return Ok(Vec::new());
    }
    let Some(card) = engine.card(backend, request.card)? else { return Ok(Vec::new()) };
    let recall = if engine.knows() { engine.recall().get(&request.card).copied() } else { None };
    let curve = engine.replay.since(card.card).filter(|_| engine.sets_dates()).map(|(answered, curve)| {
        let (since, lasts) = ((now() - answered).max(0) as f64 / 86_400_000.0, curve.days(FADING));
        let span = (lasts * 2.0).max(since).max(7.0);
        json!({ "since": since, "lasts": lasts, "span": span, "recall": points(&curve, span) })
    });
    Ok(json!({ "recall": recall, "curve": curve, "dateBy": date_by(backend, request.card)? }).to_string().into_bytes())
}

/// The chance over `span` days. The steps widen with the days, as a card is
/// forgotten fastest right after the answer.
fn points(curve: &Curve, span: f64) -> Vec<f64> {
    const STEPS: usize = 40;
    (0..=STEPS).map(|step| curve.recall(span * (step as f64 / STEPS as f64).powi(2))).collect()
}

#[derive(Deserialize)]
struct FadingRequest {
    weights: String,
    cards: Vec<i64>,
}

/// How fast a weak, a usual and a strong one of these cards fade: a quarter, half
/// and three quarters of them last no longer. Empty unless RWKV sets the dates.
pub fn fading(backend: &Backend, input: &[u8]) -> Result<Vec<u8>, Vec<u8>> {
    let request: FadingRequest = decode(input)?;
    let mut engine = lock(&ENGINE);
    let engine = current(&mut engine, backend, &request.weights)?.filter(|engine| engine.sets_dates());
    let Some(engine) = engine else { return Ok(Vec::new()) };
    let curves = request.cards.iter().filter_map(|id| engine.replay.since(*engine.numbers.cards.0.get(id)?));
    let mut curves: Vec<(f64, Curve)> = curves.map(|(_, curve)| (curve.days(FADING), curve)).collect();
    if curves.is_empty() {
        return Ok(Vec::new());
    }
    curves.sort_by(|a, b| a.0.total_cmp(&b.0));
    let chosen = [0.25, 0.5, 0.75].map(|share| curves[(curves.len() as f64 * share) as usize]);
    let span = (chosen[1].0 * 3.0).clamp(7.0, 365.0);
    let lines = chosen.map(|(lasts, curve)| json!({ "lasts": lasts, "recall": points(&curve, span) }));
    Ok(json!({ "span": span, "lines": lines }).to_string().into_bytes())
}

// MARK: - New deck options

/// Upstream's deck config service, by number because its methods are private.
const UPDATE_DECK_CONFIGS: (u32, u32) = (11, 7);

/// How each card is forgotten since its last answer, while its deck gets new
/// options.
static SINCE: Mutex<Option<HashMap<i64, Curve>>> = Mutex::new(None);

/// Runs a method of upstream. When cards get new dates because the options of
/// their deck changed, those come from RWKV as well.
pub fn run_upstream(backend: &Backend, service: u32, method: u32, input: &[u8]) -> Result<Vec<u8>, Vec<u8>> {
    let reschedules = (service, method) == UPDATE_DECK_CONFIGS
        && UpdateDeckConfigsRequest::decode(input).is_ok_and(|request| request.fsrs && request.fsrs_reschedule);
    if !reschedules {
        return backend.run_service_method(service, method, input);
    }
    OTHER_INTERVAL.get_or_init(|| {
        |card, retention| {
            lock(&SINCE).as_ref()?.get(&card).map(|curve| curve.days(f64::from(retention)) as f32)
        }
    });
    let since = since_last_answers(backend).ok();
    *lock(&SINCE) = since;
    let result = backend.run_service_method(service, method, input);
    *lock(&SINCE) = None;
    result
}

/// Empty while FSRS sets the dates. Waits for an engine that is getting ready:
/// all the dates of a deck are at stake here.
fn since_last_answers(backend: &Backend) -> Result<HashMap<i64, Curve>, Vec<u8>> {
    let files = lock(&FILES).clone().filter(|files| Path::new(&files.weights).exists());
    let Some(files) = files else { return Ok(HashMap::new()) };
    let engine = ready(backend, files)?;
    let Some(engine) = engine.as_ref().filter(|engine| engine.sets_dates()) else { return Ok(HashMap::new()) };
    let places: HashMap<i64, usize> =
        engine.numbers.cards.0.iter().map(|(id, place)| (*id, *place as usize)).collect();
    let log = log(backend, &engine.past, Part::Since(0))?;
    let mut answers: HashMap<u32, usize> = HashMap::new();
    for (_, card) in kept(&places, log.iter().map(|(entry, _)| entry)) {
        *answers.entry(card).or_default() += 1;
    }
    let since = engine.numbers.cards.0.iter().filter_map(|(id, card)| {
        let (_, curve) = engine.replay.since(*card)?;
        (answers.get(card) == Some(&engine.replay.answers(*card))).then_some((*id, curve))
    });
    Ok(since.collect())
}

struct Engine {
    weights: String,
    past: Past,
    duel: Duel,
    replay: Replay,
    numbers: Numbers,
    /// An answer of each card that has been answered, by its id.
    cards: HashMap<i64, Review>,
    /// What happened today, with what it takes to forget it again.
    today: Vec<(Logged, Option<Before>)>,
    /// What it expected of every card this morning, and when it was asked.
    morning: Option<(i64, HashMap<i64, f32>)>,
    /// Half of all answers took longer, in milliseconds.
    usual_time: u32,
}

/// The answers before today, by which the engine notices that it has to start
/// over: on a new day, after a sync, in another collection, or when other
/// answers count.
#[derive(PartialEq)]
struct Past {
    /// In milliseconds.
    end: i64,
    mark: (i64, f64),
    /// "Ignore reviews before a date" in the options of a deck, in
    /// milliseconds.
    ignored_before: HashMap<i64, i64>,
}

impl Past {
    fn of(backend: &Backend) -> Result<Self, Vec<u8>> {
        let end = (timing(backend)?.next_day_at - 86_400) * 1000;
        let mark = study_log::mark(backend, end)?;
        let options = backend.deck_options().map_err(|e| error(ErrorKind::InvalidInput, format!("{e:?}")))?;
        let ignored = options.iter().filter(|deck| deck.ignored_before > 0);
        Ok(Self { end, mark, ignored_before: ignored.map(|deck| (deck.id, deck.ignored_before)).collect() })
    }

    /// The number of the day after it, which stays the same from then on.
    fn today(&self) -> i32 {
        self.end.div_euclid(86_400_000) as i32
    }
}

impl Engine {
    /// Takes seconds the first time.
    fn start(backend: &Backend, files: &Request) -> Result<Self, Vec<u8>> {
        let past = Past::of(backend)?;
        let model = std::fs::read(&files.weights)
            .map_err(|e| error(ErrorKind::IoError, format!("aux: reading the weights: {e}")))?;
        let model = Model::read(&model)
            .ok_or_else(|| error(ErrorKind::InvalidInput, "aux: this is no RWKV weight file".into()))?;
        let log = log(backend, &past, Part::Since(0))?;
        let mut numbers = Numbers::default();
        let reviews: Vec<Review> = log.iter().map(|row| numbers.review(row, past.today())).collect();
        let places = numbers.cards.0.iter().map(|(id, place)| (*id, *place as usize)).collect();
        let known = kept(&places, log.iter().map(|(entry, _)| entry));
        let cards = known.iter().map(|(place, _)| (log[*place].0.card, reviews[*place])).collect();
        let reviews: Vec<Review> = known.into_iter().map(|(place, _)| reviews[place]).collect();
        let saved = std::fs::read(&files.memory).ok();
        let Outcome { duel, replay, to_save } = duel::run(&reviews, Arc::new(model), past.today(), saved.as_deref());
        if let Some(to_save) = to_save {
            // Without it the next start only takes longer.
            _ = replace(&files.memory, &to_save);
        }
        let mut times: Vec<u32> = reviews.iter().map(|review| review.taken).collect();
        times.sort_unstable();
        let usual_time = times.get(times.len() / 2).copied().unwrap_or_default();
        let weights = files.weights.clone();
        Ok(Self { weights, past, duel, replay, numbers, cards, today: Vec::new(), morning: None, usual_time })
    }

    fn knows(&self) -> bool {
        self.duel.known.verdict == Verdict::Passed
    }

    fn sets_dates(&self) -> bool {
        self.duel.dates.verdict == Verdict::Passed
    }

    /// Learns what was answered today and forgets what was taken back.
    fn follow(&mut self, today: &[Logged]) {
        let same = self.today.iter().zip(today).take_while(|((known, _), row)| known.0.time == row.0.time).count();
        for (_, before) in self.today.drain(same..).rev() {
            if let Some(before) = before {
                self.replay.undo(before);
            }
        }
        for row in &today[same..] {
            let review = self.numbers.review(row, self.past.today());
            let entry = &row.0;
            let counts = entry.is_answer() && (entry.is_learning() || self.replay.answers(review.card) > 0);
            let before = counts.then(|| {
                self.cards.insert(entry.card, review);
                self.replay.learn(&review)
            });
            self.today.push((*row, before));
        }
    }

    /// The card as it would be answered now. None if there are answers that the
    /// replay has not seen like this, as after a reset today.
    fn card(&mut self, backend: &Backend, id: i64) -> Result<Option<Review>, Vec<u8>> {
        let home = query(
            backend,
            "select nid, case odid when 0 then did else odid end, type from cards where id = ?",
            json!([id]),
        )?;
        let Some(&(note, deck, kind)) = rows::<(i64, i64, i64)>(&home)?.first() else { return Ok(None) };
        let entry = Entry { time: now(), card: id, ..Entry::default() };
        let review = self.numbers.review(&(entry, Home { note, deck }), self.past.today());
        let log = log(backend, &self.past, Part::Card(id))?;
        let known = kept(&HashMap::from([(id, 0)]), log.iter().map(|(entry, _)| entry)).len();
        Ok((known == self.replay.answers(review.card) && (known > 0 || kind == 0)).then_some(review))
    }

    /// The days until the chance has fallen to `retention`, for each button. A
    /// worse button never waits longer.
    fn waits(&mut self, card: Review, retention: f32) -> [f32; 4] {
        let [again, hard, good, easy] = [1, 2, 3, 4]
            .map(|rating| self.replay.curve(&Review { rating, ..card }).days(f64::from(retention)) as f32);
        let hard = hard.min(good);
        [again.min(hard), hard, good, easy.max(good)]
    }

    /// The chance for each card to be recalled now. As tested: what today was
    /// like says nothing about the other cards yet.
    fn recall(&mut self) -> HashMap<i64, f32> {
        const HOUR: i64 = 3_600_000;
        if self.morning.as_ref().is_none_or(|(asked, _)| now() - asked > HOUR) {
            let today: Vec<Logged> = self.today.iter().map(|(row, _)| *row).collect();
            self.follow(&[]);
            self.morning = Some((now(), self.ask(self.cards.iter().map(|(id, last)| (*id, *last)).collect())));
            self.follow(&today);
        }
        let studied: HashSet<i64> = self.today.iter().map(|((entry, _), _)| entry.card).collect();
        let studied = studied.into_iter().filter_map(|id| Some((id, *self.cards.get(&id)?))).collect();
        let mut recall = self.morning.as_ref().map(|(_, recall)| recall.clone()).unwrap_or_default();
        recall.extend(self.ask(studied));
        recall
    }

    /// Asks about cards by their latest answers. Those it does not know are left out.
    fn ask(&self, mut cards: Vec<(i64, Review)>) -> HashMap<i64, f32> {
        cards.retain(|(_, last)| self.replay.answers(last.card) > 0);
        let (day, time) = (self.past.today(), now());
        let ask = |cards: &[(i64, Review)]| -> Vec<(i64, f32)> {
            let ask = |last: &Review| self.replay.expected(&Review { day, time, taken: 0, ..*last });
            cards.iter().map(|(id, last)| (*id, ask(last))).collect()
        };
        let share = cards.len().div_ceil(thread::available_parallelism().map_or(1, |count| count.get())).max(64);
        thread::scope(|scope| {
            let parts: Vec<_> = cards.chunks(share).map(|part| scope.spawn(move || ask(part))).collect();
            parts.into_iter().flat_map(|part| part.join().unwrap_or_default()).collect()
        })
    }

    fn response(&mut self) -> Value {
        let recall = if self.knows() { self.recall() } else { HashMap::new() };
        let contest = |contest: &Contest| {
            let (gain, checks) = (contest.gain, contest.checks);
            json!({
                "gain": [gain.share, gain.low, gain.high],
                "periods": contest.periods,
                "checks": [checks.is_enough, checks.is_better, checks.is_steady, checks.is_current],
                "verdict": name(contest.verdict),
            })
        };
        let promises = |promises: &[Promise]| -> Value {
            promises.iter().map(|it| json!({ "answers": it.answers, "promised": it.promised, "recalled": it.recalled })).collect()
        };
        let Duel { predictions, days, known, dates, coming_back: back, sure, promises: kept } = &self.duel;
        json!({
            "predictions": predictions,
            "days": days,
            "known": contest(known),
            "dates": contest(dates),
            "comingBack": { "answers": back.answers, "recalled": back.recalled, "fsrs": back.fsrs, "rwkv": back.rwkv },
            "sure": { "answers": sure.answers, "recalled": sure.recalled, "holds": sure.holds },
            "promises": { "fsrs": promises(&kept.fsrs), "rwkv": promises(&kept.rwkv) },
            "cards": recall.keys().collect::<Vec<_>>(),
            "recall": recall.values().collect::<Vec<_>>(),
        })
    }
}

// MARK: - The study log

type Logged = (Entry, Home);

/// Leaves out what the deck of a card ignores.
fn log(backend: &Backend, past: &Past, part: Part) -> Result<Vec<Logged>, Vec<u8>> {
    let mut log = study_log::of_known_cards(backend, past.end / 1000 + 86_400, part)?;
    log.retain(|(entry, home)| past.ignored_before.get(&home.deck).is_none_or(|before| entry.time >= *before));
    Ok(log)
}

/// Cards, notes and decks by numbers without gaps, as the network wants them.
#[derive(Default)]
struct Numbers {
    cards: Places,
    notes: Places,
    decks: Places,
}

#[derive(Default)]
struct Places(HashMap<i64, u32>);

impl Places {
    fn number(&mut self, id: i64) -> u32 {
        let next = self.0.len() as u32;
        *self.0.entry(id).or_insert(next)
    }
}

impl Numbers {
    fn review(&mut self, (entry, home): &Logged, today: i32) -> Review {
        Review {
            card: self.cards.number(entry.card),
            note: self.notes.number(home.note),
            deck: self.decks.number(home.deck),
            day: today - entry.days_ago,
            time: entry.time,
            taken: entry.taken.clamp(0, i64::from(u32::MAX)) as u32,
            rating: entry.rating(),
        }
    }
}

/// Never leaves half a file behind.
fn replace(path: &str, bytes: &[u8]) -> std::io::Result<()> {
    let new = Path::new(path).with_extension("new");
    std::fs::write(&new, bytes)?;
    std::fs::rename(new, path)
}

fn now() -> i64 {
    SystemTime::now().duration_since(UNIX_EPOCH).map_or(0, |now| now.as_millis() as i64)
}

fn decode<'a, T: Deserialize<'a>>(input: &'a [u8]) -> Result<T, Vec<u8>> {
    serde_json::from_slice(input).map_err(|e| error(ErrorKind::JsonError, format!("aux: decoding request: {e}")))
}

#[cfg(test)]
mod tests {
    use super::*;

    fn signature(answers: i64, custom_data: &str) -> Signature {
        Signature { answers, is_in_review: true, custom_data: serde_json::from_str(custom_data).ok() }
    }

    #[test]
    fn a_signature_fits_only_until_the_next_answer() {
        let signed = signature(6, r#"{"other":1}"#).signed().unwrap();
        assert_eq!(serde_json::from_str::<Value>(&signed).unwrap(), json!({ "other": 1, "rwkv": 7 }));
        assert!(signature(7, &signed).is_by_rwkv());
        assert!(!signature(8, &signed).is_by_rwkv());
        assert!(!signature(0, "{}").is_by_rwkv());
    }

    #[test]
    fn what_others_wrote_into_a_card_stays() {
        let long = json!({ "other": "x".repeat(80) }).to_string();
        assert_eq!(signature(1, &long).signed(), None);
        assert_eq!(signature(1, "[1]").signed(), None);
    }

    #[test]
    fn the_file_is_replaced_as_a_whole() {
        let folder = tempfile::tempdir().unwrap();
        let path = folder.path().join("memory.bin");
        let path = path.to_str().unwrap();
        for bytes in [b"first".as_slice(), b"second"] {
            replace(path, bytes).unwrap();
            assert_eq!(std::fs::read(path).unwrap(), bytes);
        }
        assert_eq!(std::fs::read_dir(folder.path()).unwrap().count(), 1);
    }
}
