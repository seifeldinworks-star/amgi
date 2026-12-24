//! Runs the RWKV network and tests on past answers whether it predicts better
//! than FSRS.
//!
//! Depends on nothing but FSRS itself, and holds no code from Anki's engine or
//! from Amgi.

#![cfg_attr(test, allow(clippy::unwrap_used))]

pub mod duel;
mod memory;
pub mod rwkv;
pub mod trial;

/// One answer. Cards are numbered from 0. The first answer of a
/// card is the one it was learned with.
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub struct Answer {
    pub card: u32,
    /// Any count of days that goes up.
    pub day: i32,
    /// 1 is Again and 4 is Easy.
    pub rating: u8,
}
