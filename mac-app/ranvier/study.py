"""What the screens say about the user's studying: the same numbers, by the
same rules, as on the phone."""

from __future__ import annotations

import html
import logging
from collections.abc import Callable
from dataclasses import dataclass, field
from datetime import date, datetime, timedelta
from typing import Any, ClassVar, TypeVar

import aqt
from anki.collection import Collection
from anki.decks import DeckId, DeckTreeNode
from aqt.operations import QueryOp
from aqt.ranvier import engine

YEAR = 365
# A freeze covers one missed day, and the next one is ready a week later.
DAYS_PER_FREEZE = 7
# Where the time to finish a deck ends up as a rule, against the estimate.
LIKELY = (0.7, 1.3)

logger = logging.getLogger(__name__)
T = TypeVar("T")


def load(read: Callable[[Collection], T], show: Callable[[T], Any]) -> None:
    """Reads in the background. A failure is logged and leaves the part out, as
    the rest of the screen works without it."""
    QueryOp(parent=aqt.mw, op=read, success=show).failure(
        lambda error: logger.error("Ranvier could not read its numbers", exc_info=error)
    ).run_in_background()


def answers_by_day(col: Collection) -> dict[int, int]:
    """The answers of the last year; 0 is today, -1 yesterday."""
    end = col.sched.day_cutoff
    rows = col.db.all(
        "select (id / 1000 - ?1) / 86400, count() from revlog where ease > 0 and id > (?1 - ?2 * 86400) * 1000 group by 1",
        end,
        YEAR,
    )
    # SQLite rounds to zero, and every answer came before the end of today.
    return {int(offset): count for offset, count in rows}


def streak(totals: dict[int, int]) -> int:
    days, pending, last_frozen = 0, False, None
    for offset in range(0 if totals.get(0) else -1, -YEAR, -1):
        if totals.get(offset):
            days, pending = days + 1, False
        elif pending or (last_frozen is not None and last_frozen - offset < DAYS_PER_FREEZE):
            break
        else:
            pending, last_frozen = True, offset
    return days


def waiting(node: DeckTreeNode) -> int:
    return node.new_count + node.learn_count + node.review_count


def color_indexes(tree: DeckTreeNode) -> dict[int, int]:
    """Each deck on top of the list has a color, which its subdecks share."""
    found: dict[int, int] = {}

    def give(node: DeckTreeNode, index: int) -> None:
        found[node.deck_id] = index
        for child in node.children:
            give(child, index)

    for index, top in enumerate(sorted(tree.children, key=lambda node: node.deck_id)):
        give(top, index)
    return found


@dataclass
class Pace:
    """The seconds that a new, a learning and a review card take."""

    seconds: list[float]
    # The one read last, for a screen that cannot wait.
    latest: ClassVar[Pace | None] = None

    @staticmethod
    def read(col: Collection) -> Pace:
        times = engine.call(col, engine.STUDY_TIMES)
        assert times
        Pace.latest = Pace(times["cards"])
        return Pace.latest

    def minutes(self, new: int, learn: int, review: int) -> int:
        seconds = sum(count * each for count, each in zip((new, learn, review), self.seconds))
        return max(1, round(seconds / 60))


@dataclass
class Today:
    """What the home screen shows above and below the decks."""

    totals: dict[int, int]
    pace: Pace
    end: int
    streak: int = field(init=False)

    def __post_init__(self) -> None:
        self.streak = streak(self.totals)

    @staticmethod
    def read(col: Collection) -> Today:
        return Today(answers_by_day(col), Pace.read(col), col.sched.day_cutoff)

    def day(self, offset: int) -> date:
        # The day began a day before it ends, whatever its hour.
        return (datetime.fromtimestamp(self.end - 86_400) + timedelta(days=offset)).date()


