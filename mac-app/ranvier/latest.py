"""The numbers read last, so that a screen shows something at once while it reads
them again. They belong to the open profile and go with it."""

from __future__ import annotations

import logging
from collections.abc import Callable
from dataclasses import dataclass
from typing import Any, TypeVar

import aqt
from anki.collection import Collection
from aqt import gui_hooks
from aqt.operations import QueryOp
from aqt.ranvier.study import DeckNumbers, Pace, Today

logger = logging.getLogger(__name__)
T = TypeVar("T")


@dataclass
class Numbers:
    today: Today | None = None
    # The deck that was open last.
    deck: DeckNumbers | None = None
    pace: Pace | None = None


numbers = Numbers()


def install() -> None:
    gui_hooks.profile_will_close.append(forget)


def forget() -> None:
    global numbers
    numbers = Numbers()


def read_today(then: Callable[[], Any]) -> None:
    def keep(today: Today) -> None:
        numbers.today, numbers.pace = today, today.pace
        then()

    load(Today.read, keep)


def read_deck(then: Callable[[], Any]) -> None:
    def keep(deck: DeckNumbers) -> None:
        numbers.deck, numbers.pace = deck, deck.pace
        then()

    load(DeckNumbers.read, keep)


def read_pace() -> None:
    def keep(pace: Pace) -> None:
        numbers.pace = pace

    load(Pace.read, keep)


def load(read: Callable[[Collection], T], show: Callable[[T], Any]) -> None:
    """Reads in the background. A failure is logged and leaves the part out, as
    the rest of the screen works without it."""
    asked = aqt.mw.col

    def if_still_open(found: T) -> None:
        # Not the numbers of one profile in the next.
        if asked and aqt.mw.col is asked:
            show(found)

    QueryOp(parent=aqt.mw, op=read, success=if_still_open).failure(
        lambda error: logger.error("Ranvier could not read its numbers", exc_info=error)
    ).run_in_background()
