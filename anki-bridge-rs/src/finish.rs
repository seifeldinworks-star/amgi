//! How long a deck takes until its last new card is learned, with every review
//! on the way.
//!
//! Three things make up the time: how many cards come up, how long each takes,
//! and how much this user differs from others. The first two are counted from
//! the cards themselves. The third is a formula of twelve signals, fitted on the
//! past of 925 people and then checked once on 889 others. There a single deck
//! was 26 to 33% off as a rule when the days a week were known, against 36 to
//! 41% for a flat time for each new card. Hundreds of signals and a much bigger
//! model did no better, so what is left is what people do differently later.
//!
//! The days a week matter as much as all the rest, and the past says little
//! about them. So there is an answer for each, and the user chooses.

use crate::study_log::Entry;
use crate::times::{self, Took};
use serde::{Deserialize, Serialize};
use std::collections::HashMap;

#[derive(Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct Request {
    pub deck: i64,
    /// Those that come up some day, so without the suspended ones.
    pub new_cards: u32,
    pub started_today: u32,
    /// New cards on each day of study.
    pub limit: u32,
}

#[derive(Debug, PartialEq, Serialize)]
#[serde(rename_all = "camelCase")]
pub struct Answer {
    /// For one to seven days of study a week.
    pub plans: Vec<Plan>,
    /// How many days a week the deck was studied lately, or all decks while it is
    /// too new to tell.
    pub usual_days: Option<u32>,
    /// See `LIKELY`.
    pub likely: [f64; 2],
    /// Whether the user has studied long enough for their own pace to show.
    pub settled: bool,
}

#[derive(Clone, Copy, Debug, PartialEq, Serialize)]
pub struct Plan {
    /// From today to the last new card, today included.
    pub days: u32,
    pub seconds: f64,
}

/// Without a limit there is no plan, and the time is that of Anki's default.
const USUAL_LIMIT: u32 = 20;
/// Where the truth lay for half of the people it was checked on, as shares of
/// the estimate.
const LIKELY: [f64; 2] = [0.7, 1.3];
/// The user's pace moves most in the first study days, and again in those after
/// a break of this many days.
const SETTLED_AFTER: usize = 7;
const LONG_BREAK: i32 = 30;
/// The days that say how often a deck is studied.
const HABIT: i32 = 28;

/// `cards` are those of the deck, with whether they are suspended.
pub fn run(request: &Request, log: &[Entry], cards: &HashMap<i64, bool>) -> Answer {
    let log: Vec<&Entry> = log.iter().filter(|entry| entry.button > 0).collect();
    let took = times::seconds(&log);
    let all = Past::new(log.iter().copied().zip(took.iter().copied()));
    let deck = Past::new(log.iter().copied().zip(took).filter(|(entry, _)| cards.contains_key(&entry.card)));
    let started: Vec<&Card> =
        deck.cards.iter().filter(|(id, _)| cards.get(id) == Some(&false)).map(|(_, card)| card).collect();

    let limit = if request.limit > 0 { request.limit } else { USUAL_LIMIT };
    // What was learned today is part of today's cards.
    let study_days = (request.new_cards + request.started_today).div_ceil(limit).max(1);
    let plans = (1..=7)
        .map(|days_a_week| {
            let days = (study_days * 7).div_ceil(days_a_week);
            let share = f64::from(days_a_week) / 7.0;
            Plan { days, seconds: seconds(f64::from(request.new_cards), f64::from(days), share, &started, &deck, &all) }
        })
        .collect();
    let usual_days = deck.usual_days().or_else(|| all.usual_days());
    Answer { plans, usual_days, likely: LIKELY, settled: all.days_since_break() >= SETTLED_AFTER }
}

// MARK: - The past

struct Card {
    /// Days ago.
    first: i32,
    last: i32,
    /// Between the last two days it was studied; 0 after a single one.
    gap: i32,
    /// The first answer of its last day.
    rating: u8,
    /// Days that began with Again, without the first.
    lapses: u32,
    /// Study days before today.
    days: u32,
}

/// The cards studied on one day and their seconds: those that were new then,
/// and all others.
type Day = [Took; 2];

struct Past {
    /// The study days before today with how long ago they were, oldest first.
    days: Vec<(i32, Day)>,
    cards: HashMap<i64, Card>,
}

