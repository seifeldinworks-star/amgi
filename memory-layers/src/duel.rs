//! Tests on past answers whether the RWKV network predicts better than FSRS.
//!
//! Both say how likely each answer was with only what was known before that
//! day, so the result is the same as if both had guessed silently every
//! morning. FSRS gets parameters fitted to earlier answers, as in
//! [`crate::trial`], and the bar to pass is the one that was fixed there.
//!
//! The network is asked before the day and not right before each answer, since
//! a few right or wrong answers in a row move its guess for every card. That
//! helps with the next card, but a plan for the day would change all the time.
//!
//! There are two tests, as there are two jobs. One asks what is known now. The
//! other asks what sets the dates: when a card is answered, how likely it will
//! be recalled when it comes back, however long that takes.

use crate::memory::{Memory, PLAIN};
use crate::rwkv::{Model, Replay, Review};
use crate::trial::{gain, parameters, parts, test_days, Gain, Verdict, MIN_DAYS, MIN_GAIN, MIN_PREDICTIONS};
use crate::Answer;
use std::sync::Arc;

/// A break is this many days without a single answer.
const BREAK: i32 = 14;
/// The study days after a break that count as coming back.
const COMING_BACK: usize = 10;
/// From this chance on the network counts as sure that a card is known.
pub const SURE: f64 = 0.95;
/// How many of its latest sure guesses have to have come true often enough.
const SURE_ANSWERS: usize = 200;

#[derive(Clone, Debug, PartialEq)]
pub struct Duel {
    /// How many answers were predicted, on how many days.
    pub predictions: usize,
    pub days: usize,
    /// Asked on the day itself, for what is known now.
    pub known: Contest,
    /// Asked at the answer before, for the next date.
    pub dates: Contest,
    pub coming_back: ComingBack,
    pub sure: Sure,
}

/// The network against FSRS in one job.
#[derive(Clone, Debug, PartialEq)]
pub struct Contest {
    /// How much less error the network makes than FSRS.
    pub gain: Gain,
    /// The same for each stretch of the past alone, the newest last.
    pub periods: Vec<f64>,
    pub checks: Checks,
    pub verdict: Verdict,
}

/// What was expected in the first days after a break and what came, as shares
/// recalled.
#[derive(Clone, Copy, Debug, Default, PartialEq)]
pub struct ComingBack {
    pub answers: usize,
    pub recalled: f64,
    pub fsrs: f64,
    pub rwkv: f64,
}

/// What became of the latest cards the network was sure of.
#[derive(Clone, Copy, Debug, Default, PartialEq)]
pub struct Sure {
    pub answers: usize,
    /// The share that was recalled.
    pub recalled: f64,
    /// Whether that is as often as it said, so that such a card can wait.
    pub holds: bool,
}

impl Sure {
    /// `recalled` has all sure guesses, the latest last.
    fn of(recalled: &[bool]) -> Self {
        let latest = &recalled[recalled.len().saturating_sub(SURE_ANSWERS)..];
        let share = latest.iter().filter(|recalled| **recalled).count() as f64 / latest.len().max(1) as f64;
        Self { answers: latest.len(), recalled: share, holds: latest.len() == SURE_ANSWERS && share >= SURE }
    }
}

/// What it takes to pass, one by one.
#[derive(Clone, Copy, Debug, Default, PartialEq, Eq)]
pub struct Checks {
    /// Enough predictions on enough days.
    pub is_enough: bool,
    /// The gain is big enough to matter.
    pub is_better: bool,
    /// The gain is too steady to be luck.
    pub is_steady: bool,
    /// It has not stopped helping.
    pub is_current: bool,
}

/// The errors of one day added up, as in log loss.
#[derive(Clone, Copy)]
struct Day {
    day: i32,
    part: usize,
    fsrs: f64,
    known: f64,
    dates: f64,
}

