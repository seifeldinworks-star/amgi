//! Runs a small RWKV network that guesses how likely a card is to be recalled.
//!
//! The network was trained on the review logs of many people. For every card,
//! note, deck and preset, and for the user, it carries a memory along, and each
//! answer changes the five memories it belongs to. Written from the
//! integration manual of `JSchoreels/anki-rwkv` (MIT), model family "w64".
//! The weights come in a file of their own and are not part of this code.

pub(crate) mod saved;

use std::collections::HashMap;
use std::f32::consts::{E, PI};
use std::hash::{DefaultHasher, Hasher};
use std::sync::Arc;

const FEATURES: usize = 92;
const WIDTH: usize = 64;
const HIDDEN: usize = 128;
const HEADS: usize = 4;
const HEAD: usize = 16;
const CURVE_PARTS: usize = 3;
const LAYER_EPSILON: f32 = 1e-5;
const GROUP_EPSILON: f32 = 6.4e-4;

/// The streams an answer belongs to: card, deck, note, preset, user.
const STREAMS: usize = 5;
/// Stream and layer of each step, in the order they run.
const STEPS: [(usize, usize); 13] = [
    (0, 0), (1, 0), (2, 0), (3, 0), (4, 0), (0, 1), (1, 1), (3, 1), (4, 1), (1, 2), (3, 2), (4, 2), (1, 3),
];
/// The steps that also mix channels.
const MIXING: [(usize, usize); 4] = [(0, 0), (1, 0), (1, 3), (2, 0)];
/// There are many cards and notes, so what is kept of them is rounded.
const ROUNDED: [usize; 2] = [0, 2];

type Vector = [f32; WIDTH];

// MARK: - Weights

/// Stored by input, so that a product runs over whole columns.
struct Linear<const I: usize, const O: usize> {
    columns: Vec<[f32; O]>,
    bias: [f32; O],
}

impl<const I: usize, const O: usize> Linear<I, O> {
    fn of(&self, input: &[f32; I]) -> [f32; O] {
        let mut sum = self.bias;
        for (column, input) in self.columns.iter().zip(input) {
            for (sum, weight) in sum.iter_mut().zip(column) {
                *sum += weight * input;
            }
        }
        sum
    }
}

struct Norm<const N: usize> {
    scale: [f32; N],
    bias: [f32; N],
}

impl<const N: usize> Norm<N> {
    /// Evens out each stretch of `size` numbers.
    fn of(&self, input: &[f32; N], size: usize, epsilon: f32) -> [f32; N] {
        let mut result = *input;
        for (group, values) in result.chunks_exact_mut(size).enumerate() {
            let mean = values.iter().sum::<f32>() / size as f32;
            let spread = values.iter().map(|value| (value - mean) * (value - mean)).sum::<f32>() / size as f32;
            let scale = 1.0 / (spread + epsilon).sqrt();
            for (place, value) in values.iter_mut().enumerate() {
                let place = group * size + place;
                *value = (*value - mean) * scale * self.scale[place] + self.bias[place];
            }
        }
        result
    }
}

struct Step {
    stream: usize,
    norm: Norm<WIDTH>,
    /// How much of the answer before goes into r, k, v, d, a, g and the scales of k and v.
    blend: [Vector; 8],
    bonus: Vector,
    r: Linear<WIDTH, WIDTH>,
    k: Linear<WIDTH, WIDTH>,
    v: Linear<WIDTH, WIDTH>,
    out: Linear<WIDTH, WIDTH>,
    k_scale: Linear<WIDTH, HEADS>,
    v_scale: Linear<WIDTH, HEADS>,
    /// None in the first layer of a stream.
    first_value: Option<(Linear<WIDTH, 2>, Linear<2, WIDTH>)>,
    write: (Linear<WIDTH, 4>, Linear<4, WIDTH>),
    decay: (Linear<WIDTH, 4>, Linear<4, WIDTH>),
    gate: (Linear<WIDTH, 4>, Linear<4, WIDTH>),
    out_norm: Norm<WIDTH>,
    mixer: Option<Mixer>,
}

struct Mixer {
    norm: Norm<WIDTH>,
    blend: Vector,
    k: Linear<WIDTH, WIDTH>,
    v: Linear<WIDTH, WIDTH>,
}

pub struct Model {
    /// Tells one weight file from another.
    pub(crate) mark: u64,
    enter: Linear<FEATURES, HIDDEN>,
    enter_norm: Norm<HIDDEN>,
    narrow: Linear<HIDDEN, WIDTH>,
    steps: Vec<Step>,
    leave_norm: Norm<WIDTH>,
    head: Linear<WIDTH, HIDDEN>,
    ratings: Linear<HIDDEN, 4>,
    curve: (Linear<WIDTH, WIDTH>, Norm<WIDTH>, Linear<WIDTH, HIDDEN>),
    /// The shares, times and falls of the parts of a curve.
    curve_parts: [Linear<HIDDEN, CURVE_PARTS>; 3],
}

