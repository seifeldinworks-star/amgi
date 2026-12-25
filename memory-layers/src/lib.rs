//! Memory in three layers on top of FSRS: the card, its topic, its system.
//!
//! FSRS judges every card alone. Here each card also has a hidden *strength*,
//! how much longer it lasts than FSRS expects. Cards tell what they know to
//! their topic, topics to their system, and each card borrows back from both,
//! so a card with few answers starts from what its neighbours show.
//!
//! [`trial::run`] tests on past answers whether that predicts better than FSRS
//! does. Nothing here changes a schedule.
//!
//! Depends on nothing but FSRS itself, and holds no code from Anki's engine or
//! from Amgi.

#![cfg_attr(test, allow(clippy::unwrap_used))]

pub mod duel;
mod layers;
mod memory;
pub mod rwkv;
pub mod trial;
mod walk;

/// Where a card belongs. Topics are numbered across all systems, and each is
/// in one system.
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub struct Group {
    pub system: u32,
    pub topic: u32,
}

/// One answer. `card` is a place in the list of groups. The first answer of a
/// card is the one it was learned with.
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub struct Answer {
    pub card: u32,
    /// Any count of days that goes up.
    pub day: i32,
    /// 1 is Again and 4 is Easy.
    pub rating: u8,
}
