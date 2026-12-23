//! How a rival of FSRS is tested on past answers.
//!
//! The answers are walked through in order. Every prediction is made with only
//! what was known on that day, and FSRS gets parameters fitted to the same
//! earlier answers, as in the public benchmark of FSRS.
//!
//! What counts as passing is fixed here, before anyone has seen a result.

use crate::Answer;
use fsrs::{check_and_fill_parameters, compute_parameters, ComputeParametersInput};
use fsrs::{FSRSItem, FSRSReview, TrainingConfig, DEFAULT_PARAMETERS};

/// With fewer predictions or days the result says more about chance.
pub const MIN_PREDICTIONS: usize = 1000;
pub const MIN_DAYS: usize = 30;
/// A rival has to make at least this much less error than FSRS.
pub const MIN_GAIN: f64 = 0.003;
/// The answers are cut into six parts. Each but the first is predicted from
/// the parts before it.
const PARTS: usize = 6;
/// Anki trains FSRS this long. With less, a rival would be compared with a
/// weaker FSRS than the user has.
const EPOCHS: usize = 8;

/// The share of error saved, and the range that holds the truth 95 times in 100.
#[derive(Clone, Copy, Debug, Default, PartialEq)]
pub struct Gain {
    pub share: f64,
    pub low: f64,
    pub high: f64,
}

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum Verdict {
    /// Too few answers to tell.
    TooEarly,
    /// Every check is met.
    Passed,
    /// FSRS predicts as well.
    Failed,
    /// Neither is sure yet.
    Unclear,
}

// MARK: - Cutting the past into parts

/// The day of every answer that tests the memory.
pub(crate) fn test_days(answers: &[Answer], cards: usize) -> Vec<i32> {
    let mut last = vec![None; cards];
    let mut days = Vec::new();
    for answer in answers {
        if last[answer.card as usize].replace(answer.day).is_some_and(|last| last < answer.day) {
            days.push(answer.day);
        }
    }
    days
}

/// The first day of each part to predict and the first day after it. A day is
/// never cut in two.
pub(crate) fn parts(days: &[i32]) -> Vec<(i32, i32)> {
    let Some(last) = days.last() else { return Vec::new() };
    let mut edges: Vec<i32> = (1..PARTS).map(|part| days[days.len() * part / PARTS]).collect();
    edges.push(last + 1);
    edges.dedup();
    edges.windows(2).map(|pair| (pair[0], pair[1])).collect()
}

/// FSRS fitted to the answers before `end`, as Amgi would have had it that day.
pub(crate) fn parameters(answers: &[Answer], cards: usize, end: i32) -> [f32; 21] {
    let mut reviews: Vec<Vec<FSRSReview>> = vec![Vec::new(); cards];
    let mut last = vec![0; cards];
    let mut items = Vec::new();
    let mut card_ids = Vec::new();
    for answer in answers.iter().take_while(|answer| answer.day < end) {
        let card = answer.card as usize;
        let days = if reviews[card].is_empty() { 0 } else { (answer.day - last[card]).max(0) as u32 };
        last[card] = answer.day;
        reviews[card].push(FSRSReview { rating: answer.rating.clamp(1, 4).into(), delta_t: days });
        if days > 0 {
            items.push(FSRSItem { reviews: reviews[card].clone() });
            card_ids.push(i64::from(answer.card));
        }
    }
    let input = ComputeParametersInput {
        train_set: items,
        card_ids: Some(card_ids),
        training_config: Some(TrainingConfig { num_epochs: EPOCHS, ..Default::default() }),
        ..Default::default()
    };
    compute_parameters(input)
        .and_then(|found| check_and_fill_parameters(&found))
        .ok()
        .and_then(|found| found.try_into().ok())
        .unwrap_or(DEFAULT_PARAMETERS)
}

// MARK: - Comparing

/// How much smaller the first error of each day is than the second. Draws the
/// days again a thousand times to see how much chance there is in it.
pub(crate) fn gain(days: &[(f64, f64)]) -> Gain {
    const DRAWS: usize = 1000;
    let share = |sums: (f64, f64)| if sums.1 > 0.0 { 1.0 - sums.0 / sums.1 } else { 0.0 };
    let add = |sums: (f64, f64), day: &(f64, f64)| (sums.0 + day.0, sums.1 + day.1);
    if days.is_empty() {
        return Gain::default();
    }
    let mut seed = 0x2545_f491_4f6c_dd1d_u64;
    let mut draws: Vec<f64> = (0..DRAWS)
        .map(|_| {
            share((0..days.len()).fold((0.0, 0.0), |sums, _| {
                seed ^= seed << 13;
                seed ^= seed >> 7;
                seed ^= seed << 17;
                add(sums, &days[(seed >> 11) as usize % days.len()])
            }))
        })
        .collect();
    draws.sort_by(f64::total_cmp);
    Gain {
        share: share(days.iter().fold((0.0, 0.0), add)),
        low: draws[DRAWS / 40],
        high: draws[DRAWS - 1 - DRAWS / 40],
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn the_parts_follow_each_other_and_never_cut_a_day() {
        // Every card on a rhythm of its own.
        let on = |day: i32| (0..90).filter(move |card| day % (2 + card % 7) == 0);
        let answers: Vec<Answer> = (0..120)
            .flat_map(|day| on(day).map(move |card| Answer { card: card as u32, day, rating: 3 }))
            .collect();
        let days = test_days(&answers, 90);
        let parts = parts(&days);
        assert_eq!(parts.len(), PARTS - 1);
        assert!(parts.windows(2).all(|pair| pair[0].1 == pair[1].0));
        assert_eq!(parts.last().map(|part| part.1), Some(120));
        assert!(days.iter().filter(|day| **day < parts[0].0).count() * 10 > days.len());
    }

    #[test]
    fn a_steady_gain_is_told_from_luck() {
        let days = |error: fn(i32) -> f64| (0..60).map(|day| (error(day), 10.0)).collect::<Vec<_>>();
        let steady = gain(&days(|day| 9.0 + f64::from(day % 3) * 0.1));
        assert!((steady.share - 0.09).abs() < 1e-9 && steady.low > 0.08 && steady.high < 0.1);
        let luck = gain(&days(|day| if day % 2 == 0 { 5.0 } else { 14.9 }));
        assert!(luck.low < 0.0 && luck.high > 0.0);
        assert_eq!(gain(&[]), Gain::default());
    }
}
