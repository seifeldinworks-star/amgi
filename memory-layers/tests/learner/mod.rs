//! An invented learner, who studies with plain FSRS but forgets some systems
//! and topics faster than others.

use fsrs::{MemoryState, FSRS};
use memory_layers::{Answer, Group};

pub struct Learner {
    pub systems: u32,
    pub topics_in_each: u32,
    pub cards_in_each: u32,
    pub days: i32,
    pub new_a_day: usize,
    /// How much systems, topics and cards truly differ, as the spread of the
    /// logarithm of how long their cards last.
    pub spread: (f32, f32, f32),
    /// How much of the strength reaches later growth. The layers assume 0.5.
    pub power: f32,
    pub parameters: Vec<f32>,
    pub seed: u64,
}

impl Learner {
    pub fn new(spread: (f32, f32, f32), seed: u64) -> Self {
        Self {
            systems: 10,
            topics_in_each: 12,
            cards_in_each: 20,
            days: 200,
            new_a_day: 30,
            spread,
            power: 0.5,
            parameters: fsrs::DEFAULT_PARAMETERS.to_vec(),
            seed,
        }
    }

    /// The answers, where the cards belong, and the true strength of each system.
    pub fn study(&self) -> (Vec<Answer>, Vec<Group>, Vec<f32>) {
        const REVIEWS_A_DAY: usize = 200;
        let mut random = Random(self.seed.wrapping_mul(0x9e37_79b9_7f4a_7c15) | 1);
        let fsrs = FSRS::new(&self.parameters).unwrap();
        let topics = self.systems * self.topics_in_each;
        let cards = (topics * self.cards_in_each) as usize;
        let groups: Vec<Group> = (0..topics * self.cards_in_each)
            .map(|card| card / self.cards_in_each)
            .map(|topic| Group { system: topic / self.topics_in_each, topic })
            .collect();

        let of_system: Vec<f32> = (0..self.systems).map(|_| random.normal() * self.spread.0).collect();
        let of_topic: Vec<f32> = (0..topics).map(|_| random.normal() * self.spread.1).collect();
        let strength: Vec<f32> = groups
            .iter()
            .map(|group| {
                of_system[group.system as usize]
                    + of_topic[group.topic as usize]
                    + random.normal() * self.spread.2
            })
            .collect();

        // Topics come in blocks, a little mixed.
        let place: Vec<f32> = (0..topics).map(|_| random.unit()).collect();
        let mut order: Vec<(f32, usize)> =
            (0..cards).map(|card| (place[groups[card].topic as usize] + random.unit() * 0.3, card)).collect();
        order.sort_by(|a, b| a.0.total_cmp(&b.0));
        let mut unseen = order.into_iter().map(|(_, card)| card);

        // What is true, and what FSRS believes.
        let mut truth: Vec<Option<MemoryState>> = vec![None; cards];
        let mut belief = truth.clone();
        let mut last = vec![0; cards];
        let mut due = vec![i32::MAX; cards];
        let mut answers = Vec::new();
        for day in 0..self.days {
            let mut today: Vec<usize> = (0..cards).filter(|card| due[*card] <= day).collect();
            today.sort_by_key(|card| due[*card]);
            today.truncate(REVIEWS_A_DAY);
            today.extend(unseen.by_ref().take(self.new_a_day));
            for card in today {
                let days = day - last[card];
                let rating = match truth[card] {
                    None => [1, 3, 3, 4][random.below(4)],
                    Some(state) => {
                        let recall = fsrs::current_retrievability(state, days as f32, self.parameters[20]);
                        if random.unit() < recall { [2, 3, 3, 3, 3, 3, 3, 3, 4, 4][random.below(10)] } else { 1 }
                    }
                };
                answers.push(Answer { card: card as u32, day, rating });
                let next = |state: Option<MemoryState>| {
                    let next = fsrs.next_states(state, 0.9, days as u32).unwrap();
                    [next.again, next.hard, next.good, next.easy][rating as usize - 1].clone()
                };
                let mut real = next(truth[card]).memory;
                real.stability = match truth[card] {
                    None => real.stability * strength[card].exp(),
                    Some(old) if rating > 1 => {
                        old.stability + (real.stability - old.stability) * (strength[card] * self.power).exp()
                    }
                    Some(old) => (real.stability * (strength[card] * self.power).exp()).min(old.stability),
                };
                truth[card] = Some(real);
                let believed = next(belief[card]);
                belief[card] = Some(believed.memory);
                last[card] = day;
                due[card] = day + (believed.interval.round() as i32).max(1);
            }
        }
        (answers, groups, of_system)
    }
}

struct Random(u64);

impl Random {
    fn next(&mut self) -> u64 {
        self.0 ^= self.0 << 13;
        self.0 ^= self.0 >> 7;
        self.0 ^= self.0 << 17;
        self.0.wrapping_mul(0x2545_f491_4f6c_dd1d)
    }

    fn unit(&mut self) -> f32 {
        (self.next() >> 40) as f32 / (1u64 << 24) as f32
    }

    fn below(&mut self, end: usize) -> usize {
        (self.next() >> 33) as usize % end
    }

    fn normal(&mut self) -> f32 {
        let radius = (-2.0 * self.unit().max(1e-7).ln()).sqrt();
        radius * (std::f32::consts::TAU * self.unit()).cos()
    }
}