/// The tensors of a weight file by name.
struct Tensors(HashMap<String, Vec<f32>>);

impl Tensors {
    const MAGIC: &'static [u8] = b"ARWKVWEIGHTS1";

    fn read(file: &[u8]) -> Option<Self> {
        let mut rest = file.strip_prefix(Self::MAGIC)?;
        let mut take = |count: usize| -> Option<&[u8]> {
            let (taken, left) = rest.split_at_checked(count)?;
            rest = left;
            Some(taken)
        };
        let number = |bytes: &[u8]| bytes.iter().rev().fold(0, |sum, byte| sum << 8 | usize::from(*byte));
        let count = number(take(4)?);
        let mut tensors = HashMap::new();
        for _ in 0..count {
            let length = number(take(2)?);
            let name = String::from_utf8(take(length)?.to_vec()).ok()?;
            let rank = number(take(1)?);
            let mut size = 1_usize;
            for _ in 0..rank {
                size = size.checked_mul(number(take(4)?))?;
            }
            let values = take(size.checked_mul(4)?)?;
            let values = values.chunks_exact(4).map(|v| f32::from_le_bytes([v[0], v[1], v[2], v[3]])).collect();
            tensors.insert(name, values);
        }
        Some(Self(tensors))
    }

    fn row<const N: usize>(&self, name: &str) -> Option<[f32; N]> {
        self.0.get(name)?.as_slice().try_into().ok()
    }

    fn linear<const I: usize, const O: usize>(&self, name: &str) -> Option<Linear<I, O>> {
        // Some have no bias.
        let bias = format!("{name}.bias");
        let bias = if self.0.contains_key(&bias) { self.row(&bias)? } else { [0.0; O] };
        self.columns(&format!("{name}.weight"), bias)
    }

    /// The same for the few that are named another way.
    fn pair<const I: usize, const O: usize>(&self, name: &str) -> Option<Linear<I, O>> {
        self.columns(&format!("{name}_weight"), self.row(&format!("{name}_bias"))?)
    }

    fn columns<const I: usize, const O: usize>(&self, name: &str, bias: [f32; O]) -> Option<Linear<I, O>> {
        let weights = self.0.get(name).filter(|weights| weights.len() == I * O)?;
        let columns = (0..I).map(|i| std::array::from_fn(|o| weights[o * I + i])).collect();
        Some(Linear { columns, bias })
    }

    fn norm<const N: usize>(&self, name: &str) -> Option<Norm<N>> {
        Some(Norm { scale: self.row(&format!("{name}.weight"))?, bias: self.row(&format!("{name}.bias"))? })
    }

    fn step(&self, (stream, layer): (usize, usize)) -> Option<Step> {
        let block = format!("rwkv_modules.{stream}.blocks.{layer}");
        let time = |name: &str| format!("{block}.time_mixer.{name}");
        let channel = |name: &str| format!("{block}.channel_mixer.{name}");
        let blend: [f32; 8 * WIDTH] = self.row(&time("rkvdag_lerp"))?;
        let first_value = match layer {
            0 => None,
            _ => Some((self.linear(&time("v_lora_simple.A"))?, self.linear(&time("v_lora_simple.B_and_lamb"))?)),
        };
        let mixer = match MIXING.contains(&(stream, layer)) {
            false => None,
            true => Some(Mixer {
                norm: self.norm(&channel("layer_norm"))?,
                blend: self.row(&channel("lerp_k"))?,
                k: self.linear(&channel("W_k"))?,
                v: self.linear(&channel("W_v"))?,
            }),
        };
        Some(Step {
            stream,
            norm: self.norm(&time("layer_norm"))?,
            blend: std::array::from_fn(|part| std::array::from_fn(|place| blend[part * WIDTH + place])),
            bonus: self.row(&time("bonus"))?,
            r: self.linear(&time("W_r"))?,
            k: self.linear(&time("W_k"))?,
            v: self.linear(&time("W_v"))?,
            out: self.linear(&time("W_o"))?,
            k_scale: self.linear(&time("k_scale_linear"))?,
            v_scale: self.linear(&time("v_scale_linear"))?,
            first_value,
            write: (self.linear(&time("a_lora_simple.A"))?, self.linear(&time("a_lora_simple.B_and_lamb"))?),
            decay: (self.linear(&time("d_lora_mlp.A"))?, self.linear(&time("d_lora_mlp.B_and_lamb"))?),
            gate: (self.linear(&time("lora_A_g"))?, self.linear(&time("lora_B_g"))?),
            out_norm: self.norm(&time("out_group_norm"))?,
            mixer,
        })
    }
}

