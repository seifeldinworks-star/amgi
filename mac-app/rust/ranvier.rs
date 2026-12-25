//! Between Anki on the Mac and its engine: the same additions the phone has
//! (`anki-bridge-rs/`), and the dates of RWKV where the reviewer asks for dates.
//!
//! The reviewer itself needs no change for that. It is handed other states with
//! the next card, and gives them back with the answer.

use crate::{aux, rwkv};
use anki::backend::Backend;
use anki_proto::scheduler::card_answer::Rating;
use anki_proto::scheduler::{CardAnswer, QueuedCards, SchedulingState, SchedulingStates};
use prost::Message;
use serde::Deserialize;
use serde_json::{json, Value};
use std::sync::{Mutex, MutexGuard, PoisonError};

/// Upstream's scheduler service, by number because its methods are private. A
/// test in `mac-app/tests` compares them with the generated Python code.
const GET_QUEUED_CARDS: (u32, u32) = (13, 3);
const ANSWER_CARD: (u32, u32) = (13, 4);

const BUTTONS: (u32, u32) = (aux::SERVICE, 6);
const START_RWKV: (u32, u32) = (aux::SERVICE, 8);

/// The weight file, once the app has asked for RWKV.
static WEIGHTS: Mutex<Option<String>> = Mutex::new(None);
/// The card on screen, and what its buttons do.
static SHOWN: Mutex<Option<Shown>> = Mutex::new(None);

struct Shown {
    card: i64,
    states: SchedulingStates,
    is_rwkv: bool,
}

/// What the reviewer asks once the answer is on screen.
#[derive(Deserialize)]
struct ButtonsRequest {
    card: i64,
    /// Milliseconds.
    taken: u32,
    /// The states it has now, serialized.
    shown: Vec<u8>,
}

pub fn run(backend: &Backend, service: u32, method: u32, input: &[u8]) -> Result<Vec<u8>, Vec<u8>> {
    match (service, method) {
        GET_QUEUED_CARDS => queued_cards(backend, input),
        ANSWER_CARD => answer_card(backend, input),
        START_RWKV => {
            let weights = text(input, "weights");
            *lock(&WEIGHTS) = weights.clone();
            // Without a file FSRS sets all dates from here on.
            if weights.is_none() { Ok(Vec::new()) } else { aux::dispatch(backend, method, input) }
        }
        BUTTONS => Ok(buttons(backend, input).map(|states| states.encode_to_vec()).unwrap_or_default()),
        (aux::SERVICE, _) => aux::dispatch(backend, method, input),
        _ => rwkv::run_upstream(backend, service, method, input),
    }
}

/// The next cards. The buttons of the first one get the days of RWKV.
fn queued_cards(backend: &Backend, input: &[u8]) -> Result<Vec<u8>, Vec<u8>> {
    let output = rwkv::run_upstream(backend, GET_QUEUED_CARDS.0, GET_QUEUED_CARDS.1, input)?;
    remember(None);
    let Ok(mut queue) = QueuedCards::decode(output.as_slice()) else { return Ok(output) };
    let Some(first) = queue.cards.first_mut() else { return Ok(output) };
    let Some(card) = first.card.as_ref().map(|card| card.id) else { return Ok(output) };
    let Some(states) = states(backend, card, None) else {
        remember(first.states.clone().map(|states| Shown { card, states, is_rwkv: false }));
        return Ok(output);
    };
    remember(Some(Shown { card, states: states.clone(), is_rwkv: true }));
    first.states = Some(states);
    Ok(queue.encode_to_vec())
}

/// The same once more, now that it is known how long the user thought. None if
/// the buttons stay as they are.
fn buttons(backend: &Backend, input: &[u8]) -> Option<SchedulingStates> {
    let request: ButtonsRequest = serde_json::from_slice(input).ok()?;
    let now = SchedulingStates::decode(request.shown.as_slice()).ok()?;
    let is_ours = |rating| is_unchanged(request.card, rating, &state(&now, rating));
    if ![Rating::Again, Rating::Hard, Rating::Good, Rating::Easy].into_iter().all(is_ours) {
        return None;
    }
    let mut states = states(backend, request.card, Some(request.taken))?;
    states.current = now.current;
    remember(Some(Shown { card: request.card, states: states.clone(), is_rwkv: true }));
    Some(states)
}

/// Whether a button still does what the reviewer was given. If something else
/// changed it, such as custom scheduling code or an add-on, it is left alone.
fn is_unchanged(card: i64, rating: Rating, now: &Option<SchedulingState>) -> bool {
    lock(&SHOWN).as_ref().is_some_and(|shown| shown.card == card && state(&shown.states, rating) == *now)
}

/// How long the user thought changes the date, so it is asked for once more.
/// The date stays the one of FSRS if that is what the button said.
fn answer_card(backend: &Backend, input: &[u8]) -> Result<Vec<u8>, Vec<u8>> {
    let latest = CardAnswer::decode(input).ok().and_then(|mut answer| {
        let is_ours = is_unchanged(answer.card_id, answer.rating(), &answer.new_state);
        let shown = lock(&SHOWN).take()?;
        if !shown.is_rwkv || !is_ours || answer.new_state.is_none() {
            return None;
        }
        let states = states(backend, answer.card_id, Some(answer.milliseconds_taken))?;
        answer.new_state = Some(state(&states, answer.rating())?);
        Some(answer.encode_to_vec())
    });
    rwkv::run_upstream(backend, ANSWER_CARD.0, ANSWER_CARD.1, latest.as_deref().unwrap_or(input))
}

/// None while FSRS sets the date, also when RWKV fails: no card waits for it.
fn states(backend: &Backend, card: i64, taken: Option<u32>) -> Option<SchedulingStates> {
    let weights = lock(&WEIGHTS).clone()?;
    let request = json!({ "weights": weights, "card": card, "taken": taken }).to_string();
    decode_states(&aux::dispatch(backend, BUTTONS.1, request.as_bytes()).ok()?)
}

fn decode_states(output: &[u8]) -> Option<SchedulingStates> {
    if output.is_empty() { None } else { SchedulingStates::decode(output).ok() }
}

fn state(states: &SchedulingStates, rating: Rating) -> Option<SchedulingState> {
    match rating {
        Rating::Again => &states.again,
        Rating::Hard => &states.hard,
        Rating::Good => &states.good,
        Rating::Easy => &states.easy,
    }
    .clone()
}

fn remember(shown: Option<Shown>) {
    *lock(&SHOWN) = shown;
}

fn text(input: &[u8], key: &str) -> Option<String> {
    let request: Value = serde_json::from_slice(input).ok()?;
    request[key].as_str().filter(|text| !text.is_empty()).map(str::to_owned)
}

fn lock<T>(mutex: &Mutex<T>) -> MutexGuard<'_, T> {
    mutex.lock().unwrap_or_else(PoisonError::into_inner)
}
