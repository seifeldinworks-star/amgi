//! What the answers of all cards say about each system, topic and card.
//!
//! Every level is a normal distribution around the level above it, counted out
//! on a list of strengths. How wide each one is, so how much systems, topics
//! and cards really differ, is chosen by what explains the answers best. When
//! they do not differ, the layers fade out by themselves.

use crate::memory::{log_strength, Grid, N};
use crate::Group;

/// Thousands of answers place a system far more exactly than the few strengths
/// a card is followed at, so the layers count in finer steps.
const STEPS: usize = 4;
const FINE: usize = (N - 1) * STEPS + 1;
/// The logarithm of a chance for each fine step.
type Logs = [f64; FINE];
type Kernel = [Logs; FINE];

/// The widths to choose from. The first is next to nothing.
const CARD_WIDTHS: [f64; 3] = [0.1, 0.3, 0.6];
const GROUP_WIDTHS: [f64; 4] = [0.05, 0.2, 0.4, 0.7];

pub struct Layers {
    groups: Vec<Group>,
    systems: usize,
    /// The system of each topic.
    system_of: Vec<usize>,
    /// How to get from the few strengths to the fine steps.
    between: [[f64; N]; FINE],
    card_kernels: [Kernel; CARD_WIDTHS.len()],
    group_kernels: [Kernel; GROUP_WIDTHS.len()],
    /// The places of the chosen widths.
    card_width: usize,
    topic_width: usize,
    system_width: usize,

    /// What each card says about its topic.
    votes: Vec<Logs>,
    /// The sum of the votes of the cards of each topic.
    sums: Vec<Logs>,
    /// The cards with new evidence since the last vote.
    waiting: Vec<u32>,
    is_waiting: Vec<bool>,

    /// What is known of each topic, and the chances of each system.
    topics: Vec<Logs>,
    by_system: Vec<Logs>,
}

/// The logarithm of a strength and how far off it may well be.
#[derive(Clone, Copy, Debug, PartialEq)]
pub struct Estimate {
    pub mean: f64,
    pub spread: f64,
}

impl Layers {
    pub fn new(groups: Vec<Group>) -> Self {
        let topics = groups.iter().map(|group| group.topic as usize + 1).max().unwrap_or(0);
        let systems = groups.iter().map(|group| group.system as usize + 1).max().unwrap_or(0);
        let mut system_of = vec![0; topics];
        for group in &groups {
            system_of[group.topic as usize] = group.system as usize;
        }
        Self {
            systems,
            system_of,
            between: between(),
            card_kernels: CARD_WIDTHS.map(kernel),
            group_kernels: GROUP_WIDTHS.map(kernel),
            card_width: 0,
            topic_width: 0,
            system_width: 0,
            votes: Vec::new(),
            sums: Vec::new(),
            waiting: Vec::new(),
            is_waiting: vec![false; groups.len()],
            topics: Vec::new(),
            by_system: Vec::new(),
            groups,
        }
    }

    /// Without topics and systems, for comparison: every card in one group.
    pub fn of_cards_alone(cards: usize) -> Self {
        Self::new(vec![Group { system: 0, topic: 0 }; cards])
    }

    /// Chooses the widths by all the evidence there is, then lets everybody vote.
    pub fn settle(&mut self, evidence: &[Grid]) {
        let mut best = f64::NEG_INFINITY;
        let mut chosen = (0, 0, 0);
        let mut kept = (Vec::new(), Vec::new());
        for card in 0..CARD_WIDTHS.len() {
            self.votes = evidence.iter().map(|evidence| self.vote(evidence, card)).collect();
            self.sums = vec![[0.0; FINE]; self.system_of.len()];
            for (vote, group) in self.votes.iter().zip(&self.groups) {
                add(&mut self.sums[group.topic as usize], vote, 1.0);
            }
            for topic in 0..GROUP_WIDTHS.len() {
                let (_, by_system) = self.add_up(topic);
                for system in 0..GROUP_WIDTHS.len() {
                    let explained = log_sum(&self.overall(&by_system, system));
                    if explained > best {
                        best = explained;
                        chosen = (card, topic, system);
                    }
                }
            }
            if chosen.0 == card {
                kept = (std::mem::take(&mut self.votes), std::mem::take(&mut self.sums));
            }
        }
        (self.card_width, self.topic_width, self.system_width) = chosen;
        (self.votes, self.sums) = kept;
        self.waiting.clear();
        self.is_waiting.fill(false);
        self.share_back();
    }

    /// Notes that a card has new evidence.
    pub fn touch(&mut self, card: usize) {
        if !std::mem::replace(&mut self.is_waiting[card], true) {
            self.waiting.push(card as u32);
        }
    }

    /// Lets the cards with new evidence vote again.
    pub fn refresh(&mut self, evidence: &[Grid]) {
        for card in std::mem::take(&mut self.waiting) {
            let card = card as usize;
            self.is_waiting[card] = false;
            let vote = self.vote(&evidence[card], self.card_width);
            let sum = &mut self.sums[self.groups[card].topic as usize];
            add(sum, &self.votes[card], -1.0);
            add(sum, &vote, 1.0);
            self.votes[card] = vote;
        }
        self.share_back();
    }

