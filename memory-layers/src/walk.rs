//! The way of the RWKV network through the past answers, a day at a time, and
//! what it expected of them before each day.
//!
//! This is the slow part of a [`crate::duel`]. So the way up to a few days ago
//! can be saved, to go on from there the next time. Answers that come in late,
//! as from another device, usually fall into the days after that.

use crate::rwkv::saved::Number;
use crate::rwkv::{Model, Replay, Review};
use std::hash::{DefaultHasher, Hash, Hasher};
use std::sync::Arc;

/// So many days before today are not saved yet.
const LATE: i32 = 3;
/// Count this up whenever the network learns, guesses or is saved another way,
/// or what an older version saved is taken for the same.
const VERSION: u32 = 1;

/// The chance to recall a card, as expected before the day.
#[derive(Clone, Copy, Debug, PartialEq)]
pub(crate) struct Guess {
    /// Asked on the day itself.
    pub known: f64,
    /// Asked at the answer before.
    pub dates: f64,
}

pub(crate) struct Walk {
    pub replay: Replay,
    /// One for each answer so far. None where nobody asked.
    guesses: Vec<Option<Guess>>,
}

/// Goes through the `reviews` before `today`, and guesses those that are
/// `asked`, also of today. Comes back with the guesses and, if there is
/// something new to save, with that. What was `saved` only counts if it is from
/// the same network and the first of the same `reviews`.
pub(crate) fn walk(
    reviews: &[Review], asked: &[bool], model: Arc<Model>, today: i32, saved: Option<&[u8]>,
) -> (Vec<Option<Guess>>, Replay, Option<Vec<u8>>) {
    let known = saved.and_then(|saved| Walk::read(saved, reviews, &model));
    // An answer that nobody asked about then cannot be guessed any more.
    let known = known.filter(|walk| walk.guesses.iter().zip(asked).all(|(guess, asked)| guess.is_some() || !asked));
    let mut walk = known.unwrap_or_else(|| Walk { replay: Replay::new(model), guesses: Vec::new() });
    let start = walk.guesses.len();
    walk.go_on(reviews, asked, today - LATE);
    let to_save = (walk.guesses.len() > start).then(|| walk.write(reviews));
    walk.go_on(reviews, asked, today);
    let Walk { replay, mut guesses } = walk;
    let left = guesses.len();
    for day in reviews[left..].chunk_by(|a, b| a.day == b.day) {
        guesses.extend(guess(&replay, day, &asked[guesses.len()..]));
    }
    (guesses, replay, to_save)
}

/// What is expected of the answers of a day before the first of them.
fn guess(replay: &Replay, day: &[Review], asked: &[bool]) -> Vec<Option<Guess>> {
    let Some(first) = day.first() else { return Vec::new() };
    let time = first.time - i64::from(first.taken);
    let guess = |review: &Review| {
        let known = f64::from(replay.expected(&Review { time, taken: 0, ..*review })).clamp(0.001, 0.999);
        let dates = replay.since(review.card).map_or(known, |(answered, curve)| {
            curve.recall((time - answered) as f64 / 86_400_000.0).clamp(0.001, 0.999)
        });
        Guess { known, dates }
    };
    day.iter().zip(asked).map(|(review, asked)| asked.then(|| guess(review))).collect()
}

impl Walk {
    /// Up to the day `end`.
    fn go_on(&mut self, reviews: &[Review], asked: &[bool], end: i32) {
        for day in reviews[self.guesses.len()..].chunk_by(|a, b| a.day == b.day) {
            if day[0].day >= end {
                break;
            }
            self.guesses.extend(guess(&self.replay, day, &asked[self.guesses.len()..]));
            for review in day {
                self.replay.learn(review);
            }
        }
    }

    // MARK: - Saving

    fn write(&self, reviews: &[Review]) -> Vec<u8> {
        let mut bytes = Vec::new();
        VERSION.put(&mut bytes);
        (self.guesses.len() as u32).put(&mut bytes);
        mark(self.replay.model(), &reviews[..self.guesses.len()]).put(&mut bytes);
        for guess in &self.guesses {
            guess.map_or([f64::NAN; 2], |guess| [guess.known, guess.dates]).put(&mut bytes);
        }
        self.replay.put(&mut bytes);
        checksum(&bytes).put(&mut bytes);
        bytes
    }

    fn read(saved: &[u8], reviews: &[Review], model: &Arc<Model>) -> Option<Self> {
        let (mut bytes, sum) = saved.split_last_chunk::<8>()?;
        if u32::take(&mut bytes)? != VERSION {
            return None;
        }
        let count = u32::take(&mut bytes)? as usize;
        let mark = u64::take(&mut bytes)?;
        if count > reviews.len() || mark != self::mark(model, &reviews[..count]) {
            return None;
        }
        (checksum(saved.get(..saved.len() - 8)?) == u64::from_le_bytes(*sum)).then_some(())?;
        let guesses = (0..count).map(|_| {
            let [known, dates] = Number::take(&mut bytes)?;
            Some((!f64::is_nan(known)).then_some(Guess { known, dates }))
        });
        let guesses = guesses.collect::<Option<_>>()?;
        Some(Self { replay: Replay::take(model.clone(), &mut bytes)?, guesses })
    }
}