/// `reviews` have to be in the order they were given. The network comes back
/// knowing all of them before `today`, ready to be asked about any card.
pub fn run(reviews: &[Review], model: Arc<Model>, today: i32) -> (Duel, Replay) {
    let answers: Vec<Answer> =
        reviews.iter().map(|it| Answer { card: it.card, day: it.day, rating: it.rating }).collect();
    let cards = answers.iter().map(|answer| answer.card as usize + 1).max().unwrap_or(0);
    let parts = parts(&test_days(&answers, cards));
    let by_fsrs = by_fsrs(&answers, cards, &parts);

    let mut replay = Replay::new(model);
    let mut days: Vec<Day> = Vec::new();
    let mut predictions = 0;
    let mut back = ComingBack::default();
    let mut sure = Vec::new();
    let mut day_before = None;
    // The study days since the last break. Nobody knows what was before the first.
    let mut since_break = COMING_BACK;
    let mut by_fsrs = by_fsrs.into_iter();
    for answers in reviews.chunk_by(|a, b| a.day == b.day) {
        let Review { day, time, taken, .. } = answers[0];
        let is_back = day_before.is_some_and(|before| day - before > BREAK);
        since_break = if is_back { 0 } else { since_break + 1 };
        day_before = Some(day);
        for (review, fsrs) in answers.iter().zip(&mut by_fsrs) {
            let Some((part, fsrs)) = fsrs else { continue };
            let asked = Review { time: time - i64::from(taken), taken: 0, ..*review };
            let rwkv = f64::from(replay.expected(&asked)).clamp(0.001, 0.999);
            let ahead = replay.since(review.card).map_or(rwkv, |(answered, curve)| {
                curve.recall((asked.time - answered) as f64 / 86_400_000.0).clamp(0.001, 0.999)
            });
            let is_recalled = review.rating > 1;
            let error = |recall: f64| -if is_recalled { recall } else { 1.0 - recall }.ln();
            if days.last().map(|day| day.day) != Some(day) {
                days.push(Day { day, part, fsrs: 0.0, known: 0.0, dates: 0.0 });
            }
            if let Some(day) = days.last_mut() {
                day.fsrs += error(fsrs);
                day.known += error(rwkv);
                day.dates += error(ahead);
            }
            predictions += 1;
            if rwkv >= SURE {
                sure.push(is_recalled);
            }
            if since_break < COMING_BACK {
                back.answers += 1;
                back.recalled += f64::from(u8::from(is_recalled));
                back.fsrs += fsrs;
                back.rwkv += rwkv;
            }
        }
        for review in answers.iter().filter(|review| review.day < today) {
            replay.learn(review);
        }
    }
    if back.answers > 0 {
        let count = back.answers as f64;
        back.recalled /= count;
        back.fsrs /= count;
        back.rwkv /= count;
    }

    let contest = |rwkv: fn(&Day) -> f64| {
        let errors = |part: Option<usize>| -> Vec<(f64, f64)> {
            let days = days.iter().filter(|day| part.is_none_or(|part| part == day.part));
            days.map(|day| (rwkv(day), day.fsrs)).collect()
        };
        let gain = gain(&errors(None));
        let periods: Vec<f64> = (0..parts.len()).map(|part| self::gain(&errors(Some(part))).share).collect();
        let checks = Checks {
            is_enough: predictions >= MIN_PREDICTIONS && days.len() >= MIN_DAYS,
            is_better: gain.share >= MIN_GAIN,
            is_steady: gain.low > 0.0,
            is_current: periods.last().is_some_and(|newest| *newest > 0.0),
        };
        let verdict = if !checks.is_enough {
            Verdict::TooEarly
        } else if checks.is_better && checks.is_steady && checks.is_current {
            Verdict::Passed
        } else if gain.high < MIN_GAIN {
            Verdict::Failed
        } else {
            Verdict::Unclear
        };
        Contest { gain, periods, checks, verdict }
    };
    let (known, dates) = (contest(|day| day.known), contest(|day| day.dates));
    (Duel { predictions, days: days.len(), known, dates, coming_back: back, sure: Sure::of(&sure) }, replay)
}

