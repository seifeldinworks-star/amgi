//! The study log: every answer the user gave and every change made to a card by
//! hand, from Anki's table `revlog`. Everything that learns from the past asks
//! here, so what an answer is, what cramming is and where the history of a card
//! starts is decided once.

use crate::aux::{query, rows};
use anki::backend::Backend;
use serde::de::value::SeqAccessDeserializer;
use serde::de::{SeqAccess, Visitor};
use serde::{Deserialize, Deserializer};
use serde_json::json;
use std::collections::HashMap;
use std::marker::PhantomData;

/// The fields of `Entry`, in their order. `?1` is when the next day starts.
const COLUMNS: &str =
    "r.id, r.cid, (?1 - 1 - r.id / 1000) / 86400, r.ease, r.time, r.type, r.factor, r.lastIvl";

#[derive(Clone, Copy, Debug, Default, Deserialize)]
pub struct Entry {
    /// When, in milliseconds. No two entries have the same.
    pub time: i64,
    pub card: i64,
    pub days_ago: i32,
    /// 1 is Again and 4 is Easy. A change made by hand has 0.
    pub button: i64,
    /// How long the answer took, in milliseconds.
    pub taken: i64,
    pub kind: i64,
    /// The ease, or the difficulty with FSRS. 0 where nothing was scheduled.
    pub factor: i64,
    /// In days, or in seconds below zero.
    pub last_interval: i64,
}

pub const LEARNING: i64 = 0;
pub const REVIEW: i64 = 1;
pub const RELEARNING: i64 = 2;
const FILTERED: i64 = 3;
const MANUAL: i64 = 4;

impl Entry {
    pub fn rating(&self) -> u8 {
        self.button.clamp(0, 4) as u8
    }

    /// An answer that says something about the memory. Cramming does not.
    pub fn is_answer(&self) -> bool {
        self.button > 0 && !self.is_cramming()
    }

    /// An answer in a filtered deck that does not reschedule. It changes nothing.
    fn is_cramming(&self) -> bool {
        self.kind == FILTERED && self.factor == 0
    }

    /// An answer in the steps of a card that is new or learned from the start.
    pub fn is_learning(&self) -> bool {
        self.kind == LEARNING && self.button > 0
    }

    /// An answer in the steps of a new or a forgotten card.
    pub fn is_in_steps(&self) -> bool {
        matches!(self.kind, LEARNING | RELEARNING)
    }

    /// An answer after at least a day, by the rule of `calculate_true_retention`.
    pub fn is_test(&self) -> bool {
        self.kind == REVIEW || self.last_interval <= -86_400 || self.last_interval >= 1
    }

    fn is_reset(&self) -> bool {
        self.kind == MANUAL && self.factor == 0
    }
}

/// Where a card belongs. In a filtered deck it keeps its own deck.
#[derive(Clone, Copy, Deserialize)]
pub struct Home {
    pub note: i64,
    pub deck: i64,
}

// MARK: - Reading

/// The whole log, the oldest entry first. A big collection has a million.
pub fn all(backend: &Backend, next_day_at: i64) -> Result<Vec<Entry>, Vec<u8>> {
    let sql = format!("select {COLUMNS} from revlog r where r.id / 1000 < ?1 order by r.id");
    rows(&query(backend, &sql, json!([next_day_at]))?)
}

pub enum Part {
    /// From this time on, in milliseconds.
    Since(i64),
    Card(i64),
}

/// Leaves out cards that no longer exist. RWKV asks for the answers of today
/// and of one card at every single answer, so this must not read more.
pub fn of_known_cards(backend: &Backend, next_day_at: i64, part: Part) -> Result<Vec<(Entry, Home)>, Vec<u8>> {
    let (condition, value) = match part {
        Part::Since(time) => ("r.id >= ?2", time),
        Part::Card(card) => ("r.cid = ?2", card),
    };
    let sql = format!(
        "select {COLUMNS}, c.nid, case c.odid when 0 then c.did else c.odid end \
           from revlog r join cards c on c.id = r.cid \
          where r.id / 1000 < ?1 and {condition} order by r.id"
    );
    let log: Vec<Row<Home>> = rows(&query(backend, &sql, json!([next_day_at, value]))?)?;
    Ok(log.into_iter().map(|Row(entry, home)| (entry, home)).collect())
}

/// The last `count` times a button was pressed, the oldest first, and whether
/// it was the first time for the card. Cramming is among them.
pub fn latest(backend: &Backend, next_day_at: i64, count: usize) -> Result<Vec<(Entry, bool)>, Vec<u8>> {
    let sql = format!(
        "select {COLUMNS}, r.id = (select min(id) from revlog where cid = r.cid and ease > 0) \
           from revlog r where r.ease > 0 and r.id / 1000 < ?1 order by r.id desc limit ?2"
    );
    let log: Vec<Row<(i64,)>> = rows(&query(backend, &sql, json!([next_day_at, count]))?)?;
    Ok(log.into_iter().rev().map(|Row(entry, (is_first,))| (entry, is_first == 1)).collect())
}

