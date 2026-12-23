//! The RWKV network at work on the open collection: whether it beats FSRS, what
//! it expects of each card now, and when a card should come back.
//!
//! Going through all past answers takes seconds, so its memory is kept while
//! the app runs and only follows what changed today. Once a day, or when the
//! past itself changed, it starts over and has to prove itself again. Writes
//! nothing: a date is only saved when the card is answered with it.

use crate::aux::{error, query, rows, timing, ErrorKind};
use crate::memory_trial::{is_answer, is_learning, kept, name, LogRow};
use anki::backend::Backend;
use anki::scheduler::fsrs::memory_state::OTHER_INTERVAL;
use anki_proto::deck_config::UpdateDeckConfigsRequest;
use memory_layers::duel::{self, Contest, Duel};
use memory_layers::rwkv::{Before, Curve, Model, Replay, Review};
use memory_layers::trial::Verdict;
use prost::Message;
use serde::Deserialize;
use serde_json::{json, Value};
use std::collections::{HashMap, HashSet};
use std::sync::{Arc, Mutex, MutexGuard, PoisonError};
use std::time::{SystemTime, UNIX_EPOCH};

static ENGINE: Mutex<Option<Engine>> = Mutex::new(None);

#[derive(Deserialize)]
struct Request {
    /// The path of the weight file.
    weights: String,
}

/// Gets the engine ready, so that it can set the dates of the cards that are
/// answered from now on.
pub fn start(backend: &Backend, input: &[u8]) -> Result<Vec<u8>, Vec<u8>> {
    ready(backend, decode::<Request>(input)?.weights).map(|_| Vec::new())
}

/// Tests on past answers whether RWKV predicts better than FSRS, and if so
/// says what it expects of each card now.
pub fn duel(backend: &Backend, input: &[u8]) -> Result<Vec<u8>, Vec<u8>> {
    let mut engine = ready(backend, decode::<Request>(input)?.weights)?;
    let mut response = engine.as_mut().map(Engine::response).unwrap_or_default();
    let is_on = query(backend, "select cast(val as text) = 'true' from config where key = 'fsrs'", json!([]))?;
    response["isFsrsOn"] = json!(rows::<(i64,)>(&is_on)?.first().is_some_and(|row| row.0 != 0));
    Ok(response.to_string().into_bytes())
}

/// The engine as it is after the last answer.
fn ready(backend: &Backend, weights: String) -> Result<MutexGuard<'static, Option<Engine>>, Vec<u8>> {
    let mut engine = ENGINE.lock().unwrap_or_else(PoisonError::into_inner);
    let past = Past::of(backend)?;
    if engine.as_ref().is_none_or(|engine| engine.weights != weights || engine.past != past) {
        *engine = None;
        *engine = Some(Engine::start(backend, weights, past)?);
    }
    if let Some(engine) = engine.as_mut() {
        engine.follow(&log(backend, &engine.past, "r.id >= ?2", engine.past.end)?);
    }
    Ok(engine)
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
    // A test that runs takes seconds, and nobody should wait for a card.
    let Ok(mut engine) = ENGINE.try_lock() else { return Ok(Vec::new()) };
    let Some(engine) = engine.as_mut() else { return Ok(Vec::new()) };
    if engine.weights != request.weights
        || engine.duel.dates.verdict != Verdict::Passed
        || engine.past != Past::of(backend)?
    {
        return Ok(Vec::new());
    }
    engine.follow(&log(backend, &engine.past, "r.id >= ?2", engine.past.end)?);
    let Some(card) = engine.card(backend, request.card)? else { return Ok(Vec::new()) };
    let taken = request.taken.unwrap_or(engine.usual_time);
    let mut is_fsrs_on = false;
    let states = backend.scheduling_states_with_intervals(request.card, |retention, longest_secs| {
        is_fsrs_on = true;
        Some(engine.waits(Review { taken: taken.min(longest_secs * 1000), ..card }, retention))
    });
    let states = states.map_err(|e| error(ErrorKind::InvalidInput, format!("{e:?}")))?;
    Ok(if is_fsrs_on { states.encode_to_vec() } else { Vec::new() })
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
            let since = SINCE.lock().unwrap_or_else(PoisonError::into_inner);
            since.as_ref()?.get(&card).map(|curve| curve.days(f64::from(retention)) as f32)
        }
    });
    let since = since_last_answers(backend).ok();
    let set = |since| *SINCE.lock().unwrap_or_else(PoisonError::into_inner) = since;
    set(since);
    let result = backend.run_service_method(service, method, input);
    set(None);
    result
}

