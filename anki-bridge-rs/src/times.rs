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
/// Until there are answers, the seconds of a typical user for a new, a learning
/// and a review card. How fast someone is against that shows after a few
/// minutes, so on the first days and after a long break it was right sooner
/// than their own times alone.
const TYPICAL: [f64; 3] = [40.0, 25.0, 25.0];
/// The seconds of answers that count as much as the typical user.
const TYPICAL_COUNTS: f64 = 300.0;
/// After this many study days an answer counts half.
const HALF_LIFE: f64 = 3.0;
/// A kind with few cards leans on all cards as if it had this many like them.
const LEAN: f64 = 5.0;

/// The cards of one kind and the seconds they took, with every answer they
/// needed on their day.
pub type Took = (f64, f64);

/// The seconds a new, a learning and a review card take on one day, and those
/// spent today. Each entry comes with whether it was the first answer of its
/// card.
pub fn run(log: &[(Entry, bool)]) -> Value {
    let mut days: Vec<[Took; 3]> = Vec::new();
    let mut today = [(0.0, 0.0); 3];
    for answers in log.chunk_by(|(a, _), (b, _)| a.days_ago == b.days_ago) {
        if answers[0].0.days_ago == 0 {
            today = day(answers);
        } else {
            days.push(day(answers));
        }
    }
    let spent_today: f64 = today.iter().map(|took| took.1).sum();
    json!({ "cards": card_seconds(&days, &today), "today": spent_today })
}

/// How long each answer really took, with the time since the one before it on
/// the same day.
pub fn seconds(log: &[&Entry]) -> Vec<f64> {
    let mut before: Option<&Entry> = None;
    log.iter()
        .map(|entry| {
            let taken = entry.taken.max(0) as f64 / 1000.0;
            let same_day = before.replace(entry).filter(|before| before.days_ago == entry.days_ago);
            let gap = same_day.map(|before| (entry.time - before.time) as f64 / 1000.0);
            gap.filter(|gap| (taken..=BREAK).contains(gap)).unwrap_or(taken)
        })
        .collect()
}

/// How much each day counts, the newest first.
pub fn weights(half_life: f64) -> impl Iterator<Item = f64> {
    (0..).map(move |ago| 0.5f64.powf(f64::from(ago) / half_life))
}

fn card_seconds(days: &[[Took; 3]], today: &[Took; 3]) -> [f64; 3] {
    // What is done of today counts like the day before it.
    let mut recent = *today;
    for (day, weight) in days.iter().rev().zip(weights(HALF_LIFE)) {
        for (recent, took) in recent.iter_mut().zip(day) {
            recent.0 += weight * took.0;
            recent.1 += weight * took.1;
        }
    }
    let spent: f64 = recent.iter().map(|took| took.1).sum();
    let typical: f64 = recent.iter().zip(TYPICAL).map(|(took, typical)| took.0 * typical).sum();
    let slowness = (spent + TYPICAL_COUNTS) / (typical + TYPICAL_COUNTS);
    let mut seconds = TYPICAL;
    for (seconds, took) in seconds.iter_mut().zip(recent) {
        *seconds = (took.1 + LEAN * *seconds * slowness) / (took.0 + LEAN);
    }
    seconds
}

/// A card is of the kind it was when its day began.
fn day(answers: &[(Entry, bool)]) -> [Took; 3] {
    let mut day = [(0.0, 0.0); 3];
    let mut kinds: HashMap<i64, usize> = HashMap::new();
    let entries: Vec<&Entry> = answers.iter().map(|(entry, _)| entry).collect();
    for ((entry, is_first), seconds) in answers.iter().zip(seconds(&entries)) {
        let kind = *kinds.entry(entry.card).or_insert_with(|| {
            let kind = if *is_first { 0 } else if entry.is_in_steps() { 1 } else { 2 };
            day[kind].0 += 1.0;
            kind
        });
        day[kind].1 += seconds;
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

    fn kinds(log: &[(Entry, bool)]) -> Vec<f64> {
        run(log)["cards"].as_array().unwrap().iter().map(|seconds| seconds.as_f64().unwrap()).collect()
    }

    #[test]
    fn the_time_between_two_cards_counts_but_a_break_does_not() {
        let review = |every| day(&reviews(1, 101, every))[2];
        // The first answer of a day has none before it.
        assert_eq!(review(16), (101.0, 10.0 + 100.0 * 16.0));
        assert_eq!(review(300), (101.0, 1010.0));
        // Two answers in the same moment, as an import may leave them.
        assert_eq!(review(0), (101.0, 1010.0));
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
    }

    #[test]
    fn a_new_user_starts_typical_and_becomes_themselves() {
        assert_eq!(kinds(&[]), TYPICAL);
        // Twice as slow as typical. A kind that has not come yet follows.
        let slow = |cards| kinds(&reviews(0, cards, 50));
        let (few, many) = (slow(10), slow(200));
        assert!(few[2] > 25.0 && few[2] < many[2] && many[2] < 50.0, "{few:?} {many:?}");
        assert!(few[0] > 40.0 && few[0] < many[0] && (many[0] - 80.0).abs() < 5.0, "{few:?} {many:?}");
    }

    #[test]
    fn the_latest_study_days_count_most() {
        let slow = [reviews(400, 50, 40), reviews(399, 50, 40)].concat();
        let back = [slow.clone(), reviews(1, 50, 12)].concat();
        let usual = kinds(&back)[2];
        assert!(usual < 30.0 && usual > 12.0, "{usual}");
        // And today helps to find the new pace.
        let now = [back, reviews(0, 50, 12)].concat();
        assert!(kinds(&now)[2] < usual);
        assert_eq!(run(&now)["today"], 10.0 + 49.0 * 12.0);
    }
}
