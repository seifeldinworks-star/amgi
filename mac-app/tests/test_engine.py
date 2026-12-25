"""The engine by itself: what Anki's reviewer gets from it."""

from __future__ import annotations

import inspect
import re
from pathlib import Path

import pytest
from anki import _backend_generated as generated
from anki.collection import Collection
from anki.scheduler.v3 import CardAnswer
from conftest import add_network

from aqt.ranvier import engine

RUST = Path(__file__).parents[1] / "rust" / "ranvier.rs"


def answer(col: Collection, taken: int = 0, change: int = 0) -> int:
    """Answers the next card with Good, and returns it."""
    queued = col.sched.get_queued_cards().cards[0]
    card = col.get_card(queued.card.id)
    card.start_timer()
    card.timer_started -= taken
    answer = col.sched.build_answer(card=card, states=queued.states, rating=CardAnswer.GOOD)
    if change:
        answer.new_state.normal.review.scheduled_days = change
    col.sched.answer_card(answer)
    return card.id


def good_days(col: Collection) -> int:
    return col.sched.get_queued_cards().cards[0].states.good.normal.review.scheduled_days


@pytest.mark.parametrize(
    "name, method", [("GET_QUEUED_CARDS", "get_queued_cards_raw"), ("ANSWER_CARD", "answer_card_raw")]
)
def test_methods_have_the_numbers_of_this_anki(name: str, method: str) -> None:
    source = inspect.getsource(getattr(generated.RustBackendGenerated, method))
    numbers = re.search(r"_run_command\((\d+), (\d+)", source)
    ours = re.search(rf"const {name}: \(u32, u32\) = \((\d+), (\d+)\)", RUST.read_text())
    assert numbers and ours and numbers.groups() == ours.groups()


def test_rwkv_sets_the_dates_once_it_is_ready(col: Collection, network: None) -> None:
    by_fsrs = good_days(col)
    assert by_fsrs > 2
    engine.start(col)
    # It never expects 90%, so the card has to come back at once. The engine
    # keeps the buttons a day apart.
    assert good_days(col) == 2
    card = answer(col)
    assert col.get_card(card).ivl == 2
    assert engine.card(col, card)["dateBy"] == "rwkv"
    col.undo()
    assert col.get_card(card).ivl == 100


def test_without_the_network_fsrs_sets_the_dates_again(col: Collection, network: None) -> None:
    by_fsrs = good_days(col)
    engine.start(col)
    assert good_days(col) != by_fsrs
    engine.remove(col)
    assert good_days(col) == by_fsrs
    card = answer(col)
    assert col.get_card(card).ivl == by_fsrs


def test_a_date_that_something_else_chose_stays(col: Collection, network: None) -> None:
    engine.start(col)
    card = answer(col, change=33)
    assert col.get_card(card).ivl == 33


def test_a_later_look_at_the_buttons_is_what_is_answered(col: Collection, network: None) -> None:
    engine.start(col)
    queued = col.sched.get_queued_cards().cards[0]
    states = engine.buttons(col, queued.card.id, queued.states, 4000)
    assert states
    card = col.get_card(queued.card.id)
    card.start_timer()
    col.sched.answer_card(col.sched.build_answer(card=card, states=states, rating=CardAnswer.GOOD))
    assert col.get_card(card.id).ivl == states.good.normal.review.scheduled_days
    assert engine.card(col, card.id)["dateBy"] == "rwkv"


@pytest.mark.parametrize("name", ["again", "hard", "good", "easy"])
def test_buttons_that_something_else_changed_stay(col: Collection, network: None, name: str) -> None:
    engine.start(col)
    queued = col.sched.get_queued_cards().cards[0]
    getattr(queued.states, name).normal.review.scheduled_days = 33
    assert engine.buttons(col, queued.card.id, queued.states, 4000) is None


def test_buttons_of_fsrs_stay(col: Collection) -> None:
    engine.start(col)
    queued = col.sched.get_queued_cards().cards[0]
    assert engine.buttons(col, queued.card.id, queued.states, 4000) is None
    assert engine.card(col, queued.card.id) is None


def test_rwkv_that_is_ready_while_a_card_is_shown_sets_its_date(col: Collection, network: None) -> None:
    engine.remove(col)
    queued = col.sched.get_queued_cards().cards[0]
    add_network()
    engine.start(col)
    states = engine.buttons(col, queued.card.id, queued.states, 4000)
    assert states and states.good.normal.review.scheduled_days == 2


def test_the_date_is_the_one_on_the_button_if_rwkv_is_ready_only_after_it(col: Collection, network: None) -> None:
    engine.remove(col)
    queued = col.sched.get_queued_cards().cards[0]
    add_network()
    engine.start(col)
    card = col.get_card(queued.card.id)
    card.start_timer()
    col.sched.answer_card(col.sched.build_answer(card=card, states=queued.states, rating=CardAnswer.GOOD))
    assert col.get_card(card.id).ivl == queued.states.good.normal.review.scheduled_days > 2


def test_the_collection_stays_valid(col: Collection, network: None) -> None:
    engine.start(col)
    answer(col)
    problems, is_ok = col.fix_integrity()
    # The cards of the test lack the time of their last answer.
    assert is_ok or "last review time" in problems, problems


def test_optimizing_all_presets_counts_suspended_cards(col: Collection) -> None:
    from anki.deck_config_pb2 import UPDATE_DECK_CONFIGS_MODE_COMPUTE_ALL_PARAMS
    from anki.decks import UpdateDeckConfigs

    col.sched.suspend_cards(col.find_cards("deck:*"))
    options = col.decks.get_deck_configs_for_update(1)  # type: ignore[arg-type]
    col.decks.update_deck_configs(
        UpdateDeckConfigs(
            target_deck_id=1,
            configs=[options.all_config[0].config],
            mode=UPDATE_DECK_CONFIGS_MODE_COMPUTE_ALL_PARAMS,
            limits=options.current_deck.limits,
            fsrs=True,
        )
    )
    saved = col.decks.get_deck_configs_for_update(1).all_config[0].config.config  # type: ignore[arg-type]
    assert len(saved.fsrs_params_6) == 21
