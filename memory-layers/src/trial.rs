//! Tests on past answers whether the layers predict better than FSRS.
//!
//! The answers are walked through in order. Every prediction is made with only
//! what was known on that day, and FSRS gets parameters fitted to the same
//! earlier answers, as in the public benchmark of FSRS.
//!
//! What counts as passing is fixed here, before anyone has seen a result.

use crate::layers::{Estimate, Layers};
use crate::memory::{Grid, Memory, PLAIN};
use crate::{Answer, Group};
use fsrs::{check_and_fill_parameters, compute_parameters, ComputeParametersInput};
use fsrs::{FSRSItem, FSRSReview, TrainingConfig, DEFAULT_PARAMETERS};

/// With fewer predictions or days the result says more about chance.
pub const MIN_PREDICTIONS: usize = 1000;
pub const MIN_DAYS: usize = 30;
/// The layers have to make at least this much less error than FSRS. In invented
/// learners this is about where weak systems start to gain from it.
pub const MIN_GAIN: f64 = 0.003;
/// This much of it has to come from systems and topics, or it is only another
/// way to judge single cards.
pub const MIN_GAIN_FROM_GROUPS: f64 = 0.001;

/// The answers are cut into six parts. Each but the first is predicted from
/// the parts before it.
const PARTS: usize = 6;
/// The layers look at all cards again after so many days.
const REFRESH: i32 = 7;
const WEAKEST: usize = 3;
/// Anki trains FSRS this long. With less, the layers would be compared with a
/// weaker FSRS than the user has.
const EPOCHS: usize = 8;

#[derive(Clone, Debug, PartialEq)]
pub struct Trial {
    /// How many answers were predicted, on how many days.
    pub predictions: usize,
    pub days: usize,
    /// How much less error the layers make than FSRS.
    pub gain: Gain,
    /// The same against cards that learn alone, so what systems and topics add.
    pub gain_from_groups: Gain,
    /// The systems that looked weakest before their answers were predicted.
    pub weakest: Weakest,
    pub checks: Checks,
    pub verdict: Verdict,
    /// How each system and topic goes now, by number. None without answers.
    pub systems: Vec<Option<Standing>>,
    pub topics: Vec<Option<Standing>>,
}

/// The share of error saved, and the range that holds the truth 95 times in 100.
#[derive(Clone, Copy, Debug, Default, PartialEq)]
pub struct Gain {
    pub share: f64,
    pub low: f64,
    pub high: f64,
}

/// What was expected of the weakest systems and what came, as shares recalled.
#[derive(Clone, Copy, Debug, Default, PartialEq)]
pub struct Weakest {
    pub answers: usize,
    pub recalled: f64,
    pub fsrs: f64,
    pub layers: f64,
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
    /// Systems and topics are a reason for it, and not by luck.
    pub is_from_groups: bool,
}

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum Verdict {
    /// Too few answers to tell.
    TooEarly,
    /// Every check is met.
    Passed,
    /// FSRS alone predicts as well, or systems and topics add nothing.
    Failed,
    /// Neither is sure yet.
    Unclear,
}

/// How long the cards of a group last, compared with all the user's cards.
#[derive(Clone, Copy, Debug, PartialEq)]
pub struct Standing {
    /// 0.8 lasts about a fifth shorter.
    pub lasting: f64,
    /// Whether the answers show for sure that it differs.
    pub is_clear: bool,
    pub tests: usize,
}

