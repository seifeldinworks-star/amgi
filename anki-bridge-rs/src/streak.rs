//! Days of study in a row, by one rule for every screen of the phone and the Mac.

use serde::{Deserialize, Serialize};
use std::collections::HashMap;

/// The days that a screen loads, today included. No streak is longer.
const WINDOW: i32 = 365;
/// A freeze covers one missed day, and the next one is ready a week later.
const DAYS_PER_FREEZE: i32 = 7;

#[derive(Deserialize)]
pub struct Request {
    /// The answers of each day: 0 is today, -1 yesterday.
    pub totals: HashMap<i32, u32>,
    /// Whether one missed day a week is forgiven.
    pub freezes: bool,
}

#[derive(Debug, Default, PartialEq, Serialize)]
pub struct Answer {
    /// Days with an answer. A frozen day is not counted.
    pub days: u32,
    /// The missed days inside the streak that a freeze covered, newest first.
    pub frozen: Vec<i32>,
}

/// Counts back from today, or from yesterday while today has only begun.
pub fn run(request: &Request) -> Answer {
    let studied = |day: i32| request.totals.get(&day).is_some_and(|&answers| answers > 0);
    let mut answer = Answer::default();
    let (mut pending, mut last_frozen) = (None, None);
    let start = if studied(0) { 0 } else { -1 };
    for day in (1 - WINDOW..=start).rev() {
        if studied(day) {
            answer.days += 1;
            // Only a day with studying on both sides was saved by a freeze; the
            // day before the first answer ever was not.
            answer.frozen.extend(pending.take());
        } else {
            let is_ready = last_frozen.is_none_or(|last: i32| last - day >= DAYS_PER_FREEZE);
            if !request.freezes || pending.is_some() || !is_ready {
                break;
            }
            (pending, last_frozen) = (Some(day), Some(day));
        }
    }
    answer
}

#[cfg(test)]
mod tests {
    use super::*;

    fn streak(studied: &[i32], freezes: bool) -> (u32, Vec<i32>) {
        let answer = run(&Request { totals: studied.iter().map(|&day| (day, 1)).collect(), freezes });
        (answer.days, answer.frozen)
    }

    #[test]
    fn days_in_a_row_count_back_from_today() {
        assert_eq!(streak(&[0, -1, -2], false).0, 3);
        assert_eq!(streak(&[], true), (0, vec![]));
        // A day without answers may still be in the list.
        let totals = HashMap::from([(0, 1), (-1, 0), (-2, 9)]);
        assert_eq!(run(&Request { totals, freezes: false }).days, 1);
    }

    #[test]
    fn a_today_that_has_only_begun_breaks_nothing_and_uses_no_freeze() {
        assert_eq!(streak(&[-1, -2], false), (2, vec![]));
        assert_eq!(streak(&[-1, -2], true), (2, vec![]));
    }

    #[test]
    fn one_missed_day_is_forgiven_but_not_counted() {
        assert_eq!(streak(&[0, -1, -3, -4], true), (4, vec![-2]));
        assert_eq!(streak(&[0, -1, -3, -4], false), (2, vec![]));
        assert_eq!(streak(&[-2, -3], true), (2, vec![-1]));
    }

    #[test]
    fn two_missed_days_in_a_row_break_it() {
        assert_eq!(streak(&[0, -1, -4, -5], true), (2, vec![]));
        assert_eq!(streak(&[-3, -4], true), (0, vec![]));
    }

    #[test]
    fn the_next_freeze_is_ready_a_week_later() {
        // Missed -2 and -5: too close. Missed -2 and -9: a week apart.
        assert_eq!(streak(&[0, -1, -3, -4, -6, -7], true).0, 4);
        assert_eq!(streak(&[0, -1, -3, -4, -5, -6, -7, -8, -10, -11], true), (10, vec![-2, -9]));
    }

    #[test]
    fn the_day_before_the_first_answer_is_no_freeze() {
        assert_eq!(streak(&[0], true), (1, vec![]));
    }

    #[test]
    fn a_year_counts_in_full_and_nothing_beyond_it() {
        let days: Vec<i32> = (-399..=0).collect();
        assert_eq!(streak(&days, false).0, 365);
    }
}