impl Past {
    fn new<'a>(log: impl Iterator<Item = (&'a Entry, f64)>) -> Self {
        let mut days: Vec<(i32, Day)> = Vec::new();
        let mut cards: HashMap<i64, Card> = HashMap::new();
        for (entry, seconds) in log {
            let ago = entry.days_ago;
            if days.last().is_none_or(|day| day.0 != ago) {
                days.push((ago, Day::default()));
            }
            let (rating, is_new_day) = (entry.rating(), cards.get(&entry.card).is_none_or(|card| card.last != ago));
            let card = cards.entry(entry.card).or_insert(Card { first: ago, last: ago, gap: 0, rating, lapses: 0, days: 0 });
            if card.last != ago {
                *card = Card { gap: card.last - ago, last: ago, rating, lapses: card.lapses + u32::from(rating == 1), ..*card };
            }
            card.days += u32::from(is_new_day && ago > 0);
            let took = &mut days.last_mut().expect("just added").1[usize::from(card.first != ago)];
            took.0 += f64::from(is_new_day);
            took.1 += seconds;
        }
        days.retain(|day| day.0 > 0);
        Self { days, cards }
    }

    /// All days together, where the newest count most.
    fn recent(&self) -> Day {
        const HALF_LIFE: f64 = 10.0;
        let mut sum = Day::default();
        for ((_, day), weight) in self.days.iter().rev().zip(times::weights(HALF_LIFE)) {
            for (sum, took) in sum.iter_mut().zip(day) {
                sum.0 += weight * took.0;
                sum.1 += weight * took.1;
            }
        }
        sum
    }

    /// The share of the last days that were study days, and the new cards and
    /// the seconds on each of them. A user who began since then has fewer days.
    fn lately(&self, days: i32) -> [f64; 3] {
        let count = f64::from(self.days.first().map_or(1, |day| day.0).clamp(1, days));
        let mut sum = [0.0; 3];
        for (_, [new, others]) in self.days.iter().rev().take_while(|day| day.0 <= days) {
            sum[0] += 1.0;
            sum[1] += new.0;
            sum[2] += new.1 + others.1;
        }
        sum.map(|sum| sum / count)
    }

    /// How often the new cards of the last 30 days came up, against those of
    /// others. 1 when it is not known.
    fn new_cards_come_back(&self) -> f64 {
        const DAYS: i32 = 30;
        const LEAN: f64 = 30.0;
        if self.days.first().is_none_or(|day| day.0 < DAYS) {
            return 1.0;
        }
        let new = self.days.iter().filter(|day| day.0 <= DAYS);
        let expected: f64 = new.map(|(ago, [new, _])| new.0 * days_of_new_card(f64::from(ago - 1))).sum();
        let cards = self.cards.values().filter(|card| (1..=DAYS).contains(&card.first));
        let studied: f64 = cards.map(|card| f64::from(card.days)).sum();
        (studied + LEAN) / (expected + LEAN)
    }

    fn days_since_break(&self) -> usize {
        let mut after = 0;
        for (index, day) in self.days.iter().enumerate().rev() {
            let next = self.days.get(index + 1).map_or(0, |next| next.0);
            if day.0 - next >= LONG_BREAK {
                break;
            }
            after += 1;
        }
        after
    }

    fn usual_days(&self) -> Option<u32> {
        let since = self.days_since_break();
        let first = self.days.get(self.days.len() - since)?.0;
        let days = first.min(HABIT);
        let studied = self.days.iter().filter(|day| day.0 <= days).count();
        (days >= 7).then(|| ((studied as f64 / f64::from(days) * 7.0).round() as u32).clamp(1, 7))
    }
}

// MARK: - How many cards come up

/// The study days of a new card until it is this many days old, the first
/// included. They get rarer as it is known better.
fn days_of_new_card(age: f64) -> f64 {
    1.0 + 0.7103 * (age / 0.5787f64.exp()).ln_1p()
}

/// The study days of a card that has been started, in the coming days. The next
/// gap follows from the last one and its answer, and each one after it is
/// longer. A card that has waited long comes less often: many never do.
fn days_of_started_card(card: &Card, days: f64) -> f64 {
    const GROWTH: f64 = 0.1481;
    let factor: f64 = match (card.rating, card.lapses) {
        (0 | 1, _) => -2.2242,
        (4.., _) => 1.1488,
        (_, 2..) => -0.9457,
        _ => -0.4127,
    };
    let next = (factor.exp() * f64::from(card.gap).max(0.7).powf(0.7862)).max(0.5);
    let waited = f64::from(card.last);
    let left = days - (next - waited).max(0.0);
    let later = (left.max(0.0) * GROWTH / (next * (1.0 + GROWTH))).ln_1p() / GROWTH.ln_1p();
    let once = 1.0 / (1.0 + (-left / (0.25 * next + 0.5)).exp());
    let late = waited / next / 1.8881f64.exp();
    (-1.5756f64).exp() * (later + once) / (1.0 + late.powf(0.2768f64.exp()))
}

// MARK: - How long that takes

