"""The bar below a card: colored answer buttons, and dates that count how long
the user thought."""

from __future__ import annotations

import json
from typing import Any

import aqt
from anki.collection import Collection
from anki.scheduler_pb2 import SchedulingStates
from aqt import gui_hooks
from aqt.ranvier import engine
from aqt.ranvier.study import Pace, duration, load
from aqt.ranvier.wrap import replace
from aqt.reviewer import Reviewer

RWKV_STATES = 6


def install() -> None:
    def read_pace(state: str, _before: str) -> None:
        if state == "review":
            load(Pace.read, lambda _pace: None)

    gui_hooks.state_did_change.append(read_pace)

    @replace(Reviewer, "_get_next_v3_card")
    def get_card(original: Any, reviewer: Reviewer) -> None:
        original(reviewer)
        reviewer._ranvier_given = reviewer._v3 and reviewer._v3.states.SerializeToString()  # type: ignore

    @replace(Reviewer, "_answerButtons")
    def answer_buttons(original: Any, reviewer: Reviewer) -> str:
        _count_time(reviewer)
        return original(reviewer)

    @replace(Reviewer, "_remaining")
    def remaining(original: Any, reviewer: Reviewer) -> str:
        counts = original(reviewer)
        if not counts or not Pace.latest:
            return counts
        _, waiting = reviewer._v3.counts()
        return f'{counts}<span class="rv-left"> · about {duration(Pace.latest.minutes(*waiting))} left</span>'


def _count_time(reviewer: Reviewer) -> None:
    """The days on the buttons, now that it is known how long the answer took."""
    weights = engine.weights()
    # Custom scheduling code or an add-on may have changed them already.
    if not weights or reviewer._v3.states.SerializeToString() != reviewer._ranvier_given:  # type: ignore
        return
    states = states_after(aqt.mw.col, weights, reviewer.card.id, reviewer.card.time_taken(capped=False))
    if states:
        states.current.CopyFrom(reviewer._v3.states.current)
        reviewer._v3.states = states
        reviewer._ranvier_given = states.SerializeToString()  # type: ignore


def states_after(col: Collection, weights: str, card: int, taken: int) -> SchedulingStates | None:
    """None while FSRS sets the dates."""
    request = json.dumps({"weights": weights, "card": card, "taken": taken}).encode()
    output = col._backend._run_command(engine.SERVICE, RWKV_STATES, request)
    return SchedulingStates.FromString(output) if output else None
