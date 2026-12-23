//! Hands the answers of the collection to `memory-layers`, which tests whether
//! body systems and topics would help FSRS. Only reads.

use memory_layers::trial::{self, Gain, Standing, Trial, Verdict};
use memory_layers::{Answer, Group};
use serde::Deserialize;
use serde_json::{json, Value};
use std::collections::HashMap;

/// Every entry of the study log, with how many days ago it was.
pub const LOG: &str = "select cid, (?1 - 1 - id / 1000) / 86400, ease, type, factor \
                         from revlog where id / 1000 < ?1 order by id";

/// card, days ago, button, kind, factor
#[derive(Clone, Copy, Deserialize)]
pub struct LogRow(pub i64, pub i32, pub u8, pub u8, pub i64);

const LEARNING: u8 = 0;
const FILTERED: u8 = 3;
const MANUAL: u8 = 4;

#[derive(Deserialize)]
pub struct Request {
    /// For each card: its id, the number of its system and of its topic.
    cards: Vec<(i64, u32, u32)>,
}

pub fn run(request: &Request, log: &[LogRow]) -> Value {
    let groups: Vec<Group> = request.cards.iter().map(|&(_, system, topic)| Group { system, topic }).collect();
    response(&trial::run(&answers(request, log), &groups))
}

fn answers(request: &Request, log: &[LogRow]) -> Vec<Answer> {
    let places = request.cards.iter().enumerate().map(|(place, card)| (card.0, place)).collect();
    kept(&places, log).into_iter().map(|(row, card)| Answer { card, day: -log[row].1, rating: log[row].2 }).collect()
}

/// Cramming changes nothing.
fn is_cramming(&LogRow(_, _, _, kind, factor): &LogRow) -> bool {
    kind == FILTERED && factor == 0
}

/// Changes made by hand have no button.
pub fn is_answer(entry: &LogRow) -> bool {
    entry.2 > 0 && !is_cramming(entry)
}

pub fn is_learning(&LogRow(_, _, button, kind, _): &LogRow) -> bool {
    kind == LEARNING && button > 0
}

/// The answers FSRS learns from: all since a card was last learned from the
/// start. A card without a learning step has a past that nobody knows. Returns
/// their rows in `log` with the places of their cards, which go up from 0.
pub fn kept(places: &HashMap<i64, usize>, log: &[LogRow]) -> Vec<(usize, u32)> {
    struct History {
        rows: Vec<usize>,
        is_learning: bool,
    }
    let count = places.values().max().map_or(0, |last| last + 1);
    let mut histories: Vec<History> =
        (0..count).map(|_| History { rows: Vec::new(), is_learning: false }).collect();
    for (row, entry) in log.iter().enumerate() {
        let &LogRow(card, _, button, kind, factor) = entry;
        let Some(history) = places.get(&card).map(|place| &mut histories[*place]) else { continue };
        if is_cramming(entry) {
            continue;
        }
        let is_learning = is_learning(entry);
        // Reset, or learned again from the start.
        if (kind == MANUAL && factor == 0) || (is_learning && !history.is_learning) {
            history.rows.clear();
        }
        history.is_learning = is_learning;
        if button > 0 && (is_learning || !history.rows.is_empty()) {
            history.rows.push(row);
        }
    }

    let mut kept: Vec<(usize, u32)> = histories
        .into_iter()
        .enumerate()
        .flat_map(|(place, history)| history.rows.into_iter().map(move |row| (row, place as u32)))
        .collect();
    kept.sort_unstable();
    kept
}

fn response(trial: &Trial) -> Value {
    let gain = |gain: Gain| json!([gain.share, gain.low, gain.high]);
    let standings = |all: &[Option<Standing>]| -> Vec<Value> {
        all.iter()
            .map(|standing| standing.map_or(Value::Null, |it| json!({ "lasting": it.lasting, "is_clear": it.is_clear })))
            .collect()
    };
    let checks = trial.checks;
    json!({
        "predictions": trial.predictions,
        "days": trial.days,
        "gain": gain(trial.gain),
        "gain_from_groups": gain(trial.gain_from_groups),
        "weakest": {
            "answers": trial.weakest.answers,
            "recalled": trial.weakest.recalled,
            "fsrs": trial.weakest.fsrs,
            "layers": trial.weakest.layers,
        },
        "checks": [checks.is_enough, checks.is_better, checks.is_steady, checks.is_from_groups],
        "verdict": name(trial.verdict),
        "systems": standings(&trial.systems),
        "topics": standings(&trial.topics),
    })
}

pub fn name(verdict: Verdict) -> &'static str {
    match verdict {
        Verdict::TooEarly => "tooEarly",
        Verdict::Passed => "passed",
        Verdict::Failed => "failed",
        Verdict::Unclear => "unclear",
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    /// The buttons that count for one card, by the days ago they were pressed.
    fn kept(log: &[(i32, u8, u8, i64)]) -> Vec<(i32, u8)> {
        let request = Request { cards: vec![(7, 0, 0), (8, 1, 1)] };
        let log: Vec<LogRow> =
            log.iter().map(|&(days, button, kind, factor)| LogRow(8, days, button, kind, factor)).collect();
        let answers = answers(&request, &log);
        assert!(answers.iter().all(|answer| answer.card == 1));
        answers.iter().map(|answer| (-answer.day, answer.rating)).collect()
    }

    #[test]
    fn a_history_starts_where_the_card_was_last_learned() {
        assert_eq!(kept(&[(9, 1, 0, 0), (9, 3, 0, 0), (5, 3, 1, 2500)]), [(9, 1), (9, 3), (5, 3)]);
        // Learned again without a reset in between, as older versions left it.
        assert_eq!(kept(&[(30, 3, 0, 0), (20, 3, 1, 2500), (9, 3, 0, 0), (5, 1, 1, 2500)]), [(9, 3), (5, 1)]);
        // Reset, then learned again, and reset for good.
        assert_eq!(kept(&[(30, 3, 0, 0), (20, 0, 4, 0), (9, 4, 0, 0)]), [(9, 4)]);
        assert_eq!(kept(&[(30, 3, 0, 0), (20, 3, 1, 2500), (9, 0, 4, 0)]), []);
        // Nobody knows how it was learned.
        assert_eq!(kept(&[(20, 3, 1, 2500), (9, 3, 1, 2500)]), []);
    }

    #[test]
    fn cramming_and_changes_by_hand_are_no_answers() {
        let log = [(9, 3, 0, 0), (8, 1, 3, 0), (7, 0, 4, 2500), (6, 0, 5, 2500), (5, 3, 3, 2500), (1, 1, 2, 2300)];
        assert_eq!(kept(&log), [(9, 3), (5, 3), (1, 1)]);
    }

    #[test]
    fn cards_that_were_not_asked_for_are_left_out() {
        let request = Request { cards: vec![(7, 0, 0)] };
        assert!(answers(&request, &[LogRow(1, 3, 3, 0, 0)]).is_empty());
        let response = run(&request, &[LogRow(7, 3, 3, 0, 0), LogRow(7, 1, 3, 1, 2500)]);
        assert_eq!(response["verdict"], "tooEarly");
        assert_eq!(response["predictions"], 1);
        assert_eq!(response["systems"].as_array().map(Vec::len), Some(1));
    }
}
