"""What the screens say about the user's studying: the same numbers, by the
same rules, as on the phone."""

from __future__ import annotations

from dataclasses import dataclass
from datetime import date, datetime, timedelta

from anki.collection import Collection, SearchNode
from anki.decks import DeckId, DeckTreeNode
from aqt.ranvier import engine

YEAR = 365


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

    @staticmethod
    def read(col: Collection) -> Pace:
        return Pace(engine.seconds_a_card(col))

    def minutes(self, new: int, learn: int, review: int) -> int:
        seconds = sum(count * each for count, each in zip((new, learn, review), self.seconds))
        return max(1, round(seconds / 60))


@dataclass
class Today:
    """What the home screen shows above and below the decks."""

    totals: dict[int, int]
    streak: int
    pace: Pace
    end: int

    @staticmethod
    def read(col: Collection) -> Today:
        totals = answers_by_day(col)
        return Today(totals, engine.streak(col, totals), Pace.read(col), col.sched.day_cutoff)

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
            streak=engine.streak(col, totals),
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
    # Where the time ends up as a rule, as shares of the estimate.
    likely: tuple[float, float]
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
        found = engine.finish(col, deck, new_cards, started, limit)
        return Finish(
            new_cards=new_cards,
            suspended=count("is:new is:suspended"),
            limit=limit,
            started_today=started,
            plans=found["plans"],
            usual_days=found["usualDays"],
            likely=tuple(found["likely"]),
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


@dataclass
class DeckNumbers:
    """What the screen of a deck shows below its counts."""

    deck: DeckId
    pace: Pace
    finish: Finish | None
    insights: Insights

    @staticmethod
    def read(col: Collection) -> DeckNumbers:
        deck = col.decks.get_current_id()
        search = col.build_search_string(SearchNode(deck=col.decks.name(deck)))
        return DeckNumbers(deck, Pace.read(col), Finish.read(col, deck, search), Insights.read(col, search))
