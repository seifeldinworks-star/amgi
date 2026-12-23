//! Hands the answers of the collection to `memory-layers`, which tests whether
//! the RWKV network predicts them better than FSRS. Only reads.

use crate::memory_trial::{kept, name, LogRow};
use memory_layers::duel;
use memory_layers::rwkv::{Model, Replay, Review};
use memory_layers::trial::Verdict;
use serde::Deserialize;
use serde_json::{json, Value};
use std::collections::HashMap;

/// Every entry of the study log whose card still exists, with how many days
/// ago it was. A card in a filtered deck counts for its own deck.
pub const LOG: &str = "select r.id, r.cid, c.nid, case c.odid when 0 then c.did else c.odid end, \
                              (?1 - 1 - r.id / 1000) / 86400, r.ease, r.time, r.type, r.factor \
                         from revlog r join cards c on c.id = r.cid where r.id / 1000 < ?1 order by r.id";

/// time, card, note, deck, days ago, button, milliseconds taken, kind, factor
#[derive(Clone, Copy, Deserialize)]
pub struct DuelRow(i64, i64, i64, i64, i32, u8, i64, u8, i64);

#[derive(Deserialize)]
pub struct Request {
    /// The path of the weight file.
    pub weights: String,
}

/// `now` is in milliseconds, on the day that is 0 days ago.
pub fn run(model: &Model, log: &[DuelRow], now: i64) -> Value {
    let mut cards = Numbers::default();
    let mut notes = Numbers::default();
    let mut decks = Numbers::default();
    let reviews: Vec<Review> = log
        .iter()
        .map(|&DuelRow(time, card, note, deck, days, button, taken, _, _)| Review {
            card: cards.number(card),
            note: notes.number(note),
            deck: decks.number(deck),
            day: -days,
            time,
            taken: taken.clamp(0, i64::from(u32::MAX)) as u32,
            rating: button,
        })
        .collect();
    let log: Vec<LogRow> =
        log.iter().map(|&DuelRow(_, card, _, _, days, button, _, kind, factor)| LogRow(card, days, button, kind, factor)).collect();
    let places = cards.0.iter().map(|(id, place)| (*id, *place as usize)).collect();
    let reviews: Vec<Review> = kept(&places, &log).into_iter().map(|(row, _)| reviews[row]).collect();

    let (duel, mut replay) = duel::run(&reviews, model, 0);
    let mut recall: Vec<(i64, f32)> = Vec::new();
    if duel.verdict == Verdict::Passed {
        let last: HashMap<u32, Review> = reviews.iter().map(|review| (review.card, *review)).collect();
        let (today, earlier): (Vec<_>, Vec<_>) =
            cards.0.iter().filter_map(|(id, place)| Some((*id, last.get(place)?))).partition(|(_, last)| last.day == 0);
        // As tested: what today was like says nothing about the other cards yet.
        let ask = |replay: &Replay, asked: Vec<(i64, &Review)>| -> Vec<(i64, f32)> {
            asked.into_iter().map(|(id, last)| (id, replay.expected(&Review { day: 0, time: now, taken: 0, ..*last }))).collect()
        };
        recall = ask(&replay, earlier);
        for review in reviews.iter().filter(|review| review.day == 0) {
            replay.learn(review);
        }
        recall.extend(ask(&replay, today));
    }
    let checks = duel.checks;
    let back = duel.coming_back;
    json!({
        "predictions": duel.predictions,
        "days": duel.days,
        "gain": [duel.gain.share, duel.gain.low, duel.gain.high],
        "periods": duel.periods,
        "comingBack": { "answers": back.answers, "recalled": back.recalled, "fsrs": back.fsrs, "rwkv": back.rwkv },
        "sure": { "answers": duel.sure.answers, "recalled": duel.sure.recalled, "holds": duel.sure.holds },
        "checks": [checks.is_enough, checks.is_better, checks.is_steady, checks.is_current],
        "verdict": name(duel.verdict),
        "cards": recall.iter().map(|(id, _)| id).collect::<Vec<_>>(),
        "recall": recall.iter().map(|(_, recall)| recall).collect::<Vec<_>>(),
    })
}

/// Numbers ids from 0 in the order they come.
#[derive(Default)]
struct Numbers(HashMap<i64, u32>);

impl Numbers {
    fn number(&mut self, id: i64) -> u32 {
        let next = self.0.len() as u32;
        *self.0.entry(id).or_insert(next)
    }
}