@dataclass
class Insights:
    retention: int | None
    cards_a_day: int | None
    mature: int
    last_studied: int | None
    streak: int

    @staticmethod
    def read(col: Collection, search: str) -> Insights:
        graphs = col._backend.graphs(search=search, days=YEAR)
        month = graphs.true_retention.month
        passed = month.young_passed + month.mature_passed
        total = passed + month.young_failed + month.mature_failed
        totals = {
            offset: it.learn + it.relearn + it.young + it.mature + it.filtered
            for offset, it in graphs.reviews.count.items()
        }
        answers = sum(totals.get(offset, 0) for offset in range(-29, 1))
        counts = graphs.card_counts
        return Insights(
            retention=round(passed / total * 100) if total else None,
            cards_a_day=round(answers / 30) if answers else None,
            mature=counts.excluding_inactive.mature or counts.including_inactive.mature,
            last_studied=max((offset for offset, count in totals.items() if offset <= 0 and count), default=None),
            streak=streak(totals),
        )


@dataclass
class Finish:
    """How long it takes until every card of a deck was learned."""

    new_cards: int
    suspended: int
    limit: int
    started_today: int
    # For one to seven days of study a week: the days it takes and the seconds.
    plans: list[dict[str, float]]
    usual_days: int | None
    is_settled: bool
    end: int

    @staticmethod
    def read(col: Collection, deck: DeckId, search: str) -> Finish | None:
        def count(rest: str) -> int:
            return len(col.find_cards(f"{search} {rest}"))

        if col.decks.is_filtered(deck) or not (new_cards := count("is:new -is:suspended")):
            return None
        started = count("introduced:1 -is:new")
        options = col.decks.get_deck_configs_for_update(deck)
        limits = options.current_deck.limits
        if limits.HasField("new"):
            limit = limits.new
        else:
            presets = {it.config.id: it.config.config for it in options.all_config}
            limit = presets[options.current_deck.config_id].new_per_day
        found = engine.call(
            col, engine.FINISH_DECK, deck=deck, newCards=new_cards, startedToday=started, limit=limit
        )
        assert found
        return Finish(
            new_cards=new_cards,
            suspended=count("is:new is:suspended"),
            limit=limit,
            started_today=started,
            plans=found["plans"],
            usual_days=found["usualDays"],
            is_settled=found["settled"],
            end=col.sched.day_cutoff,
        )

    def done_by(self, days_a_week: int) -> date | None:
        if not self.limit:
            return None
        start = datetime.fromtimestamp(self.end - 86_400)
        return (start + timedelta(days=self.plans[days_a_week - 1]["days"] - 1)).date()

    def minutes(self, days_a_week: int) -> float:
        return self.plans[days_a_week - 1]["seconds"] / 60

    def minutes_a_day(self, days_a_week: int) -> float | None:
        # Seven days a week leave out no day.
        return self.minutes(days_a_week) / self.plans[6]["days"] if self.limit else None


def duration(minutes: float) -> str:
    hours, rest = divmod(max(1, round(minutes)), 60)
    return " ".join(part for part in (f"{hours:,}h" if hours else "", f"{rest}m" if rest else "") if part)


def rounded(minutes: float) -> str:
    """An estimate over many days does not know the minute."""
    if minutes < 10:
        return duration(minutes)
    step = 5 if minutes < 120 else 60
    return duration(round(minutes / step) * step)


def day_name(day: date) -> str:
    return f"{day:%b} {day.day}, {day.year}"


def number(value: int) -> str:
    return f"{value:,}"


def plural(count: int, one: str, many: str) -> str:
    return f"{number(count)} {one if count == 1 else many}"


def row(label: str, value: str, tone: str = "", detail: str = "") -> str:
    """One line of a card. The label and value are plain text."""
    more = f"<small>{html.escape(detail)}</small>" if detail else ""
    return (
        f'<div class="rv-row"><span>{html.escape(label)}{more}</span>'
        f'<b class="{tone}">{html.escape(value)}</b></div>'
    )