/// The seconds of a card on its first day and on any later one. Few answers in
/// the deck lean on those in all decks, and these on a typical user.
fn pace(deck: &Past, all: &Past) -> [f64; 2] {
    const TYPICAL: [f64; 2] = [30.0, 18.0];
    const TYPICAL_COUNTS: f64 = 400.0;
    const ALL_COUNT: [f64; 2] = [10.0, 20.0];
    const TYPICAL_CARDS: [f64; 2] = [20.0, 40.0];
    let (deck, all) = (deck.recent(), all.recent());
    let typical = all[0].0 * TYPICAL[0] + all[1].0 * TYPICAL[1];
    let slowness = (all[0].1 + all[1].1 + TYPICAL_COUNTS) / (typical + TYPICAL_COUNTS);
    [0, 1].map(|kind| {
        let usual = (all[kind].1 + TYPICAL_CARDS[kind] * TYPICAL[kind] * slowness) / (all[kind].0 + TYPICAL_CARDS[kind]);
        (deck[kind].1 + ALL_COUNT[kind] * usual) / (deck[kind].0 + ALL_COUNT[kind])
    })
}

fn seconds(new_cards: f64, days: f64, share: f64, started: &[&Card], deck: &Past, all: &Past) -> f64 {
    let old: f64 = started.iter().map(|card| days_of_started_card(card, days)).sum();
    // The new cards are spread over the days evenly.
    let ages = 0..days as u32;
    let new = new_cards * ages.map(|age| days_of_new_card(f64::from(age))).sum::<f64>() / days;
    let cards = old + new;
    let [first, later] = pace(deck, all);
    let counted = new_cards * first + (cards - new_cards) * later;

    let studied = deck.days.len() as f64;
    // What the deck itself says counts once it has been studied for a while.
    let own = 1.0 - (-studied / 8.0).exp();
    let (a_day, share) = ((new_cards / days).ln(), share.ln());
    let ([deck_days, _, deck_seconds], [_, all_new, all_seconds]) = (deck.lately(14), all.lately(60));
    let usual_seconds = |seconds: f64| ((seconds + 100.0) / (18.0 * cards / days + 100.0)).ln();
    // Each signal with its weight and the range it was fitted in.
    let signals = [
        (0.42758, share, -4.0943, 0.0),
        (0.05966, a_day * own, -0.084606, 4.3845),
        (-0.36532, later.ln(), 1.7309, 4.7182),
        (-0.20424, a_day, -0.15276, 4.5781),
        (0.34246, share * old / cards, -1.1654, 0.0),
        (0.15879, all.new_cards_come_back().ln() * own, -0.7834, 0.66172),
        (-0.060602, studied.ln_1p(), 0.0, 6.4615),
        (-0.25206, ((all_new + 1.0) / (new_cards / days + 1.0)).ln() * own, -3.3155, 2.3872),
        (0.19701, usual_seconds(all_seconds) * own, -2.8477, 2.3563),
        (0.22344, usual_seconds(deck_seconds) * own, -2.9025, 1.9147),
        (-0.2148, (deck_days + 0.07).ln() * own, -2.6593, 0.067659),
        (-0.088244, first.ln() * own, 0.0, 5.0266),
    ];
    let differs: f64 = signals.iter().map(|(weight, signal, low, high)| weight * signal.clamp(*low, *high)).sum();
    counted * (2.1264 + differs).exp()
}

#[cfg(test)]
mod tests {
    use super::*;

    /// `cards` on one day, one every `every` seconds.
    fn day(ago: i32, cards: std::ops::Range<i64>, every: i64) -> Vec<Entry> {
        let start = i64::from(1000 - ago) * 86_400_000;
        let answer = |(place, card)| Entry {
            card,
            days_ago: ago,
            time: start + place as i64 * every * 1000,
            taken: 1000,
            button: 3,
            ..Entry::default()
        };
        cards.enumerate().map(answer).collect()
    }

    /// Ten new cards on each of the last days, all those before them again.
    fn study(days: std::ops::RangeInclusive<i32>, every: i64) -> Vec<Entry> {
        let first = *days.end();
        days.rev().flat_map(|ago| day(ago, 0..i64::from(first - ago + 1) * 10, every)).collect()
    }

    fn finish(new_cards: u32, limit: u32, log: &[Entry]) -> Answer {
        let cards = log.iter().map(|entry| (entry.card, false)).collect();
        run(&Request { deck: 1, new_cards, started_today: 0, limit }, log, &cards)
    }