impl Model {
    /// None if `file` is no weight file of this family.
    pub fn read(file: &[u8]) -> Option<Self> {
        let tensors = Tensors::read(file)?;
        let mut mark = DefaultHasher::new();
        mark.write(file);
        Some(Self {
            mark: mark.finish(),
            enter: tensors.linear("features2card.0")?,
            enter_norm: tensors.norm("features2card.2")?,
            narrow: tensors.linear("features2card.3")?,
            steps: STEPS.iter().map(|step| tensors.step(*step)).collect::<Option<_>>()?,
            leave_norm: tensors.norm("prehead_norm")?,
            head: tensors.linear("head_p.0")?,
            ratings: tensors.linear("p_linear")?,
            curve: (tensors.linear("head_w.0")?, tensors.norm("head_w.2")?, tensors.linear("head_w.4")?),
            curve_parts: [tensors.pair("gru_w")?, tensors.pair("gru_s")?, tensors.pair("gru_d")?],
        })
    }
}

// MARK: - What is remembered

/// What one step keeps of one card, deck, note or preset, or of the user.
struct Kept {
    shift: Vector,
    matrix: Matrix,
    mixer_shift: Vector,
}

type Exact = [[f32; HEAD]; WIDTH];

enum Matrix {
    Exact(Box<Exact>),
    /// Each row as whole numbers up to 127 and what to multiply them with.
    Rounded(Box<[(f32, [i8; HEAD]); WIDTH]>),
}

impl Matrix {
    fn rounded(exact: &Exact) -> Self {
        Self::Rounded(Box::new(exact.map(|row| {
            let scale = row.iter().fold(0.0_f32, |most, value| most.max(value.abs())) / 127.0;
            let scale = if scale > 0.0 { scale } else { 1.0 };
            (scale, row.map(|value| (value / scale).round_ties_even() as i8))
        })))
    }

    fn exact(&self) -> Exact {
        match self {
            Self::Exact(rows) => **rows,
            Self::Rounded(rows) => rows.map(|(scale, row)| row.map(|value| f32::from(value) * scale)),
        }
    }
}

// MARK: - One pass

fn sigmoid(x: f32) -> f32 {
    1.0 / (1.0 + (-x).exp())
}

fn softplus(x: f32) -> f32 {
    if x > 20.0 { x } else { x.exp().ln_1p() }
}

fn swish(x: f32) -> f32 {
    x * sigmoid(x)
}

fn blend(from: &Vector, to: &Vector, share: &Vector) -> Vector {
    std::array::from_fn(|i| from[i] + share[i] * (to[i] - from[i]))
}

fn dot(a: &[f32; HEAD], b: &[f32; HEAD]) -> f32 {
    a.iter().zip(b).map(|(a, b)| a * b).sum()
}

fn add(x: &mut Vector, more: &Vector) {
    x.iter_mut().zip(more).for_each(|(x, more)| *x += more);
}

/// Each head brought to length 1, then scaled.
fn direction(vector: &Vector, scales: &[f32; HEADS]) -> Vector {
    let mut result = *vector;
    for (head, scale) in result.chunks_exact_mut(HEAD).zip(scales) {
        let length = head.iter().map(|value| value * value).sum::<f32>().sqrt().max(1e-12);
        head.iter_mut().for_each(|value| *value *= scale / length);
    }
    result
}