    /// The chance of each strength of a card: what its topic shows without it,
    /// and all its own answers, also those since the last vote.
    pub fn card(&self, card: usize, evidence: &Grid) -> Grid {
        let mut others = self.topics[self.groups[card].topic as usize];
        add(&mut others, &self.votes[card], -1.0);
        let mut own = blur(&others, &self.card_kernels[self.card_width]);
        add(&mut own, &self.finer(evidence), 1.0);
        let mut coarse = [0.0; N];
        for (chance, row) in chances(&own).iter().zip(&self.between) {
            for (sum, weight) in coarse.iter_mut().zip(row) {
                *sum += (chance * weight) as f32;
            }
        }
        coarse
    }

    pub fn system(&self, system: usize) -> Estimate {
        Estimate::of(&self.by_system[system])
    }

    pub fn topic(&self, topic: usize) -> Estimate {
        Estimate::of(&chances(&self.topics[topic]))
    }

    // MARK: - From the cards up

    fn vote(&self, evidence: &Grid, width: usize) -> Logs {
        blur(&self.finer(evidence), &self.card_kernels[width])
    }

    fn finer(&self, evidence: &Grid) -> Logs {
        let mut out = [0.0; FINE];
        for (value, row) in out.iter_mut().zip(&self.between) {
            *value = row.iter().zip(evidence).map(|(weight, evidence)| weight * f64::from(*evidence)).sum();
        }
        out
    }

    /// What each topic says about its system, and the sum for each system.
    fn add_up(&self, topic_width: usize) -> (Vec<Logs>, Vec<Logs>) {
        let kernel = &self.group_kernels[topic_width];
        let votes: Vec<Logs> = self.sums.iter().map(|sum| blur(sum, kernel)).collect();
        let mut by_system = vec![[0.0; FINE]; self.systems];
        for (vote, &system) in votes.iter().zip(&self.system_of) {
            add(&mut by_system[system], vote, 1.0);
        }
        (votes, by_system)
    }

    /// All systems together, with a mild pull towards what FSRS expects.
    fn overall(&self, by_system: &[Logs], system_width: usize) -> Logs {
        let mut sum = [0.0; FINE];
        for (step, value) in sum.iter_mut().enumerate() {
            *value = -0.5 * strength(step).powi(2);
        }
        for system in by_system {
            add(&mut sum, &blur(system, &self.group_kernels[system_width]), 1.0);
        }
        sum
    }

    // MARK: - From the top down

    /// Each group borrows from the one above it what that one knows without
    /// this group's own vote, so nothing counts twice.
    fn share_back(&mut self) {
        let (votes, by_system) = self.add_up(self.topic_width);
        let all = self.overall(&by_system, self.system_width);
        let kernel = &self.group_kernels[self.system_width];
        let known: Vec<Logs> = by_system
            .iter()
            .map(|sum| {
                let mut others = all;
                add(&mut others, &blur(sum, kernel), -1.0);
                let mut own = blur(&others, kernel);
                add(&mut own, sum, 1.0);
                own
            })
            .collect();
        self.topics = (0..self.system_of.len())
            .map(|topic| {
                let mut others = known[self.system_of[topic]];
                add(&mut others, &votes[topic], -1.0);
                let mut own = blur(&others, &self.group_kernels[self.topic_width]);
                add(&mut own, &self.sums[topic], 1.0);
                own
            })
            .collect();
        self.by_system = known.iter().map(chances).collect();
    }
}

impl Estimate {
    fn of(chances: &Logs) -> Self {
        let mean: f64 = chances.iter().enumerate().map(|(step, chance)| chance * strength(step)).sum();
        let square = chances.iter().enumerate().map(|(step, chance)| chance * (strength(step) - mean).powi(2));
        Self { mean, spread: square.sum::<f64>().sqrt() }
    }
}

// MARK: - Counting on the fine steps

fn strength(step: usize) -> f64 {
    let first = f64::from(log_strength(0));
    first + step as f64 * (f64::from(log_strength(1)) - first) / STEPS as f64
}

/// The weights of a cubic curve through the four nearest strengths.
fn between() -> [[f64; N]; FINE] {
    let mut rows = [[0.0; N]; FINE];
    for (step, row) in rows.iter_mut().enumerate() {
        let at = step as f64 / STEPS as f64;
        let start = (step / STEPS).saturating_sub(1).min(N - 4);
        for (place, weight) in row.iter_mut().enumerate().skip(start).take(4) {
            *weight = (start..start + 4)
                .filter(|other| *other != place)
                .map(|other| (at - other as f64) / (place as f64 - other as f64))
                .product();
        }
    }
    rows
}