/// Empty while FSRS sets the dates.
fn since_last_answers(backend: &Backend) -> Result<HashMap<i64, Curve>, Vec<u8>> {
    let weights = ENGINE.lock().unwrap_or_else(PoisonError::into_inner).as_ref().map(|it| it.weights.clone());
    let Some(weights) = weights else { return Ok(HashMap::new()) };
    let engine = ready(backend, weights)?;
    let Some(engine) = engine.as_ref().filter(|it| it.duel.dates.verdict == Verdict::Passed) else {
        return Ok(HashMap::new());
    };
    let places: HashMap<i64, usize> =
        engine.numbers.cards.0.iter().map(|(id, place)| (*id, *place as usize)).collect();
    let log: Vec<LogRow> = log(backend, &engine.past, "r.id >= ?2", 0)?.iter().map(Row::entry).collect();
    let mut answers: HashMap<u32, usize> = HashMap::new();
    for (_, card) in kept(&places, &log) {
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
    today: Vec<(Row, Option<Before>)>,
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
    answers: i64,
    ids: f64,
    /// "Ignore reviews before a date" in the options of a deck, in
    /// milliseconds.
    ignored_before: HashMap<i64, i64>,
}

impl Past {
    fn of(backend: &Backend) -> Result<Self, Vec<u8>> {
        let end = (timing(backend)?.next_day_at - 86_400) * 1000;
        let found = query(backend, "select count(*), total(id) from revlog where id < ?", json!([end]))?;
        let (answers, ids) = rows::<(i64, f64)>(&found)?.first().copied().unwrap_or_default();
        let options = backend.deck_options().map_err(|e| error(ErrorKind::InvalidInput, format!("{e:?}")))?;
        let ignored = options.iter().filter(|deck| deck.ignored_before > 0);
        Ok(Self { end, answers, ids, ignored_before: ignored.map(|deck| (deck.id, deck.ignored_before)).collect() })
    }
}

impl Engine {
    fn start(backend: &Backend, weights: String, past: Past) -> Result<Self, Vec<u8>> {
        let model = std::fs::read(&weights)
            .map_err(|e| error(ErrorKind::IoError, format!("aux: reading the weights: {e}")))?;
        let model = Model::read(&model)
            .ok_or_else(|| error(ErrorKind::InvalidInput, "aux: this is no RWKV weight file".into()))?;
        let log = log(backend, &past, "r.id >= ?2", 0)?;
        let mut numbers = Numbers::default();
        let reviews: Vec<Review> = log.iter().map(|row| numbers.review(row)).collect();
        let places = numbers.cards.0.iter().map(|(id, place)| (*id, *place as usize)).collect();
        let known: Vec<LogRow> = log.iter().map(Row::entry).collect();
        let known: Vec<usize> = kept(&places, &known).into_iter().map(|(row, _)| row).collect();
        let cards = known.iter().map(|row| (log[*row].card(), reviews[*row])).collect();
        let reviews: Vec<Review> = known.into_iter().map(|row| reviews[row]).collect();
        let (duel, replay) = duel::run(&reviews, Arc::new(model), 0);
        let mut times: Vec<u32> = reviews.iter().map(|review| review.taken).collect();
        times.sort_unstable();
        let usual_time = times.get(times.len() / 2).copied().unwrap_or_default();
        Ok(Self { weights, past, duel, replay, numbers, cards, today: Vec::new(), usual_time })
    }

    /// Learns what was answered today and forgets what was taken back.
    fn follow(&mut self, today: &[Row]) {
        let same = self.today.iter().zip(today).take_while(|((known, _), row)| known.0 == row.0).count();
        for (_, before) in self.today.drain(same..).rev() {
            if let Some(before) = before {
                self.replay.undo(before);
            }
        }
        for row in &today[same..] {
            let review = self.numbers.review(row);
            let entry = row.entry();
            let counts = is_answer(&entry) && (is_learning(&entry) || self.replay.answers(review.card) > 0);
            let before = counts.then(|| {
                self.cards.insert(row.card(), review);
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
        let review = self.numbers.review(&Row(now(), id, note, deck, 0, 0, 0, 0, 0));
        let log: Vec<LogRow> = log(backend, &self.past, "r.cid = ?2", id)?.iter().map(Row::entry).collect();
        let known = kept(&HashMap::from([(id, 0)]), &log).len();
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
    fn recall(&mut self) -> Vec<(i64, f32)> {
        let today: Vec<Row> = self.today.iter().map(|(row, _)| *row).collect();
        let studied: HashSet<i64> = today.iter().map(Row::card).collect();
        let (studied, others): (Vec<_>, Vec<_>) =
            self.cards.iter().map(|(id, last)| (*id, *last)).partition(|(id, _)| studied.contains(id));
        let ask = |replay: &Replay, cards: Vec<(i64, Review)>| -> Vec<(i64, f32)> {
            let known = cards.into_iter().filter(|(_, last)| replay.answers(last.card) > 0);
            known.map(|(id, last)| (id, replay.expected(&Review { day: 0, time: now(), taken: 0, ..last }))).collect()
        };
        let mut recall = ask(&self.replay, studied);
        self.follow(&[]);
        recall.extend(ask(&self.replay, others));
        self.follow(&today);
        recall
    }

    fn response(&mut self) -> Value {
        let recall = if self.duel.known.verdict == Verdict::Passed { self.recall() } else { Vec::new() };
        let contest = |contest: &Contest| {
            let (gain, checks) = (contest.gain, contest.checks);
            json!({
                "gain": [gain.share, gain.low, gain.high],
                "periods": contest.periods,
                "checks": [checks.is_enough, checks.is_better, checks.is_steady, checks.is_current],
                "verdict": name(contest.verdict),
            })
        };
        let Duel { predictions, days, known, dates, coming_back: back, sure } = &self.duel;
        json!({
            "predictions": predictions,
            "days": days,
            "known": contest(known),
            "dates": contest(dates),
            "comingBack": { "answers": back.answers, "recalled": back.recalled, "fsrs": back.fsrs, "rwkv": back.rwkv },
            "sure": { "answers": sure.answers, "recalled": sure.recalled, "holds": sure.holds },
            "cards": recall.iter().map(|(id, _)| id).collect::<Vec<_>>(),
            "recall": recall.iter().map(|(_, recall)| recall).collect::<Vec<_>>(),
        })
    }
}

// MARK: - The study log

/// time, card, note, deck, days ago, button, milliseconds taken, kind, factor
#[derive(Clone, Copy, Deserialize)]
struct Row(i64, i64, i64, i64, i32, u8, i64, u8, i64);

impl Row {
    fn card(&self) -> i64 {
        self.1
    }

    fn entry(&self) -> LogRow {
        LogRow(self.1, self.4, self.5, self.7, self.8)
    }
}

/// The entries of the study log for which `condition` holds, if their card
/// still exists and its deck does not ignore them. A card in a filtered deck counts for its own deck.
fn log(backend: &Backend, past: &Past, condition: &str, value: i64) -> Result<Vec<Row>, Vec<u8>> {
    let sql = format!(
        "select r.id, r.cid, c.nid, case c.odid when 0 then c.did else c.odid end, \
                (?1 - 1 - r.id / 1000) / 86400, r.ease, r.time, r.type, r.factor \
           from revlog r join cards c on c.id = r.cid \
          where r.id / 1000 < ?1 and {condition} order by r.id"
    );
    let mut log: Vec<Row> = rows(&query(backend, &sql, json!([past.end / 1000 + 86_400, value]))?)?;
    log.retain(|Row(time, _, _, deck, ..)| past.ignored_before.get(deck).is_none_or(|before| time >= before));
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
    fn review(&mut self, &Row(time, card, note, deck, days, rating, taken, _, _): &Row) -> Review {
        Review {
            card: self.cards.number(card),
            note: self.notes.number(note),
            deck: self.decks.number(deck),
            day: -days,
            time,
            taken: taken.clamp(0, i64::from(u32::MAX)) as u32,
            rating,
        }
    }
}

fn now() -> i64 {
    SystemTime::now().duration_since(UNIX_EPOCH).map_or(0, |now| now.as_millis() as i64)
}

fn decode<'a, T: Deserialize<'a>>(input: &'a [u8]) -> Result<T, Vec<u8>> {
    serde_json::from_slice(input).map_err(|e| error(ErrorKind::JsonError, format!("aux: decoding request: {e}")))
}