/// `answers` have to be in the order they were given, and `groups` has the
/// place of every card.
pub fn run(answers: &[Answer], groups: &[Group]) -> Trial {
    let tests = test_days(answers, groups.len());
    let mut errors = Vec::new();
    let mut weakest = Weakest::default();
    for part in parts(&tests) {
        errors.extend(predict(answers, groups, part, &mut weakest));
    }
    let days = by_day(&errors);
    let against = |other: fn(&Day) -> f64| -> Gain {
        gain(&days.iter().map(|day| (day.layers, other(day))).collect::<Vec<_>>())
    };
    let gain = against(|day| day.fsrs);
    let gain_from_groups = against(|day| day.alone);
    if weakest.answers > 0 {
        let count = weakest.answers as f64;
        weakest.recalled /= count;
        weakest.fsrs /= count;
        weakest.layers /= count;
    }
    let checks = Checks {
        is_enough: errors.len() >= MIN_PREDICTIONS && days.len() >= MIN_DAYS,
        is_better: gain.share >= MIN_GAIN,
        is_steady: gain.low > 0.0,
        is_from_groups: gain_from_groups.share >= MIN_GAIN_FROM_GROUPS && gain_from_groups.low > 0.0,
    };
    let verdict = if !checks.is_enough {
        Verdict::TooEarly
    } else if checks.is_better && checks.is_steady && checks.is_from_groups {
        Verdict::Passed
    } else if gain.high < MIN_GAIN || gain_from_groups.high < MIN_GAIN_FROM_GROUPS {
        Verdict::Failed
    } else {
        Verdict::Unclear
    };
    let (systems, topics) = standings(answers, groups);
    Trial {
        predictions: errors.len(),
        days: days.len(),
        gain,
        gain_from_groups,
        weakest,
        checks,
        verdict,
        systems,
        topics,
    }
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

// MARK: - Predicting

/// The errors of one prediction, as in log loss.
struct Error {
    day: i32,
    fsrs: f64,
    alone: f64,
    layers: f64,
}

fn predict(
    answers: &[Answer],
    groups: &[Group],
    (start, end): (i32, i32),
    weakest: &mut Weakest,
) -> Vec<Error> {
    let mut memory = Memory::new(parameters(answers, groups.len(), start), groups.len());
    let mut layers = Layers::new(groups.to_vec());
    let mut alone = Layers::of_cards_alone(groups.len());
    let mut errors = Vec::new();
    let mut weak: Vec<u32> = Vec::new();
    let mut next_refresh = start;
    for answer in answers.iter().take_while(|answer| answer.day < end) {
        let card = answer.card as usize;
        if answer.day >= next_refresh {
            if next_refresh == start {
                layers.settle(&memory.evidence);
                alone.settle(&memory.evidence);
                weak = weakest_systems(&layers, groups);
            } else {
                layers.refresh(&memory.evidence);
                alone.refresh(&memory.evidence);
            }
            next_refresh = answer.day + REFRESH;
        }
        // What the card showed before this answer.
        let evidence = memory.evidence[card];
        let Some(test) = memory.answer(card, answer.day, answer.rating) else { continue };
        if answer.day < start {
            continue;
        }
        layers.touch(card);
        alone.touch(card);
        let fsrs = f64::from(test.recall[PLAIN]);
        let by_layers = expected(&layers.card(card, &evidence), &test.recall);
        let error = |recall: f64| -if test.passed { recall } else { 1.0 - recall }.ln();
        errors.push(Error {
            day: answer.day,
            fsrs: error(fsrs),
            alone: error(expected(&alone.card(card, &evidence), &test.recall)),
            layers: error(by_layers),
        });
        if weak.contains(&groups[card].system) {
            weakest.answers += 1;
            weakest.recalled += f64::from(u8::from(test.passed));
            weakest.fsrs += fsrs;
            weakest.layers += by_layers;
        }
    }
    errors
}

fn expected(chances: &Grid, recall: &Grid) -> f64 {
    let sum: f32 = chances.iter().zip(recall).map(|(chance, recall)| chance * recall).sum();
    f64::from(sum).clamp(0.001, 0.999)
}

fn weakest_systems(layers: &Layers, groups: &[Group]) -> Vec<u32> {
    let mut systems: Vec<u32> = groups.iter().map(|group| group.system).collect();
    systems.sort_unstable();
    systems.dedup();
    systems.sort_by(|a, b| layers.system(*a as usize).mean.total_cmp(&layers.system(*b as usize).mean));
    // The better half is not weak.
    systems.truncate(WEAKEST.min(systems.len() / 2));
    systems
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

#[derive(Clone, Copy, Default)]
struct Day {
    day: i32,
    fsrs: f64,
    alone: f64,
    layers: f64,
}

fn by_day(errors: &[Error]) -> Vec<Day> {
    let mut days: Vec<Day> = Vec::new();
    for error in errors {
        if days.last().map(|day| day.day) != Some(error.day) {
            days.push(Day { day: error.day, ..Day::default() });
        }
        if let Some(day) = days.last_mut() {
            day.fsrs += error.fsrs;
            day.alone += error.alone;
            day.layers += error.layers;
        }
    }
    days
}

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

// MARK: - Now

type Standings = (Vec<Option<Standing>>, Vec<Option<Standing>>);

/// How the systems and topics stand after every answer so far.
fn standings(answers: &[Answer], groups: &[Group]) -> Standings {
    let end = answers.last().map_or(0, |answer| answer.day + 1);
    let mut memory = Memory::new(parameters(answers, groups.len(), end), groups.len());
    let mut layers = Layers::new(groups.to_vec());
    let count = |of: fn(&Group) -> u32| groups.iter().map(|group| of(group) as usize + 1).max().unwrap_or(0);
    let mut in_system = vec![0; count(|group| group.system)];
    let mut in_topic = vec![0; count(|group| group.topic)];
    for answer in answers {
        let card = answer.card as usize;
        if memory.answer(card, answer.day, answer.rating).is_some() {
            in_system[groups[card].system as usize] += 1;
            in_topic[groups[card].topic as usize] += 1;
        }
    }
    layers.settle(&memory.evidence);

    let all: usize = in_system.iter().sum();
    let usual = in_system.iter().enumerate().map(|(system, tests)| layers.system(system).mean * *tests as f64);
    let usual = usual.sum::<f64>() / all.max(1) as f64;
    let standing = |estimate: Estimate, tests: usize| {
        let difference = estimate.mean - usual;
        (tests > 0).then(|| Standing {
            lasting: difference.exp(),
            is_clear: difference.abs() > 2.0 * estimate.spread,
            tests,
        })
    };
    (
        in_system.iter().enumerate().map(|(system, tests)| standing(layers.system(system), *tests)).collect(),
        in_topic.iter().enumerate().map(|(topic, tests)| standing(layers.topic(topic), *tests)).collect(),
    )
}

#[cfg(test)]
mod tests {
    use super::*;

    /// Every card on a rhythm of its own, and every third one weak.
    fn answers() -> (Vec<Answer>, Vec<Group>) {
        let groups: Vec<Group> = (0..90).map(|card| Group { system: card % 3, topic: card % 3 }).collect();
        let mut answers = Vec::new();
        for day in 0..120 {
            for card in 0..90u32 {
                if day % (2 + card as i32 % 7) == 0 {
                    let forgot = card % 3 == 0 && (day + card as i32) % 4 == 0;
                    answers.push(Answer { card, day, rating: if forgot { 1 } else { 3 } });
                }
            }
        }
        (answers, groups)
    }

    #[test]
    fn the_parts_follow_each_other_and_never_cut_a_day() {
        let (answers, groups) = answers();
        let days = test_days(&answers, groups.len());
        let parts = parts(&days);
        assert_eq!(parts.len(), PARTS - 1);
        assert!(parts.windows(2).all(|pair| pair[0].1 == pair[1].0));
        assert_eq!(parts.last().map(|part| part.1), Some(120));
        assert!(days.iter().filter(|day| **day < parts[0].0).count() * 10 > days.len());
    }

    /// A trial that knows the future would always pass.
    #[test]
    fn what_comes_later_changes_no_prediction() {
        let (answers, groups) = answers();
        let part = (40, 60);
        let mut changed = answers.clone();
        changed.iter_mut().filter(|answer| answer.day >= 60).for_each(|answer| answer.rating = 1);
        let mut weakest = [Weakest::default(); 2];
        let errors = predict(&answers, &groups, part, &mut weakest[0]);
        let same = predict(&changed, &groups, part, &mut weakest[1]);
        assert!(errors.len() > 100);
        assert!(errors.iter().all(|error| (40..60).contains(&error.day)));
        assert_eq!(weakest[0], weakest[1]);
        assert!(errors.iter().zip(&same).all(|(a, b)| a.fsrs == b.fsrs && a.layers == b.layers && a.alone == b.alone));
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
