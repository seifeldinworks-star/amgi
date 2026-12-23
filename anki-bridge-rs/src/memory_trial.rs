//! Hands the answers of the collection to `memory-layers`, which tests whether
//! body systems and topics would help FSRS. Only reads.

use crate::study_log::{kept, Entry};
use memory_layers::trial::{self, Gain, Standing, Trial, Verdict};
use memory_layers::{Answer, Group};
use serde::Deserialize;
use serde_json::{json, Value};

#[derive(Deserialize)]
pub struct Request {
    /// For each card: its id, the number of its system and of its topic.
    cards: Vec<(i64, u32, u32)>,
}

pub fn run(request: &Request, log: &[Entry]) -> Value {
    let groups: Vec<Group> = request.cards.iter().map(|&(_, system, topic)| Group { system, topic }).collect();
    response(&trial::run(&answers(request, log), &groups))
}

fn answers(request: &Request, log: &[Entry]) -> Vec<Answer> {
    let cards = request.cards.iter().enumerate().map(|(number, card)| (card.0, number)).collect();
    let answer = |(place, card): (usize, u32)| {
        let entry = &log[place];
        Answer { card, day: -entry.days_ago, rating: entry.rating() }
    };
    kept(&cards, log).into_iter().map(answer).collect()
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
    use crate::study_log::{LEARNING, REVIEW};

    #[test]
    fn cards_that_were_not_asked_for_are_left_out() {
        let request = Request { cards: vec![(7, 0, 0)] };
        let entry = |card, days_ago, kind| Entry { card, days_ago, kind, button: 3, factor: 2500, ..Entry::default() };
        assert!(answers(&request, &[entry(1, 3, LEARNING)]).is_empty());
        let response = run(&request, &[entry(7, 3, LEARNING), entry(7, 1, REVIEW)]);
        assert_eq!(response["verdict"], "tooEarly");
        assert_eq!(response["predictions"], 1);
        assert_eq!(response["systems"].as_array().map(Vec::len), Some(1));
    }
}