impl Step {
    fn run(&self, x: &mut Vector, first_value: &mut Vector, kept: Option<&Kept>) -> Kept {
        let now = self.norm.of(x, WIDTH, LAYER_EPSILON);
        let before = kept.map_or(&now, |kept| &kept.shift);
        let part = |part: usize| blend(&now, before, &self.blend[part]);
        let r = self.r.of(&part(0));
        let k = direction(&self.k.of(&part(1)), &self.k_scale.of(&part(6)).map(sigmoid));
        let mut v = self.v.of(&part(2));
        match &self.first_value {
            None => *first_value = v,
            Some((narrow, widen)) => {
                v = blend(&v, first_value, &widen.of(&narrow.of(&part(2))).map(sigmoid));
            }
        }
        let v = direction(&v, &self.v_scale.of(&part(7)).map(sigmoid));
        let write = self.write.1.of(&self.write.0.of(&part(4))).map(sigmoid);
        let gate = self.gate.1.of(&self.gate.0.of(&part(5)).map(sigmoid));
        let decay = self.decay.1.of(&self.decay.0.of(&part(3)).map(f32::tanh));
        let decay = decay.map(|value| (-(-0.5 - softplus(-value)).exp()).exp());

        let mut matrix = kept.map_or([[0.0; HEAD]; WIDTH], |kept| kept.matrix.exact());
        let mut read = [0.0; WIDTH];
        let mut bonus = [0.0; WIDTH];
        for at in (0..WIDTH).step_by(HEAD) {
            // The part of a vector that belongs to this head.
            let of = |vector: &Vector| -> [f32; HEAD] { std::array::from_fn(|i| vector[at + i]) };
            let (r, k, v, write, decay, extra) = (of(&r), of(&k), of(&v), of(&write), of(&decay), of(&self.bonus));
            let key: [f32; HEAD] = std::array::from_fn(|i| k[i] * write[i]);
            let share: f32 = (0..HEAD).map(|i| r[i] * extra[i] * key[i]).sum();
            for (i, row) in matrix[at..at + HEAD].iter_mut().enumerate() {
                // What the memory holds for this key makes room for the new value.
                let change = v[i] - dot(row, &k);
                for ((held, decay), key) in row.iter_mut().zip(&decay).zip(&key) {
                    *held = *held * decay + change * key;
                }
                read[at + i] = dot(row, &r);
                bonus[at + i] = share * v[i];
            }
        }
        let read = self.out_norm.of(&read, HEAD, GROUP_EPSILON);
        add(x, &self.out.of(&std::array::from_fn(|i| gate[i] * (read[i] + bonus[i]))));

        let mut mixer_shift = [0.0; WIDTH];
        if let Some(mixer) = &self.mixer {
            mixer_shift = mixer.norm.of(x, WIDTH, LAYER_EPSILON);
            let before = kept.map_or(&mixer_shift, |kept| &kept.mixer_shift);
            let k = mixer.k.of(&blend(&mixer_shift, before, &mixer.blend));
            add(x, &mixer.v.of(&k.map(|value| value.max(0.0) * value.max(0.0))));
        }
        let matrix = if ROUNDED.contains(&self.stream) {
            Matrix::rounded(&matrix)
        } else {
            Matrix::Exact(Box::new(matrix))
        };
        Kept { shift: now, matrix, mixer_shift }
    }
}

// MARK: - Forgetting

/// How the chance to recall a card falls while it rests: a mixture of three
/// falls, each with its share, its time in seconds and its speed.
#[derive(Clone, Copy, Debug, PartialEq)]
pub struct Curve([(f64, f64, f64); CURVE_PARTS]);

impl Curve {
    const LONGEST: f64 = 36_500.0;

    pub fn recall(&self, days: f64) -> f64 {
        let seconds = (days * 86_400.0).max(1.0);
        self.0.iter().map(|(share, time, speed)| share * (1.0 + seconds / time).powf(-speed)).sum()
    }

    /// How many days until the chance has fallen to `recall`.
    pub fn days(&self, recall: f64) -> f64 {
        let (mut early, mut late) = (0.0, Self::LONGEST);
        if self.recall(late) >= recall {
            return late;
        }
        for _ in 0..60 {
            let middle = (early + late) / 2.0;
            if self.recall(middle) > recall { early = middle } else { late = middle }
        }
        late
    }
}

impl Model {
    fn curve(&self, x: &Vector) -> Curve {
        let (enter, norm, leave) = &self.curve;
        let x = leave.of(&norm.of(&enter.of(x).map(|value| value.max(0.0)), WIDTH, LAYER_EPSILON));
        let [shares, times, speeds] = self.curve_parts.each_ref().map(|part| part.of(&x).map(f64::from));
        let most = shares.iter().copied().fold(f64::MIN, f64::max);
        let shares = shares.map(|share| (share - most).exp());
        let sum: f64 = shares.iter().sum();
        let size = |x: f64| x.clamp(-25.0, 25.0).exp();
        Curve(std::array::from_fn(|i| (shares[i] / sum, size(times[i]) + 1e-7, size(speeds[i]))))
    }
}

// MARK: - Going through the answers

/// One answer. Cards, notes and decks are numbered from 0 without gaps.
#[derive(Clone, Copy, Debug, PartialEq, Eq, Hash)]
pub struct Review {
    pub card: u32,
    pub note: u32,
    pub deck: u32,
    /// Any count of days that goes up.
    pub day: i32,
    /// When the answer was given, in milliseconds.
    pub time: i64,
    /// How long the answer took, in milliseconds.
    pub taken: u32,
    /// 1 is Again and 4 is Easy.
    pub rating: u8,
}

/// The past of one card.
#[derive(Clone, Copy)]
struct Past {
    first_day: i32,
    day: i32,
    time: i64,
    /// The gaps between its answers added up, from -1 as in the training.
    days: i64,
    seconds: i64,
    /// How many answers and how many cards there were in all.
    answers: i64,
    cards: i64,
    /// How many answers this card had.
    own: usize,
    /// How it is forgotten since the last one.
    curve: Curve,
}

/// Walks through the answers in the order they were given.
pub struct Replay {
    model: Arc<Model>,
    kept: Vec<HashMap<u32, Kept>>,
    cards: HashMap<u32, Past>,
    count: Count,
}

