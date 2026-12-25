//! The memory of the network as bytes, so that it can go on later without going
//! through all answers again. The numbers come back exactly as they were.

use super::{Count, Curve, Kept, Matrix, Model, Past, Replay, CURVE_PARTS, HEAD, MIXING, ROUNDED, STEPS, WIDTH};
use std::collections::HashMap;
use std::sync::Arc;

/// A number with a fixed size in bytes.
pub(crate) trait Number: Sized {
    fn put(self, bytes: &mut Vec<u8>);
    fn take(bytes: &mut &[u8]) -> Option<Self>;
}

macro_rules! number {
    ($($kind:ty)*) => { $(
        impl Number for $kind {
            fn put(self, bytes: &mut Vec<u8>) {
                bytes.extend_from_slice(&self.to_le_bytes());
            }

            fn take(bytes: &mut &[u8]) -> Option<Self> {
                let (taken, rest) = bytes.split_first_chunk()?;
                *bytes = rest;
                Some(Self::from_le_bytes(*taken))
            }
        }
    )* };
}
number!(i8 u32 i32 u64 i64 f32 f64);

impl<T: Number + Copy + Default, const N: usize> Number for [T; N] {
    fn put(self, bytes: &mut Vec<u8>) {
        self.into_iter().for_each(|value| value.put(bytes));
    }

    fn take(bytes: &mut &[u8]) -> Option<Self> {
        let mut values = [T::default(); N];
        for value in &mut values {
            *value = T::take(bytes)?;
        }
        Some(values)
    }
}

impl Kept {
    fn put(&self, bytes: &mut Vec<u8>, mixes: bool) {
        self.shift.put(bytes);
        match &self.matrix {
            Matrix::Exact(rows) => rows.put(bytes),
            Matrix::Rounded(rows) => rows.iter().for_each(|(scale, row)| {
                scale.put(bytes);
                row.put(bytes);
            }),
        }
        if mixes {
            self.mixer_shift.put(bytes);
        }
    }

    fn take(bytes: &mut &[u8], is_rounded: bool, mixes: bool) -> Option<Self> {
        let shift = Number::take(bytes)?;
        let matrix = if is_rounded {
            let mut rows = Box::new([(0.0, [0; HEAD]); WIDTH]);
            for row in rows.iter_mut() {
                *row = (Number::take(bytes)?, Number::take(bytes)?);
            }
            Matrix::Rounded(rows)
        } else {
            Matrix::Exact(Box::new(Number::take(bytes)?))
        };
        let mixer_shift = if mixes { Number::take(bytes)? } else { [0.0; WIDTH] };
        Some(Self { shift, matrix, mixer_shift })
    }
}

impl Past {
    fn put(&self, bytes: &mut Vec<u8>) {
        [self.first_day, self.day].put(bytes);
        [self.time, self.days, self.seconds, self.answers, self.cards, self.own as i64].put(bytes);
        self.curve.0.iter().for_each(|(share, time, speed)| [*share, *time, *speed].put(bytes));
    }

    fn take(bytes: &mut &[u8]) -> Option<Self> {
        let [first_day, day] = Number::take(bytes)?;
        let [time, days, seconds, answers, cards, own]: [i64; 6] = Number::take(bytes)?;
        let parts: [[f64; 3]; CURVE_PARTS] = Number::take(bytes)?;
        let curve = Curve(parts.map(|[share, time, speed]| (share, time, speed)));
        Some(Self { first_day, day, time, days, seconds, answers, cards, own: own as usize, curve })
    }
}

impl Replay {
    pub(crate) fn put(&self, bytes: &mut Vec<u8>) {
        let Count { answers, first_day, today, answers_today, cards_today } = self.count;
        [answers, answers_today, cards_today].put(bytes);
        // Without a first day there are no answers, and then nothing is saved.
        [first_day.unwrap_or(today), today].put(bytes);
        (self.cards.len() as u32).put(bytes);
        for (card, past) in &self.cards {
            card.put(bytes);
            past.put(bytes);
        }
        for (step, places) in STEPS.iter().zip(&self.kept) {
            (places.len() as u32).put(bytes);
            for (place, kept) in places {
                place.put(bytes);
                kept.put(bytes, MIXING.contains(step));
            }
        }
    }

    /// None if `bytes` end too early.
    pub(crate) fn take(model: Arc<Model>, bytes: &mut &[u8]) -> Option<Self> {
        let [answers, answers_today, cards_today] = Number::take(bytes)?;
        let [first_day, today] = Number::take(bytes)?;
        let count = Count { answers, first_day: Some(first_day), today, answers_today, cards_today };
        let cards = (0..u32::take(bytes)?).map(|_| Some((u32::take(bytes)?, Past::take(bytes)?)));
        let cards = cards.collect::<Option<_>>()?;
        let kept = STEPS.iter().map(|step| {
            let (is_rounded, mixes) = (ROUNDED.contains(&step.0), MIXING.contains(step));
            let places = (0..u32::take(bytes)?).map(|_| Some((u32::take(bytes)?, Kept::take(bytes, is_rounded, mixes)?)));
            places.collect::<Option<HashMap<_, _>>>()
        });
        let kept = kept.collect::<Option<_>>()?;
        Some(Self { model, kept, cards, count })
    }
}
