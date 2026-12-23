#![allow(clippy::unwrap_used)]

mod learner;

use learner::Learner;
use memory_layers::trial::{run, Verdict, MIN_PREDICTIONS};
use memory_layers::{Answer, Group};

#[test]
fn passes_for_a_learner_with_weak_systems() {
    let mut learner = Learner::new((0.6, 0.4, 0.5), 3);
    learner.power = 0.8;
    let (answers, groups, truth) = learner.study();
    let trial = run(&answers, &groups);
    assert_eq!(trial.verdict, Verdict::Passed, "{trial:?}");
    assert!(trial.predictions >= MIN_PREDICTIONS);

    // The layers come closer to what really happened in the weak systems.
    let weakest = trial.weakest;
    assert!((weakest.layers - weakest.recalled).abs() < (weakest.fsrs - weakest.recalled).abs(), "{weakest:?}");

    let worst = (0..truth.len()).min_by(|a, b| truth[*a].total_cmp(&truth[*b])).unwrap();
    let best = (0..truth.len()).max_by(|a, b| truth[*a].total_cmp(&truth[*b])).unwrap();
    let (worst, best) = (trial.systems[worst].unwrap(), trial.systems[best].unwrap());
    assert!(worst.is_clear && worst.lasting < 0.8, "{worst:?}");
    assert!(best.is_clear && best.lasting > 1.2, "{best:?}");
}

/// The layers must fade out by themselves when there is nothing to find.
#[test]
fn does_not_pass_and_does_no_harm_when_all_systems_are_alike() {
    for seed in 1..=8 {
        let (answers, groups, _) = Learner::new((0.0, 0.0, 0.4), seed).study();
        let trial = run(&answers, &groups);
        assert_ne!(trial.verdict, Verdict::Passed, "{seed}: {trial:?}");
        assert!(trial.gain.share > -0.002 && trial.gain_from_groups.share.abs() < 0.002, "{seed}: {trial:?}");
    }
}

/// The gain has to come from where the cards belong, not from the arithmetic.
#[test]
fn does_not_pass_when_the_cards_are_sorted_at_random() {
    let (answers, groups, _) = Learner::new((0.6, 0.4, 0.5), 3).study();
    let mixed: Vec<Group> = (0..groups.len()).map(|card| groups[card * 7919 % groups.len()]).collect();
    let trial = run(&answers, &mixed);
    assert_ne!(trial.verdict, Verdict::Passed, "{trial:?}");
    assert!(trial.gain_from_groups.share < 0.001, "{trial:?}");
}

#[test]
fn says_when_it_is_too_early() {
    let mut learner = Learner::new((0.6, 0.4, 0.5), 3);
    learner.days = 20;
    let (answers, groups, _) = learner.study();
    assert_eq!(run(&answers, &groups).verdict, Verdict::TooEarly);

    assert_eq!(run(&[], &[]).verdict, Verdict::TooEarly);
    let one = [Answer { card: 0, day: 0, rating: 3 }, Answer { card: 0, day: 2, rating: 1 }];
    let trial = run(&one, &[Group { system: 0, topic: 0 }, Group { system: 1, topic: 1 }]);
    assert_eq!(trial.verdict, Verdict::TooEarly);
    assert!(trial.systems[0].is_some() && trial.systems[1].is_none());
}

#[test]
fn the_same_answers_give_the_same_result() {
    let (answers, groups, _) = Learner::new((0.3, 0.3, 0.5), 9).study();
    assert_eq!(run(&answers, &groups), run(&answers, &groups));
}