#[derive(Clone, Copy)]
struct Count {
    answers: i64,
    first_day: Option<i32>,
    today: i32,
    answers_today: i64,
    cards_today: i64,
}

/// What an answer replaced.
pub struct Before {
    answer: Review,
    kept: Vec<Option<Kept>>,
    past: Option<Past>,
    count: Count,
}

impl Replay {
    pub fn new(model: Arc<Model>) -> Self {
        Self {
            model,
            kept: STEPS.iter().map(|_| HashMap::new()).collect(),
            cards: HashMap::new(),
            count: Count { answers: 0, first_day: None, today: i32::MIN, answers_today: 0, cards_today: 0 },
        }
    }

    pub(crate) fn model(&self) -> &Model {
        &self.model
    }

    /// The chance to recall the card, asked when it was shown. Looks at nothing
    /// the answer says except when it came and how long it took.
    pub fn expected(&self, review: &Review) -> f32 {
        let (x, _) = self.pass(review, true);
        let ratings = self.model.ratings.of(&self.model.head.of(&x).map(|value| value.max(0.0)));
        let most = ratings.iter().copied().fold(f32::MIN, f32::max);
        let shares = ratings.map(|rating| (rating - most).exp());
        1.0 - shares[0] / shares.iter().sum::<f32>()
    }

    /// How many answers of this card are remembered.
    pub fn answers(&self, card: u32) -> usize {
        self.cards.get(&card).map_or(0, |past| past.own)
    }

    /// When the card was answered last, in milliseconds, and how the chance to
    /// recall it falls since.
    pub fn since(&self, card: u32) -> Option<(i64, Curve)> {
        self.cards.get(&card).map(|past| (past.time, past.curve))
    }

    /// How the chance to recall the card would fall after this answer.
    pub fn curve(&mut self, answer: &Review) -> Curve {
        let before = self.learn(answer);
        let curve = self.cards[&answer.card].curve;
        self.undo(before);
        curve
    }

    /// Takes back the last answer.
    pub fn undo(&mut self, before: Before) {
        for ((kept, step), places) in before.kept.into_iter().zip(STEPS).zip(&mut self.kept) {
            put(places, place(&before.answer, step.0), kept);
        }
        put(&mut self.cards, before.answer.card, before.past);
        self.count = before.count;
    }

    /// Returns what it takes to undo this.
    pub fn learn(&mut self, review: &Review) -> Before {
        let (x, kept) = self.pass(review, false);
        let before = Before {
            answer: *review,
            kept: (kept.into_iter().zip(STEPS).zip(&mut self.kept))
                .map(|((kept, step), places)| places.insert(place(review, step.0), kept))
                .collect(),
            past: self.cards.get(&review.card).copied(),
            count: self.count,
        };
        let count = &mut self.count;
        if review.day != count.today {
            (count.today, count.answers_today, count.cards_today) = (review.day, 0, 0);
        }
        count.first_day.get_or_insert(review.day);
        count.cards_today += i64::from(before.past.is_none());
        let answers = count.answers;
        count.answers += 1;
        count.answers_today += 1;
        let (days, seconds) = self.gap(review, false);
        let past = Past {
            first_day: before.past.map_or(review.day, |past| past.first_day),
            day: review.day,
            time: review.time,
            days: before.past.map_or(0, |past| past.days) + days,
            seconds: before.past.map_or(0, |past| past.seconds) + seconds,
            answers,
            cards: self.cards.len() as i64 + i64::from(before.past.is_none()),
            own: before.past.map_or(0, |past| past.own) + 1,
            curve: self.model.curve(&x),
        };
        self.cards.insert(review.card, past);
        before
    }

    fn pass(&self, review: &Review, is_question: bool) -> (Vector, Vec<Kept>) {
        let model = &self.model;
        let x = model.enter.of(&self.features(review, is_question)).map(swish);
        let mut x = model.narrow.of(&model.enter_norm.of(&x, HIDDEN, LAYER_EPSILON)).map(swish);
        let mut first_values = [[0.0; WIDTH]; STREAMS];
        let kept = model.steps.iter().zip(&self.kept).map(|(step, places)| {
            step.run(&mut x, &mut first_values[step.stream], places.get(&place(review, step.stream)))
        });
        let kept = kept.collect();
        (model.leave_norm.of(&x, WIDTH, LAYER_EPSILON), kept)
    }

    /// Days and seconds since the last answer of the card, -1 without one. A
    /// question ends when the card is shown.
    fn gap(&self, review: &Review, is_question: bool) -> (i64, i64) {
        let Some(past) = self.cards.get(&review.card) else { return (-1, -1) };
        let seconds = (review.time - past.time) / 1000 - if is_question { i64::from(review.taken / 1000) } else { 0 };
        (i64::from(review.day - past.day), seconds.max(0))
    }