/// For each answer that tests the memory, its part and what FSRS expected.
fn by_fsrs(answers: &[Answer], cards: usize, parts: &[(i32, i32)]) -> Vec<Option<(usize, f64)>> {
    let mut expected = vec![None; answers.len()];
    for (part, &(start, end)) in parts.iter().enumerate() {
        let mut memory = Memory::new(parameters(answers, cards, start), cards);
        for (answer, expected) in answers.iter().zip(&mut expected).take_while(|(answer, _)| answer.day < end) {
            let test = memory.answer(answer.card as usize, answer.day, answer.rating);
            if let Some(test) = test.filter(|_| answer.day >= start) {
                *expected = Some((part, f64::from(test.recall[PLAIN]).clamp(0.001, 0.999)));
            }
        }
    }
    expected
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::rwkv::tests::model;

    fn history(days: impl Iterator<Item = i32>) -> Vec<Review> {
        days.flat_map(|day| (0..60).filter(move |card| day % (2 + card % 5) == 0).map(move |card| (card, day)))
            .map(|(card, day)| Review {
                card: card as u32,
                note: card as u32,
                deck: 0,
                day,
                time: i64::from(day) * 86_400_000 + i64::from(card) * 9_000,
                taken: 4_000,
                rating: if (card + day) % 6 == 0 { 1 } else { 3 },
            })
            .collect()
    }

    /// The made-up network guesses badly, so FSRS has to win.
    #[test]
    fn a_network_that_knows_nothing_does_not_pass() {
        let (duel, _) = run(&history((0..70).chain(100..130)), model(), 130);
        for contest in [&duel.known, &duel.dates] {
            assert!(contest.checks.is_enough, "{duel:?}");
            assert_eq!(contest.verdict, Verdict::Failed, "{duel:?}");
            assert!(contest.gain.share < 0.0 && contest.periods.len() == 5 && !contest.checks.is_current);
        }
        assert_ne!(duel.known.gain, duel.dates.gain);
        // The ten study days after the break: nothing is due on 101, 103, 107 and 109.
        let back = duel.coming_back;
        assert_eq!(back.answers, history(100..115).len());
        assert!((back.recalled - 5.0 / 6.0).abs() < 0.1 && back.fsrs > 0.0 && back.rwkv > 0.0, "{back:?}");
    }

    /// What is expected for a day may not know how that day went.
    #[test]
    fn asks_before_the_day() {
        let went = history((0..70).chain(100..101));
        let mut other = went.clone();
        for review in other.iter_mut().filter(|review| review.day == 100) {
            review.rating = if review.rating == 1 { 3 } else { 1 };
        }
        let ((a, asked_a), (b, asked_b)) = (run(&went, model(), 100), run(&other, model(), 100));
        assert!(a.coming_back.recalled > b.coming_back.recalled);
        assert_eq!(a.coming_back.rwkv, b.coming_back.rwkv);
        let last = went.last().unwrap();
        assert_eq!(asked_a.expected(last), asked_b.expected(last));
        assert_ne!(asked_a.expected(last), run(&went, model(), 101).1.expected(last));
    }

    #[test]
    fn being_sure_has_to_come_true() {
        let guesses = |known: usize, forgotten: usize| [vec![true; known], vec![false; forgotten]].concat();
        assert!(Sure::of(&guesses(190, 10)).holds);
        assert!(!Sure::of(&guesses(189, 11)).holds);
        assert!(!Sure::of(&guesses(199, 0)).holds, "too few to tell");
        // Only the latest count.
        let turned = Sure::of(&guesses(5000, 11));
        assert_eq!((turned.answers, turned.holds), (200, false));
        assert_eq!(Sure::of(&[]), Sure::default());
    }

    #[test]
    fn says_when_it_is_too_early() {
        assert_eq!(run(&[], model(), 0).0.dates.verdict, Verdict::TooEarly);
        let (few, _) = run(&history(0..12), model(), 12);
        assert_eq!((few.known.verdict, few.coming_back.answers), (Verdict::TooEarly, 0));
    }
}
