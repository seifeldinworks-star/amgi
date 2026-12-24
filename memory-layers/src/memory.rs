//! The memory of every card by FSRS-6, quick enough to walk through all answers.

const S_MIN: f32 = 0.001;
const S_MAX: f32 = 36500.0;
const D_MIN: f32 = 1.0;
const D_MAX: f32 = 10.0;

#[derive(Clone, Copy)]
struct Card {
    /// The day of the last answer, None before the first.
    last: Option<i32>,
    difficulty: f32,
    stability: f32,
}

/// All cards under one set of FSRS-6 parameters.
pub struct Memory {
    w: [f32; 21],
    decay: f32,
    factor: f32,
    cards: Vec<Card>,
}

impl Memory {
    pub fn new(w: [f32; 21], cards: usize) -> Self {
        let decay = -w[20];
        let card = Card { last: None, difficulty: 0.0, stability: 0.0 };
        Self {
            w,
            decay,
            factor: 0.9f32.powf(1.0 / decay) - 1.0,
            cards: vec![card; cards],
        }
    }

    /// Takes an answer in. Returns how likely it was to be right when it tested
    /// the memory, so at least a day after the one before.
    pub fn answer(&mut self, card: usize, day: i32, rating: u8) -> Option<f32> {
        let rating = rating.clamp(1, 4);
        let state = self.cards[card];
        let Some(last) = state.last else {
            let stability = self.w[rating as usize - 1].clamp(S_MIN, S_MAX);
            let difficulty = self.first_difficulty(rating).clamp(D_MIN, D_MAX);
            self.cards[card] = Card { last: Some(day), difficulty, stability };
            return None;
        };

        let days = (day - last).max(0);
        let mut next = state;
        next.last = Some(day);
        next.difficulty = self.next_difficulty(state.difficulty, rating);
        if days == 0 {
            next.stability = self.after_same_day(state.stability, rating).clamp(S_MIN, S_MAX);
            self.cards[card] = next;
            return None;
        }

        let s = state.stability;
        let recall = (1.0 + self.factor * days as f32 / s).powf(self.decay);
        next.stability = if rating > 1 {
            s * (1.0 + self.growth(s, state.difficulty, recall, rating))
        } else {
            self.after_failure(s, state.difficulty, recall)
        }
        .clamp(S_MIN, S_MAX);
        self.cards[card] = next;
        Some(recall)
    }

    // MARK: - FSRS-6, by its published formulas

    fn first_difficulty(&self, rating: u8) -> f32 {
        self.w[4] - (self.w[5] * (rating as f32 - 1.0)).exp() + 1.0
    }

    fn next_difficulty(&self, difficulty: f32, rating: u8) -> f32 {
        let change = -self.w[6] * (rating as f32 - 3.0);
        let moved = difficulty + (10.0 - difficulty) * change / 9.0;
        (self.w[7] * (self.first_difficulty(4) - moved) + moved).clamp(D_MIN, D_MAX)
    }

    fn growth(&self, s: f32, difficulty: f32, recall: f32, rating: u8) -> f32 {
        let button = match rating {
            2 => self.w[15],
            4 => self.w[16],
            _ => 1.0,
        };
        self.w[8].exp()
            * (11.0 - difficulty)
            * s.powf(-self.w[9])
            * (((1.0 - recall) * self.w[10]).exp() - 1.0)
            * button
    }

    fn after_failure(&self, s: f32, difficulty: f32, recall: f32) -> f32 {
        let relearned = self.w[11]
            * difficulty.powf(-self.w[12])
            * ((s + 1.0).powf(self.w[13]) - 1.0)
            * ((1.0 - recall) * self.w[14]).exp();
        relearned.min(s / (self.w[17] * self.w[18]).exp())
    }

    fn after_same_day(&self, s: f32, rating: u8) -> f32 {
        let change = (self.w[17] * (rating as f32 - 3.0 + self.w[18])).exp() * s.powf(-self.w[19]);
        s * if rating > 1 { change.max(1.0) } else { change }
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    use fsrs::{FSRSItem, FSRSReview, DEFAULT_PARAMETERS, FSRS};

    /// Or RWKV is compared with something nobody uses.
    #[test]
    fn it_is_the_same_as_fsrs() {
        let fsrs = FSRS::new(&DEFAULT_PARAMETERS).unwrap();
        let histories: [&[(u8, u32)]; 5] = [
            &[(3, 0), (3, 3), (3, 10), (3, 40), (4, 120)],
            &[(1, 0), (3, 0), (3, 1), (1, 6), (3, 0), (2, 2), (3, 9)],
            &[(4, 0), (1, 30), (1, 0), (2, 0), (3, 1), (4, 0), (3, 5)],
            &[(2, 0), (2, 1), (2, 2), (2, 3), (1, 4), (1, 1), (1, 1)],
            &[(3, 0), (3, 400), (1, 900), (3, 1), (3, 2000)],
        ];
        for history in histories {
            let reviews = history.iter().map(|&(rating, days)| FSRSReview { rating: rating.into(), delta_t: days });
            let expected = fsrs.memory_state(FSRSItem { reviews: reviews.collect() }, None).unwrap();
            let mut memory = Memory::new(DEFAULT_PARAMETERS, 1);
            let mut day = 5;
            for &(rating, days) in history {
                day += days as i32;
                memory.answer(0, day, rating);
            }
            let Card { stability, difficulty, .. } = memory.cards[0];
            assert!((stability / expected.stability - 1.0).abs() < 1e-3, "{stability} {expected:?}");
            assert!((difficulty - expected.difficulty).abs() < 1e-3, "{difficulty} {expected:?}");
        }
    }

    #[test]
    fn only_answers_after_a_day_test_the_memory() {
        let mut memory = Memory::new(DEFAULT_PARAMETERS, 2);
        assert!(memory.answer(0, 1, 3).is_none());
        assert!(memory.answer(0, 1, 3).is_none());
        assert!(memory.answer(0, 4, 1).is_some_and(|recall| recall > 0.0 && recall < 1.0));
        assert!(memory.answer(1, 4, 3).is_none());
    }
}
