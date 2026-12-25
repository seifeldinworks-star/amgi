"""The numbers on the screens."""

from __future__ import annotations

from datetime import date, datetime

import pytest
from anki.collection import Collection

from aqt.ranvier.study import Finish, Insights, Today, answers_by_day, color_indexes, rounded, streak


@pytest.mark.parametrize(
    "days, expected",
    [
        ([], 0),
        ([0], 1),
        ([-1, -2], 2),  # today has only begun
        ([0, -2], 2),  # a freeze
        ([0, -3], 1),  # two days in a row are too many
        ([0, -2, -4], 2),  # and so are two in one week
        ([0, -2, -3, -4, -5, -6, -7, -8, -10], 9),
    ],
)
def test_streak(days: list[int], expected: int) -> None:
    assert streak(dict.fromkeys(days, 5)) == expected


@pytest.mark.parametrize("minutes, text", [(0.2, "1m"), (8, "8m"), (62, "1h"), (68, "1h 10m"), (3100, "52h")])
def test_rounded_time(minutes: float, text: str) -> None:
    assert rounded(minutes) == text


def test_answers_belong_to_their_day(col: Collection) -> None:
    end = col.sched.day_cutoff
    col.db.execute("delete from revlog")
    for number, seconds in enumerate((-1, -86_399, -86_401, -3 * 86_400 - 1)):
        col.db.execute("insert into revlog values (?, 1, 0, 3, 1, 1, 0, 1000, 1)", (end + seconds) * 1000 + number)
    col.db.execute("insert into revlog values (?, 1, 0, 0, 1, 1, 0, 0, 4)", (end - 5) * 1000)
    assert answers_by_day(col) == {0: 2, -1: 1, -3: 1}


def test_today_is_the_day_that_began_before_the_cutoff(col: Collection) -> None:
    today = Today.read(col)
    began = datetime.fromtimestamp(col.sched.day_cutoff - 86_400).date()
    assert today.day(0) == began
    assert (today.day(0) - today.day(-30)).days == 30
    assert len(today.pace.seconds) == 3 and all(it > 0 for it in today.pace.seconds)


def test_a_subdeck_has_the_color_of_its_deck(col: Collection) -> None:
    first, second = col.decks.id("B"), col.decks.id("A::Sub")
    top = col.decks.id("A")
    tree = col.sched.deck_due_tree()
    # In the order they were made, so a new deck changes no color.
    places = sorted((node.deck_id for node in tree.children))
    colors = color_indexes(tree)
    assert colors[first] == places.index(first)
    assert colors[second] == colors[top] == places.index(top)
    assert colors == color_indexes(col.decks.deck_tree())


def test_finish_and_insights(col: Collection) -> None:
    deck = col.decks.id("Default")
    finish = Finish.read(col, deck, "deck:Default")
    assert finish and (finish.new_cards, finish.suspended, finish.limit) == (1, 0, 20)
    began = datetime.fromtimestamp(col.sched.day_cutoff - 86_400).date()
    assert finish.done_by(7) == began and isinstance(finish.done_by(1), date)
    assert finish.minutes(7) > 0 and finish.minutes_a_day(7)
    insights = Insights.read(col, "deck:Default")
    assert insights.mature == 20 and insights.streak == 0 and insights.last_studied

    col.sched.suspend_cards(col.find_cards("is:new"))
    assert Finish.read(col, deck, "deck:Default") is None