    /// What the network sees, on the scales it was trained with.
    fn features(&self, review: &Review, is_question: bool) -> [f32; FEATURES] {
        let past = self.cards.get(&review.card);
        let (days, seconds) = self.gap(review, is_question);
        let all_days = past.map_or(0, |past| past.days) + days;
        let all_seconds = past.map_or(0, |past| past.seconds) + seconds;
        let is_new_day = review.day != self.count.today;
        let first_day = self.count.first_day.unwrap_or(review.day);
        let day = i64::from(review.day - first_day);
        let day_before = if self.count.first_day.is_some() { i64::from(self.count.today - first_day) } else { 0 };
        let cards = self.cards.len() as i64;

        let gap = |x: i64| if x <= -1 { 0.0 } else { (1.0 + 1e-5 + x as f32).ln() };
        let count = |x: i64| (3.0 + x as f32).ln();
        let turn = |x: i64, period: i64| (2.0 * PI * x.rem_euclid(period) as f32 / period as f32).sin_cos();
        const DAY: i64 = 86_400;

        let mut features = [0.0; FEATURES];
        features[0] = (gap(days) - 1.51) / 1.62;
        features[1] = (gap(all_days) - 2.14) / 2.25;
        features[2] = (gap(seconds) - 9.96) / 5.21;
        (features[3], features[4]) = turn(seconds, DAY);
        features[5] = (gap(all_seconds) - 10.86) / 5.80;
        (features[6], features[7]) = turn(all_seconds, DAY);
        if !is_question {
            features[8] = ((10.0 + review.taken as f32).ln() - 8.9) / 1.07;
            features[8 + usize::from(review.rating.clamp(1, 4))] = 1.0;
        }
        // 13 to 15 tell of deleted cards and 22 of the card's queue. Unused.
        features[16] = (E + (day - day_before) as f32).ln().ln();
        features[17] = (day.rem_euclid(7) as f32 - 3.0) / 3.0;
        features[18] = (count(past.map_or(0, |past| cards - past.cards)) - 2.945) / 2.011;
        features[19] = (count(past.map_or(0, |past| self.count.answers - past.answers - 1)) - 4.64) / 2.59;
        let cards_today = if is_new_day { 0 } else { self.count.cards_today };
        features[20] = (count(cards_today + i64::from(past.is_none())) - 2.55) / 1.41;
        features[21] = (count(if is_new_day { 0 } else { self.count.answers_today }) - 4.59) / 1.30;
        features[23] = f32::from(u8::from(is_question));
        let mut at = 24;
        for (stream, length) in [(0, 12), (2, 12), (1, 8), (3, 8)] {
            let mut code = code(stream, place(review, stream));
            for feature in &mut features[at..at + length] {
                *feature = (code & 3) as f32 - 1.5;
                code >>= 2;
            }
            at += length;
        }
        let card_day = past.map_or(day, |past| i64::from(past.first_day - first_day));
        for period in [3, 7, 30, 100, 365, 3650, 36_500] {
            (features[at], features[at + 1]) = turn(day, period);
            (features[at + 2], features[at + 3]) = turn(card_day, period);
            at += 4;
        }
        features
    }
}

fn put<T>(places: &mut HashMap<u32, T>, place: u32, value: Option<T>) {
    match value {
        Some(value) => places.insert(place, value),
        None => places.remove(&place),
    };
}

/// The number of the answer's card, deck or note. All decks count as one
/// preset: which one it is changed no guess worth mentioning.
fn place(review: &Review, stream: usize) -> u32 {
    match stream {
        0 => review.card,
        1 => review.deck,
        2 => review.note,
        _ => 0,
    }
}

/// Any fixed bits do that tell one card, note or deck from another.
fn code(stream: usize, place: u32) -> u64 {
    let mut x = (u64::from(place) << 2 | stream as u64).wrapping_add(1).wrapping_mul(0x9e37_79b9_7f4a_7c15);
    x = (x ^ x >> 30).wrapping_mul(0xbf58_476d_1ce4_e5b9);
    x = (x ^ x >> 27).wrapping_mul(0x94d0_49bb_1331_11eb);
    x ^ x >> 31
}

#[cfg(test)]
pub(crate) mod tests {
    use super::*;

