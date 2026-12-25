"""The bar below a card: colored answer buttons, and dates that count how long
the user thought."""

from __future__ import annotations

from typing import Any

import aqt
from aqt import gui_hooks
from aqt.ranvier import engine, latest
from aqt.ranvier.page import duration
from aqt.ranvier.wrap import before, replace
from aqt.reviewer import Reviewer


def install() -> None:
    def read_pace(state: str, _before: str) -> None:
        if state == "review":
            latest.read_pace()

    gui_hooks.state_did_change.append(read_pace)

    @before(Reviewer, "_answerButtons")
    def count_time(reviewer: Reviewer) -> None:
        """The days on the buttons, now that it is known how long the answer took."""
        card, shown = reviewer.card, reviewer._v3.states
        if states := engine.buttons(aqt.mw.col, card.id, shown, card.time_taken(capped=False)):
            reviewer._v3.states = states

    @replace(Reviewer, "_remaining")
    def remaining(original: Any, reviewer: Reviewer) -> str:
        counts, pace = original(reviewer), latest.numbers.pace
        if not counts or not pace:
            return counts
        _, waiting = reviewer._v3.counts()
        return f'{counts}<span class="rv-left"> · about {duration(pace.minutes(*waiting))} left</span>'
