//! The memory of every card, followed at several strengths at once.

/// How many strengths each card is followed at.
pub const N: usize = 9;
/// The one in the middle is plain FSRS.
pub const PLAIN: usize = N / 2;
const STEP: f32 = 0.6;
/// One value for each strength.
pub type Grid = [f32; N];

/// The logarithm of each strength: 0 is what FSRS expects, -0.6 lasts about
/// half as long.
pub fn log_strength(place: usize) -> f32 {
    (place as f32 - PLAIN as f32) * STEP
}

const S_MIN: f32 = 0.001;
const S_MAX: f32 = 36500.0;
const D_MIN: f32 = 1.0;
const D_MAX: f32 = 10.0;

#[derive(Clone, Copy)]
struct Card {
    /// The day of the last answer, None before the first.
    last: Option<i32>,
    difficulty: f32,
    stability: Grid,
}

/// All cards under one set of FSRS-6 parameters.
pub struct Memory {
    w: [f32; 21],
    decay: f32,
    factor: f32,
    /// The strength for the first interval, and its root for later growth.
    first: Grid,
    later: Grid,
    cards: Vec<Card>,
    /// For each card, how well each strength explains its answers.
    pub evidence: Vec<Grid>,
}

/// An answer that tested the memory: at least a day after the one before.
pub struct Test {
    pub recall: Grid,
    pub passed: bool,
}

impl Memory {
    pub fn new(w: [f32; 21], cards: usize) -> Self {
        let decay = -w[20];
        let mut first = [0.0; N];
        let mut later = [0.0; N];
        for place in 0..N {
            first[place] = log_strength(place).exp();
            later[place] = (log_strength(place) / 2.0).exp();
        }
        let card = Card { last: None, difficulty: 0.0, stability: [0.0; N] };
        Self {
            w,
            decay,
            factor: 0.9f32.powf(1.0 / decay) - 1.0,
            first,
            later,
            cards: vec![card; cards],
            evidence: vec![[0.0; N]; cards],
        }
    }

    /// Takes an answer in. Returns what each strength expected of it when it
    /// tested the memory. The answer is in `evidence` from then on.
    pub fn answer(&mut self, card: usize, day: i32, rating: u8) -> Option<Test> {
        let rating = rating.clamp(1, 4);
        let state = self.cards[card];
        let Some(last) = state.last else {
            let mut stability = [0.0; N];
            for (s, strength) in stability.iter_mut().zip(self.first) {
                *s = (self.w[rating as usize - 1] * strength).clamp(S_MIN, S_MAX);
            }
            let difficulty = self.first_difficulty(rating).clamp(D_MIN, D_MAX);
            self.cards[card] = Card { last: Some(day), difficulty, stability };
            return None;
        };

        let days = (day - last).max(0);
        let mut next = state;
        next.last = Some(day);
        next.difficulty = self.next_difficulty(state.difficulty, rating);
        if days == 0 {
            for s in &mut next.stability {
                *s = self.after_same_day(*s, rating).clamp(S_MIN, S_MAX);
            }
            self.cards[card] = next;
            return None;
        }

        let passed = rating > 1;
        let mut recall = [0.0; N];
        for (place, recall) in recall.iter_mut().enumerate() {
            let s = state.stability[place];
            let r = (1.0 + self.factor * days as f32 / s).powf(self.decay);
            next.stability[place] = if passed {
                s * (1.0 + self.growth(s, state.difficulty, r, rating) * self.later[place])
            } else {
                self.after_failure(s, state.difficulty, r, self.later[place])
            }
            .clamp(S_MIN, S_MAX);
            *recall = r.clamp(0.001, 0.999);
            self.evidence[card][place] += if passed { *recall } else { 1.0 - *recall }.ln();
        }
        self.cards[card] = next;
        Some(Test { recall, passed })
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

    fn after_failure(&self, s: f32, difficulty: f32, recall: f32, strength: f32) -> f32 {
        let relearned = self.w[11]
            * difficulty.powf(-self.w[12])
            * ((s + 1.0).powf(self.w[13]) - 1.0)
            * ((1.0 - recall) * self.w[14]).exp();
        (relearned * strength).min(s / (self.w[17] * self.w[18]).exp())
    }

    fn after_same_day(&self, s: f32, rating: u8) -> f32 {
        let change = (self.w[17] * (rating as f32 - 3.0 + self.w[18])).exp() * s.powf(-self.w[19]);
        s * if rating > 1 { change.max(1.0) } else { change }
    }

    #[cfg(test)]
    pub fn plain(&self, card: usize) -> (f32, f32) {
        (self.cards[card].stability[PLAIN], self.cards[card].difficulty)
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    use fsrs::{FSRSItem, FSRSReview, DEFAULT_PARAMETERS, FSRS};

    /// The middle strength has to be FSRS itself, or the trial compares the
    /// layers with something nobody uses.
    #[test]
    fn the_middle_strength_is_fsrs() {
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
            let (stability, difficulty) = memory.plain(0);
            assert!((stability / expected.stability - 1.0).abs() < 1e-3, "{stability} {expected:?}");
            assert!((difficulty - expected.difficulty).abs() < 1e-3, "{difficulty} {expected:?}");
        }
    }

    #[test]
    fn only_answers_after_a_day_test_the_memory() {
        let mut memory = Memory::new(DEFAULT_PARAMETERS, 2);
        assert!(memory.answer(0, 1, 3).is_none());
        assert!(memory.answer(0, 1, 3).is_none());
        assert_eq!(memory.evidence[0], [0.0; N]);
        let test = memory.answer(0, 4, 1).unwrap();
        assert!(!test.passed);
        assert!(test.recall.windows(2).all(|pair| pair[0] < pair[1]), "a stronger card is recalled more");
        assert!(memory.evidence[0][0] > memory.evidence[0][N - 1], "forgetting speaks for a weak card");
        assert_eq!(memory.evidence[1], [0.0; N]);
    }
}