    #[test]
    fn there_is_a_plan_for_each_number_of_days_a_week() {
        let plans = finish(300, 20, &study(1..=20, 10)).plans;
        assert_eq!(plans.iter().map(|plan| plan.days).collect::<Vec<_>>(), [105, 53, 35, 27, 21, 18, 15]);
        // Who studies more often sees more of the reviews on the way.
        assert!(plans[0].seconds < plans[6].seconds && plans.iter().all(|plan| plan.seconds > 0.0));
    }

    #[test]
    fn what_was_learned_today_is_part_of_today() {
        let cards = HashMap::new();
        let days = |new_cards, started_today| {
            run(&Request { deck: 1, new_cards, started_today, limit: 30 }, &[], &cards).plans[6].days
        };
        assert_eq!((days(290, 10), days(290, 11), days(5, 0)), (10, 11, 1));
    }

    #[test]
    fn a_new_user_gets_a_typical_time_and_then_their_own() {
        let typical = finish(600, 20, &[]);
        let minutes = typical.plans[6].seconds / 60.0 / 600.0;
        assert!((0.8..3.0).contains(&minutes), "{minutes} minutes for each new card");
        assert!(!typical.settled && typical.usual_days.is_none());
        let after = |days, every| finish(600, 20, &study(1..=days, every)).plans[6].seconds;
        assert!(after(3, 60) > after(3, 6) * 1.3 && after(15, 60) > after(15, 6) * 2.5);
    }

    #[test]
    fn each_deck_has_its_own_pace() {
        // Cards of a second and of a minute, studied on the same days.
        let log: Vec<Entry> = (1..=20)
            .rev()
            .flat_map(|ago| [day(ago, 0..30, 1), day(ago, 100..130, 60).into_iter().map(later).collect()].concat())
            .collect();
        fn later(entry: Entry) -> Entry {
            Entry { time: entry.time + 3_600_000, ..entry }
        }
        let of = |cards: std::ops::Range<i64>| {
            let cards = cards.map(|card| (card, false)).collect();
            run(&Request { deck: 1, new_cards: 200, started_today: 0, limit: 20 }, &log, &cards).plans[6].seconds
        };
        assert!(of(100..130) > of(0..30) * 2.5, "{} {}", of(100..130), of(0..30));
    }

    #[test]
    fn suspended_cards_bring_no_reviews() {
        let log = study(1..=20, 10);
        let with = |is_suspended| {
            let cards = log.iter().map(|entry| (entry.card, is_suspended)).collect();
            run(&Request { deck: 1, new_cards: 50, started_today: 0, limit: 10 }, &log, &cards).plans[6].seconds
        };
        assert!(with(true) < with(false));
    }

    #[test]
    fn a_card_comes_back_as_often_as_its_history_says() {
        let card = |gap, last, rating| Card { first: 99, last, gap, rating, lapses: 0, days: 5 };
        let often = |card: Card| days_of_started_card(&card, 60.0);
        assert!(often(card(3, 1, 3)) > often(card(30, 1, 3)) && often(card(30, 1, 3)) > often(card(300, 1, 3)));
        assert!(often(card(10, 1, 1)) > often(card(10, 1, 3)) && often(card(10, 1, 3)) > often(card(10, 1, 4)));
        // One that was left lying for ten times its gap rarely comes at all.
        assert!(often(card(10, 100, 3)) < often(card(10, 10, 3)));
        assert_eq!(days_of_new_card(0.0), 1.0);
    }

    #[test]
    fn the_usual_days_are_those_since_the_last_long_break() {
        let days = |ago: &[i32]| {
            let log: Vec<Entry> = ago.iter().flat_map(|ago| day(*ago, 0..3, 10)).collect();
            let answer = finish(100, 20, &log);
            (answer.usual_days, answer.settled)
        };
        assert_eq!(days(&(1..=28).rev().collect::<Vec<_>>()), (Some(7), true));
        assert_eq!(days(&[28, 26, 23, 21, 19, 16, 14, 12, 9, 7, 5, 2]), (Some(3), true));
        // Every day before a break, twice in the week after it.
        let back: Vec<i32> = (60..=90).rev().chain([8, 3]).collect();
        assert_eq!(days(&back), (Some(2), false));
        assert_eq!(days(&[3, 2, 1]), (None, false), "too early to say");
        assert_eq!(days(&[45, 44, 43]), (None, false), "nothing for a month");
    }

    #[test]
    fn a_new_deck_starts_with_the_days_of_all_decks() {
        let mut log = study(1..=20, 10);
        log.extend(day(0, 900..905, 10));
        let cards = (900..905).map(|card| (card, false)).collect();
        let answer = run(&Request { deck: 2, new_cards: 100, started_today: 5, limit: 20 }, &log, &cards);
        assert_eq!((answer.usual_days, answer.settled), (Some(7), true));
    }
}