    /// A weight file with every tensor there is, filled with small numbers that
    /// follow from their place. The real one is not part of this code.
    pub(crate) fn weight_file() -> Vec<u8> {
        let mut tensors: Vec<(String, Vec<u32>)> = Vec::new();
        let mut add = |name: String, shape: &[u32]| tensors.push((name, shape.to_vec()));
        let linear = |add: &mut dyn FnMut(String, &[u32]), name: String, out: u32, into: u32, has_bias: bool| {
            add(format!("{name}.weight"), &[out, into]);
            if has_bias {
                add(format!("{name}.bias"), &[out]);
            }
        };
        linear(&mut add, "features2card.0".into(), 128, 92, true);
        linear(&mut add, "features2card.3".into(), 64, 128, true);
        linear(&mut add, "head_p.0".into(), 128, 64, true);
        linear(&mut add, "p_linear".into(), 4, 128, true);
        linear(&mut add, "head_w.0".into(), 64, 64, true);
        linear(&mut add, "head_w.4".into(), 128, 64, true);
        for name in ["gru_w", "gru_s", "gru_d"] {
            add(format!("{name}_weight"), &[3, 128]);
            add(format!("{name}_bias"), &[3]);
        }
        for (name, size) in [("features2card.2", 128), ("prehead_norm", 64), ("head_w.2", 64)] {
            add(format!("{name}.weight"), &[size]);
            add(format!("{name}.bias"), &[size]);
        }
        for (stream, layer) in STEPS {
            let time = format!("rwkv_modules.{stream}.blocks.{layer}.time_mixer");
            for name in ["layer_norm", "out_group_norm"] {
                add(format!("{time}.{name}.weight"), &[64]);
                add(format!("{time}.{name}.bias"), &[64]);
            }
            add(format!("{time}.rkvdag_lerp"), &[8, 1, 1, 64]);
            add(format!("{time}.bonus"), &[1, 1, 4, 16]);
            for name in ["W_r", "W_k", "W_v", "W_o"] {
                linear(&mut add, format!("{time}.{name}"), 64, 64, false);
            }
            for name in ["k_scale_linear", "v_scale_linear"] {
                linear(&mut add, format!("{time}.{name}"), 4, 64, true);
            }
            let value = if layer == 0 { (1, 1, 1) } else { (2, 64, 64) };
            linear(&mut add, format!("{time}.v_lora_simple.A"), value.0, value.1, false);
            linear(&mut add, format!("{time}.v_lora_simple.B_and_lamb"), value.2, value.0, true);
            for name in ["a_lora_simple", "d_lora_mlp"] {
                linear(&mut add, format!("{time}.{name}.A"), 4, 64, false);
                linear(&mut add, format!("{time}.{name}.B_and_lamb"), 64, 4, true);
            }
            linear(&mut add, format!("{time}.lora_A_g"), 4, 64, false);
            linear(&mut add, format!("{time}.lora_B_g"), 64, 4, false);
            let channel = format!("rwkv_modules.{stream}.blocks.{layer}.channel_mixer");
            let size = if MIXING.contains(&(stream, layer)) { 64 } else { 1 };
            add(format!("{channel}.layer_norm.weight"), &[size]);
            add(format!("{channel}.layer_norm.bias"), &[size]);
            add(format!("{channel}.lerp_k"), &[1, 1, size]);
            linear(&mut add, format!("{channel}.W_k"), size, size, false);
            linear(&mut add, format!("{channel}.W_v"), size, size, false);
        }
        let mut file = Tensors::MAGIC.to_vec();
        file.extend((tensors.len() as u32).to_le_bytes());
        for (at, (name, shape)) in tensors.iter().enumerate() {
            file.extend((name.len() as u16).to_le_bytes());
            file.extend(name.as_bytes());
            file.push(shape.len() as u8);
            shape.iter().for_each(|size| file.extend(size.to_le_bytes()));
            for place in 0..shape.iter().product::<u32>() {
                let bits = code(at % 4, place);
                file.extend(((bits % 1000) as f32 / 1000.0 - 0.5).to_le_bytes());
            }
        }
        file
    }

    pub(crate) fn model() -> Arc<Model> {
        Arc::new(Model::read(&weight_file()).unwrap())
    }

    fn review(card: u32, day: i32, rating: u8) -> Review {
        let time = i64::from(day) * 86_400_000 + i64::from(card) * 20_000;
        Review { card, note: card / 2, deck: card % 3, day, time, taken: 6_500, rating }
    }

    fn history() -> Vec<Review> {
        (0..40)
            .flat_map(|day| (0..30).filter(move |card| day % (1 + card % 7) == 0).map(move |card| (card, day)))
            .map(|(card, day)| review(card as u32, day, 1 + ((card * 3 + day) % 4) as u8))
            .collect()
    }

    fn guesses(reviews: &[Review]) -> Vec<f32> {
        let mut replay = Replay::new(model());
        reviews
            .iter()
            .map(|review| {
                let guess = replay.expected(review);
                replay.learn(review);
                guess
            })
            .collect()
    }

    #[test]
    fn a_guess_knows_nothing_of_its_answer_or_of_later_ones() {
        let reviews = history();
        let guesses = self::guesses(&reviews);
        assert!(guesses.iter().all(|guess| (0.0..=1.0).contains(guess)));
        let half = reviews.len() / 2;
        let mut changed = reviews.clone();
        changed[half..].iter_mut().for_each(|review| review.rating = 5 - review.rating);
        let same = self::guesses(&changed);
        assert_eq!(guesses[..=half], same[..=half]);
        assert_ne!(guesses[half + 1..], same[half + 1..]);
    }

