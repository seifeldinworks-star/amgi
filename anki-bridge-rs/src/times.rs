//! How long a card takes the user, from the time that really passed between
//! their answers. The study log alone says too little: it leaves out the
//! moments between two cards and everything beyond the timer's limit.

use crate::study_log::Entry;
use serde_json::{json, Value};
use std::collections::HashMap;

/// How many of the latest answers to look at. With a half-life of a few study
/// days nothing before them matters.
pub const ANSWERS: usize = 20_000;
/// A longer gap in seconds is a break, and only the answer itself counts.
const BREAK: f64 = 120.0;
/// After this many study days an answer counts half.
const HALF_LIFE: f64 = 3.0;
/// A kind with few cards leans on all cards as if it had this many like them.
const LEAN: f64 = 5.0;
/// Fewer cards say too little about the next ones.
const CARDS_NEEDED: f64 = 20.0;

/// The cards of one kind and the seconds they took, with every answer they
/// needed on their day.
type Took = (f64, f64);

/// The seconds a new, a learning and a review card take on one day, or null
/// when too few are known, and the seconds spent today. Each entry comes with
/// whether it was the first answer of its card.
pub fn run(log: &[(Entry, bool)]) -> Value {
    let mut days: Vec<[Took; 3]> = Vec::new();
    let mut today = 0.0;
    for answers in log.chunk_by(|(a, _), (b, _)| a.days_ago == b.days_ago) {
        let day = day(answers);
        if answers[0].0.days_ago == 0 {
            today = day.iter().map(|took| took.1).sum();
        } else {
            days.push(day);
        }
    }

    let cards: f64 = days.iter().flatten().map(|took| took.0).sum();
    let mut recent = [(0.0, 0.0); 3];
    for (ago, day) in days.iter().rev().enumerate() {
        let weight = 0.5f64.powf(ago as f64 / HALF_LIFE);
        for (recent, took) in recent.iter_mut().zip(day) {
            recent.0 += weight * took.0;
            recent.1 += weight * took.1;
        }
    }
    let all = recent.iter().fold((0.0, 0.0), |sum, took| (sum.0 + took.0, sum.1 + took.1));
    let usual = all.1 / all.0;
    let seconds = recent.map(|took| (took.1 + LEAN * usual) / (took.0 + LEAN));
    json!({ "cards": (cards >= CARDS_NEEDED && usual > 0.0).then_some(seconds), "today": today })
}

/// A card is of the kind it was when its day began.
fn day(answers: &[(Entry, bool)]) -> [Took; 3] {
    let mut day = [(0.0, 0.0); 3];
    let mut kinds: HashMap<i64, usize> = HashMap::new();
    let mut before = None;
    for (entry, is_first) in answers {
        let taken = entry.taken.max(0) as f64 / 1000.0;
        let gap = before.map(|before| (entry.time - before) as f64 / 1000.0);
        before = Some(entry.time);
        let kind = *kinds.entry(entry.card).or_insert_with(|| {
            let kind = if *is_first { 0 } else if entry.is_in_steps() { 1 } else { 2 };
            day[kind].0 += 1.0;
            kind
        });
        day[kind].1 += gap.filter(|gap| (taken..=BREAK).contains(gap)).unwrap_or(taken);
    }
    day
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::study_log::{LEARNING, RELEARNING, REVIEW};

    fn answer(card: i64, days_ago: i32, time: i64, taken: i64, kind: i64) -> Entry {
        Entry { card, days_ago, time, taken, kind, button: 3, ..Entry::default() }
    }

    /// Reviews of 10 seconds each, `every` seconds after one another.
    fn reviews(days_ago: i32, cards: i64, every: i64) -> Vec<(Entry, bool)> {
        let start = i64::from(1000 - days_ago) * 86_400_000;
        (0..cards).map(|card| (answer(card, days_ago, start + card * every * 1000, 10_000, REVIEW), false)).collect()
    }

    fn seconds(log: &[(Entry, bool)]) -> Vec<f64> {
        run(log)["cards"].as_array().unwrap().iter().map(|seconds| seconds.as_f64().unwrap()).collect()
    }

    #[test]
    fn the_time_between_two_cards_counts_but_a_break_does_not() {
        // The first answer of a day has none before it.
        assert!((seconds(&reviews(1, 101, 16))[2] - (10.0 + 100.0 * 16.0) / 101.0).abs() < 1e-9);
        assert_eq!(seconds(&reviews(1, 101, 300))[2], 10.0);
        // Two answers in the same moment, as an import may leave them.
        assert_eq!(seconds(&reviews(1, 101, 0))[2], 10.0);
    }

    #[test]
    fn every_answer_a_card_needs_that_day_is_part_of_it() {
        let mut log = reviews(1, 20, 300);
        let start = log[19].0.time;
        // A new card, then again in learning, and a forgotten one twice.
        log.push((answer(50, 1, start + 300_000, 10_000, LEARNING), true));
        log.push((answer(50, 1, start + 600_000, 20_000, LEARNING), false));
        log.push((answer(3, 1, start + 900_000, 10_000, RELEARNING), false));
        assert_eq!(day(&log), [(1.0, 30.0), (0.0, 0.0), (20.0, 210.0)]);
        let seconds = seconds(&log);
        // One new card says little yet, so the usual time weighs in.
        let usual = 240.0 / 21.0;
        assert!((seconds[0] - (30.0 + 5.0 * usual) / 6.0).abs() < 1e-9 && (seconds[1] - usual).abs() < 1e-9);
    }

    #[test]
    fn the_latest_study_days_count_most() {
        let slow = [reviews(400, 50, 40), reviews(399, 50, 40)].concat();
        let back = [slow.clone(), reviews(1, 50, 12)].concat();
        let usual = seconds(&back)[2];
        assert!(usual < 32.0 && usual > 12.0, "{usual}");
        // Today is not over, so it only says how much was done.
        let now = [back, reviews(0, 50, 100)].concat();
        assert_eq!(seconds(&now)[2], usual);
        assert_eq!(run(&now)["today"], 10.0 + 49.0 * 100.0);
    }

    #[test]
    fn says_nothing_about_the_next_cards_from_a_few() {
        assert_eq!(run(&[]), json!({ "cards": null, "today": 0.0 }));
        assert_eq!(run(&reviews(1, 19, 16))["cards"], Value::Null);
        assert_eq!(run(&reviews(0, 100, 16))["cards"], Value::Null);
    }
}