/// How many entries there are before `time`, and the sum of their ids. Tells
/// whether that part of the log has changed.
pub fn mark(backend: &Backend, time: i64) -> Result<(i64, f64), Vec<u8>> {
    let found = query(backend, "select count(*), total(id) from revlog where id < ?", json!([time]))?;
    Ok(rows(&found)?.pop().unwrap_or_default())
}

/// An entry, and what the columns after it hold.
struct Row<More>(Entry, More);

impl<'de, More: Deserialize<'de>> Deserialize<'de> for Row<More> {
    fn deserialize<D: Deserializer<'de>>(deserializer: D) -> Result<Self, D::Error> {
        struct Columns<More>(PhantomData<More>);

        impl<'de, More: Deserialize<'de>> Visitor<'de> for Columns<More> {
            type Value = Row<More>;

            fn expecting(&self, formatter: &mut std::fmt::Formatter) -> std::fmt::Result {
                formatter.write_str("an entry and more columns")
            }

            fn visit_seq<A: SeqAccess<'de>>(self, mut row: A) -> Result<Self::Value, A::Error> {
                let entry = Entry::deserialize(SeqAccessDeserializer::new(&mut row))?;
                Ok(Row(entry, More::deserialize(SeqAccessDeserializer::new(row))?))
            }
        }

        deserializer.deserialize_seq(Columns(PhantomData))
    }
}

// MARK: - What FSRS learns from

/// The answers since each card was last learned from the start. A card without
/// a learning step has a past that nobody knows. Returns their places in `log`
/// with the numbers of their cards, which go up from 0.
pub fn kept<'a>(cards: &HashMap<i64, usize>, log: impl IntoIterator<Item = &'a Entry>) -> Vec<(usize, u32)> {
    #[derive(Clone, Default)]
    struct History {
        places: Vec<usize>,
        is_learning: bool,
    }
    let count = cards.values().max().map_or(0, |last| last + 1);
    let mut histories = vec![History::default(); count];
    for (place, entry) in log.into_iter().enumerate() {
        let Some(history) = cards.get(&entry.card).map(|card| &mut histories[*card]) else { continue };
        if entry.is_cramming() {
            continue;
        }
        // Reset, or learned again from the start.
        if entry.is_reset() || (entry.is_learning() && !history.is_learning) {
            history.places.clear();
        }
        history.is_learning = entry.is_learning();
        if entry.is_answer() && (entry.is_learning() || !history.places.is_empty()) {
            history.places.push(place);
        }
    }

    let mut kept: Vec<(usize, u32)> = histories
        .into_iter()
        .enumerate()
        .flat_map(|(card, history)| history.places.into_iter().map(move |place| (place, card as u32)))
        .collect();
    kept.sort_unstable();
    kept
}

#[cfg(test)]
mod tests {
    use super::*;

    fn entry(days_ago: i32, button: i64, kind: i64, factor: i64) -> Entry {
        Entry { card: 8, days_ago, button, kind, factor, ..Entry::default() }
    }

    /// The buttons that count for one card, by the days ago they were pressed.
    fn kept(log: &[(i32, i64, i64, i64)]) -> Vec<(i32, i64)> {
        let log: Vec<Entry> =
            log.iter().map(|&(days_ago, button, kind, factor)| entry(days_ago, button, kind, factor)).collect();
        let kept = super::kept(&HashMap::from([(7, 0), (8, 1)]), &log);
        assert!(kept.iter().all(|(_, card)| *card == 1));
        kept.into_iter().map(|(place, _)| (log[place].days_ago, log[place].button)).collect()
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
        let answers = log.iter().filter(|it| entry(it.0, it.1, it.2, it.3).is_answer());
        assert_eq!(answers.map(|it| it.0).collect::<Vec<_>>(), [9, 5, 1]);
    }

    #[test]
    fn cards_that_were_not_asked_for_are_left_out() {
        assert!(super::kept(&HashMap::from([(7, 0)]), &[entry(3, 3, 0, 0)]).is_empty());
    }

    #[test]
    fn only_an_answer_after_a_day_is_a_test() {
        let is_test = |kind, last_interval| Entry { kind, last_interval, ..Entry::default() }.is_test();
        assert!(is_test(REVIEW, 0));
        assert!(is_test(FILTERED, 3) && is_test(LEARNING, -86_400));
        assert!(!is_test(LEARNING, -600) && !is_test(RELEARNING, 0));
    }

    #[test]
    fn the_columns_after_an_entry_are_read_too() {
        let json = b"[[5000, 8, 2, 3, 4000, 1, 2500, 10, 70, 90]]";
        let log: Vec<Row<Home>> = serde_json::from_slice(json).unwrap();
        let Row(entry, home) = &log[0];
        assert_eq!((entry.time, entry.card, entry.last_interval), (5000, 8, 10));
        assert_eq!((home.note, home.deck), (70, 90));
    }
}