    #[test]
    fn a_question_leaves_no_trace_and_counts_the_time_since_the_answer() {
        let mut replay = Replay::new(model());
        for review in &history() {
            replay.learn(review);
        }
        let next = review(4, 60, 3);
        let guess = replay.expected(&next);
        assert_ne!(guess, replay.expected(&review(4, 400, 3)));
        assert_eq!(guess, replay.expected(&Review { rating: 1, ..next }));
    }

    #[test]
    fn what_the_network_sees_is_on_the_scales_of_the_training() {
        let mut replay = Replay::new(model());
        let first = replay.features(&review(0, 100, 3), false);
        // The first answer of all: no gap, on the first day.
        assert_eq!(first[0], (0.0 - 1.51) / 1.62);
        assert_eq!(first[9..13], [0.0, 0.0, 1.0, 0.0]);
        assert!((first[8] - (6510.0_f32.ln() - 8.9) / 1.07).abs() < 1e-6);
        assert!(first[16].abs() < 1e-6);
        assert_eq!((first[17], first[23]), (-1.0, 0.0));
        replay.learn(&review(0, 100, 3));
        replay.learn(&review(1, 100, 1));
        let asked = replay.features(&review(0, 103, 3), true);
        assert!((asked[0] - ((4.00001_f32).ln() - 1.51) / 1.62).abs() < 1e-6);
        assert!((asked[1] - ((3.00001_f32).ln() - 2.14) / 2.25).abs() < 1e-6);
        // Shown 6 seconds before it was answered.
        assert!((asked[2] - ((3.0 * 86_400.0 - 5.0_f32).ln() - 9.96) / 5.21).abs() < 1e-5);
        assert_eq!(asked[8..13], [0.0; 5]);
        // One new card and one answer since.
        assert!((asked[18] - (4.0_f32.ln() - 2.945) / 2.011).abs() < 1e-6);
        assert!((asked[19] - (4.0_f32.ln() - 4.64) / 2.59).abs() < 1e-6);
        assert_eq!(asked[23], 1.0);
        assert!(asked.iter().all(|feature| feature.is_finite()));
    }

    /// Undo has to bring back every memory, also of a card never seen before.
    #[test]
    fn what_was_taken_back_leaves_no_trace() {
        let (reviews, asked) = (history(), review(4, 60, 3));
        let mut replay = Replay::new(model());
        for review in &reviews {
            replay.learn(review);
        }
        let guess = replay.expected(&asked);
        let answers = [review(4, 41, 1), review(4, 41, 3), review(90, 41, 3), review(5, 42, 2)];
        let taken_back: Vec<_> = answers.iter().map(|answer| replay.learn(answer)).collect();
        assert_ne!(guess, replay.expected(&asked));
        assert_eq!((replay.answers(90), replay.answers(4)), (1, 10));
        taken_back.into_iter().rev().for_each(|before| replay.undo(before));
        assert_eq!(guess, replay.expected(&asked));
        assert_eq!((replay.answers(90), replay.answers(4)), (0, 8));

        let curve = replay.curve(&answers[0]);
        assert_eq!(guess, replay.expected(&asked));
        replay.learn(&answers[0]);
        assert_eq!(replay.since(4), Some((answers[0].time, curve)));
        assert_eq!(replay.since(90), None);
    }

    #[test]
    fn a_curve_tells_when_a_card_has_to_come_back() {
        let curve = Curve([(0.5, 86_400.0, 0.5), (0.3, 8_640_000.0, 1.0), (0.2, 1e9, 0.1)]);
        assert!(curve.recall(0.0) > 0.99);
        let days = curve.days(0.9);
        assert!((curve.recall(days) - 0.9).abs() < 1e-9 && (0.4..0.6).contains(&days), "{days}");
        assert!(curve.days(0.8) > days);
        // Never forgotten: some end there has to be.
        assert_eq!(Curve([(1.0, 1e12, 0.1), (0.0, 1.0, 1.0), (0.0, 1.0, 1.0)]).days(0.9), 36_500.0);
    }

    #[test]
    fn a_broken_file_is_no_model() {
        let file = weight_file();
        assert!(Model::read(&file).is_some());
        assert!(Model::read(&[]).is_none());
        assert!(Model::read(b"ARWKVWEIGHTS1").is_none());
        for length in [20, 1000, file.len() / 2, file.len() - 1] {
            assert!(Model::read(&file[..length]).is_none());
        }
        let mut renamed = file.clone();
        renamed[19] ^= 1;
        assert!(Model::read(&renamed).is_none());
    }
}