/// Tells these answers, seen by this network, from any others.
fn mark(model: &Model, reviews: &[Review]) -> u64 {
    let mut hasher = DefaultHasher::new();
    model.mark.hash(&mut hasher);
    reviews.hash(&mut hasher);
    hasher.finish()
}

fn checksum(bytes: &[u8]) -> u64 {
    let mut hasher = DefaultHasher::new();
    hasher.write(bytes);
    hasher.finish()
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::rwkv::tests::model;

    /// Some cards on every day, each with a note, among three decks.
    fn history(days: i32) -> Vec<Review> {
        (0..days)
            .flat_map(|day| (0..24).filter(move |card| day % (1 + card % 5) == 0).map(move |card| (card, day)))
            .map(|(card, day)| Review {
                card: card as u32,
                note: card as u32 / 2,
                deck: card as u32 % 3,
                day,
                time: i64::from(day) * 86_400_000 + i64::from(card) * 9_000,
                taken: 4_000,
                rating: 1 + ((card * 3 + day) % 4) as u8,
            })
            .collect()
    }

    type Walked = (Vec<Option<Guess>>, Replay, Option<Vec<u8>>);

    fn walk(reviews: &[Review], today: i32, saved: Option<&[u8]>) -> Walked {
        super::walk(reviews, &vec![true; reviews.len()], model(), today, saved)
    }

    /// The same to the last bit, or a date would depend on when the app was opened.
    fn assert_same(a: &Walked, b: &Walked, next: &Review) {
        assert_eq!(a.0, b.0);
        assert_eq!(a.1.expected(next).to_bits(), b.1.expected(next).to_bits());
        assert_eq!(a.1.since(next.card), b.1.since(next.card));
        assert_eq!(a.1.answers(next.card), b.1.answers(next.card));
    }

    #[test]
    fn going_on_is_the_same_as_going_through_everything() {
        let reviews = history(40);
        let next = Review { day: 47, time: 47 * 86_400_000, ..reviews[5] };
        let until = |day: i32| &reviews[..reviews.partition_point(|review| review.day < day)];
        // The first time, three days are left out, and today is only guessed.
        let first = walk(until(21), 20, None);
        let saved = first.2.unwrap();
        for today in [20, 23, 39] {
            let (reviews, whole) = (until(today + 1), walk(until(today + 1), today, None));
            let went_on = walk(reviews, today, Some(&saved));
            assert_same(&whole, &went_on, &next);
            assert_eq!(went_on.2.is_some(), today > 20, "nothing new to save on the same day");
        }
    }

    #[test]
    fn answers_that_come_in_late_do_not_start_it_over() {
        let reviews = history(30);
        let saved = walk(&reviews, 30, None).2.unwrap();
        let saved_of = |reviews: &[Review]| Walk::read(&saved, reviews, &model()).map(|walk| walk.guesses.len());
        let count = reviews.iter().filter(|review| review.day < 27).count();
        assert_eq!(saved_of(&reviews), Some(count));
        let mut late = reviews.clone();
        late.insert(count + 4, Review { rating: 1, time: late[count + 4].time - 1, ..late[count + 4] });
        assert_eq!(saved_of(&late), Some(count));
        let next = Review { day: 31, time: 31 * 86_400_000, ..reviews[5] };
        assert_same(&walk(&late, 30, None), &walk(&late, 30, Some(&saved)), &next);
    }

    #[test]
    fn what_does_not_fit_is_not_used() {
        let reviews = history(30);
        let saved = walk(&reviews, 30, None).2.unwrap();
        let is_used = |saved: &[u8], reviews: &[Review]| Walk::read(saved, reviews, &model()).is_some();
        assert!(is_used(&saved, &reviews));
        // An older answer changed, is gone, or is new.
        let mut changed = reviews.clone();
        changed[3].rating = 5 - changed[3].rating;
        assert!(!is_used(&saved, &changed));
        assert!(!is_used(&saved, &reviews[1..]));
        assert!(!is_used(&saved, &[&reviews[..1], &reviews[..]].concat()));
        assert!(!is_used(&saved, &reviews[..9]));
        // Cut short, damaged, or of another version.
        assert!(!is_used(&[], &reviews) && !is_used(&saved[..saved.len() - 1], &reviews));
        for place in [0, saved.len() / 2, saved.len() - 1] {
            let mut broken = saved.clone();
            broken[place] ^= 1;
            assert!(!is_used(&broken, &reviews));
        }
        // Another network.
        let mut other = crate::rwkv::tests::weight_file();
        *other.last_mut().unwrap() ^= 1;
        assert!(Walk::read(&saved, &reviews, &Arc::new(Model::read(&other).unwrap())).is_none());
    }

    #[test]
    fn a_guess_that_is_missing_starts_it_over() {
        let reviews = history(30);
        let none = super::walk(&reviews, &vec![false; reviews.len()], model(), 30, None);
        assert!(none.0.iter().all(Option::is_none));
        let whole = walk(&reviews, 30, None);
        assert_same(&walk(&reviews, 30, none.2.as_deref()), &whole, &Review { day: 33, ..reviews[5] });
    }
}