fn kernel(width: f64) -> Kernel {
    let mut rows = [[0.0; FINE]; FINE];
    for (center, row) in rows.iter_mut().enumerate() {
        for (step, value) in row.iter_mut().enumerate() {
            *value = (-0.5 * ((strength(step) - strength(center)) / width).powi(2)).exp();
        }
        let sum: f64 = row.iter().sum();
        row.iter_mut().for_each(|value| *value /= sum);
    }
    rows
}

/// What a level says about the one above it, or the other way round.
fn blur(logs: &Logs, kernel: &Kernel) -> Logs {
    let top = highest(logs);
    let shares = logs.map(|value| (value - top).exp());
    let mut out = [0.0; FINE];
    for (value, row) in out.iter_mut().zip(kernel) {
        let sum: f64 = row.iter().zip(&shares).map(|(weight, share)| weight * share).sum();
        *value = sum.max(1e-300).ln() + top;
    }
    out
}

fn add(to: &mut Logs, other: &Logs, sign: f64) {
    for (value, other) in to.iter_mut().zip(other) {
        *value += sign * other;
    }
}

fn highest(logs: &Logs) -> f64 {
    logs.iter().copied().fold(f64::NEG_INFINITY, f64::max)
}

fn log_sum(logs: &Logs) -> f64 {
    let top = highest(logs);
    logs.iter().map(|value| (value - top).exp()).sum::<f64>().ln() + top
}

fn chances(logs: &Logs) -> Logs {
    let top = highest(logs);
    let shares = logs.map(|value| (value - top).exp());
    let sum: f64 = shares.iter().sum();
    shares.map(|share| share / sum)
}

#[cfg(test)]
mod tests {
    use super::*;

    /// How likely a card's answers are at each strength, best at `strength`.
    fn evidence(strength: f32, sharpness: f32) -> Grid {
        let mut out = [0.0; N];
        for (place, value) in out.iter_mut().enumerate() {
            *value = -sharpness * (log_strength(place) - strength).powi(2);
        }
        out
    }

    /// Four systems of three topics with 30 cards each. The second system is
    /// weak, and so is the topic with the number 7.
    fn settled() -> Layers {
        let groups: Vec<Group> = (0..360).map(|card| Group { system: card / 90, topic: card / 30 }).collect();
        let evidence: Vec<Grid> = groups
            .iter()
            .enumerate()
            .map(|(card, group)| {
                let is_weak = group.system == 1 || group.topic == 7;
                evidence(if is_weak { -0.75 } else { 0.25 } + (card % 5) as f32 * 0.2 - 0.4, 8.0)
            })
            .collect();
        let mut layers = Layers::new(groups);
        layers.settle(&evidence);
        layers
    }

    #[test]
    fn systems_and_topics_are_placed_between_the_strengths() {
        let layers = settled();
        for topic in 0..12 {
            let expected = if [3, 4, 5, 7].contains(&topic) { -0.75 } else { 0.25 };
            let estimate = layers.topic(topic);
            assert!((estimate.mean - expected).abs() < 0.15, "{topic}: {estimate:?}");
            assert!(estimate.spread < 0.2);
        }
        let mean = |system| layers.system(system).mean;
        assert!(mean(1) < mean(2) && mean(2) < mean(0), "{} {} {}", mean(1), mean(2), mean(0));
    }

    #[test]
    fn a_new_card_starts_from_its_topic() {
        let layers = settled();
        let mean = |card: usize, evidence: &Grid| -> f32 {
            layers.card(card, evidence).iter().enumerate().map(|(place, chance)| chance * log_strength(place)).sum()
        };
        let nothing = [0.0; N];
        assert!(mean(100, &nothing) < -0.5, "{}", mean(100, &nothing));
        assert!(mean(5, &nothing) > 0.0);
        // Its own answers outweigh the topic once there are enough.
        assert!(mean(100, &evidence(1.0, 200.0)) > 0.4);
        assert!((layers.card(100, &nothing).iter().sum::<f32>() - 1.0).abs() < 1e-4);
    }

    #[test]
    fn a_vote_counts_once() {
        let groups: Vec<Group> = (0..30).map(|card| Group { system: 0, topic: card / 10 }).collect();
        let mut all: Vec<Grid> = (0..30).map(|card| evidence(card as f32 / 30.0 - 0.5, 1.0)).collect();
        let mut layers = Layers::new(groups.clone());
        layers.settle(&all);
        for card in [3, 12, 3] {
            all[card] = evidence(-1.0, 3.0);
            layers.touch(card);
            layers.refresh(&all);
        }
        let mut fresh = Layers::new(groups);
        (fresh.card_width, fresh.topic_width, fresh.system_width) =
            (layers.card_width, layers.topic_width, layers.system_width);
        fresh.votes = all.iter().map(|evidence| fresh.vote(evidence, fresh.card_width)).collect();
        fresh.sums = vec![[0.0; FINE]; 3];
        for (card, vote) in fresh.votes.iter().enumerate() {
            add(&mut fresh.sums[card / 10], vote, 1.0);
        }
        fresh.share_back();
        for topic in 0..3 {
            assert!((layers.topic(topic).mean - fresh.topic(topic).mean).abs() < 1e-9);
        }
    }
}
