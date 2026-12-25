"""The screen of one deck: what waits, how long until it is finished, and how
well it is remembered."""

from __future__ import annotations

import html
from typing import Any

import aqt
from anki.collection import Collection
from anki.decks import DeckId
from aqt import gui_hooks
from aqt.overview import Overview, OverviewContent
from aqt.ranvier import latest, look
from aqt.ranvier.page import day_name, duration, notes, number, on_click, plural, rounded, row, section
from aqt.ranvier.study import Finish, Insights, color_indexes
from aqt.ranvier.wrap import put, replace
from aqt.utils import tr
from aqt.webview import AnkiWebView, AnkiWebViewKind

DAYS_KEY = "ranvierStudyDays"
PAGE = """
<main class="rv-page">
%(table)s
<div class="rv-about">%(shareLink)s%(desc)s</div>
<div id="rv-more"></div>
</main>
"""


def install() -> None:
    put(Overview, "_body", PAGE)
    put(Overview, "_table", _table)
    gui_hooks.overview_did_refresh.append(lambda _overview: _read())
    gui_hooks.overview_will_render_content.append(_name)
    gui_hooks.webview_did_inject_style_into_page.append(_when_finished)

    @replace(Overview, "_desc")
    def describe(original: Any, overview: Overview, deck: dict[str, Any]) -> str:
        text = original(overview, deck)
        return "" if text == "<p>" else text


def _name(_overview: Overview, content: OverviewContent) -> None:
    content.deck = content.deck.replace("::", " › ")


# The card in the color of the deck
##########################################################################


def _table(overview: Overview) -> str:
    col = overview.mw.col
    counts = col.sched.counts()
    deck = col.decks.get_current_id()
    node = col.sched.deck_due_tree(deck)
    assert node
    buried = (node.new_count - counts[0], node.learn_count - counts[1], node.review_count - counts[2])
    *parents, name = col.decks.name(deck).split("::")
    path = f"<p>{html.escape(' › '.join(parents))}</p>" if parents else ""

    def count(label: str, kind: str, value: int, hidden: int) -> str:
        more = (
            f'<small class="bury-count" title="{html.escape(tr.studying_counts_differ())}">{hidden:+}</small>'
            if hidden
            else ""
        )
        return f'<div><p>{label}</p><b class="{kind}-count">{number(value)}</b>{more}</div>'

    return f"""
<section class="rv-card rv-filled" style="--fill:{_color(col, deck)}">
<header><div>{path}<h1 class="rv-name">{html.escape(name)}</h1><p id="rv-subtitle">&nbsp;</p></div></header>
<button id="study" class="rv-study" onclick="pycmd('study');return false;" autofocus>{html.escape(tr.studying_study_now())}</button>
</section>
<section class="rv-card rv-counts">
{count("New", "new", counts[0], buried[0])}
{count("Learning", "learn", counts[1], buried[1])}
{count("Review", "review", counts[2], buried[2])}
</section>"""


def _color(col: Collection, deck: DeckId) -> str:
    return look.deck_color(color_indexes(col.decks.deck_tree()).get(deck, 0))


# Below it, once it is read
##########################################################################


def _read() -> None:
    _show()
    latest.read_deck(_show)


def _when_finished(web: AnkiWebView) -> None:
    """Anki has a page of its own for a deck that is done for today."""
    mw = aqt.mw
    if web.kind == AnkiWebViewKind.MAIN and mw.state == "overview":
        web.eval(
            "if (!document.getElementById('rv-more')) document.body.insertAdjacentHTML('beforeend',"
            """ '<main class="rv-page"><div id="rv-more"></div></main>');"""
        )
        _show()


def _show() -> None:
    mw = aqt.mw
    found = latest.numbers.deck
    if mw.state != "overview" or not found or found.deck != mw.col.decks.get_current_id():
        return
    counts = mw.col.sched.counts()
    subtitle = _subtitle(found.insights)
    if sum(counts):
        subtitle = f"about {duration(found.pace.minutes(*counts))} · {subtitle}"
    page = (_finish(found.finish, counts) if found.finish else "") + _insights(found.insights)
    mw.web.eval(
        "{const more = document.getElementById('rv-more'), subtitle = document.getElementById('rv-subtitle');"
        f"if (more) more.innerHTML = {look.script(page)};"
        f"if (subtitle) subtitle.textContent = {look.script(subtitle)};}}"
    )


def _subtitle(insights: Insights) -> str:
    offset = insights.last_studied
    if offset is None:
        return "No reviews yet"
    last = {0: "today", -1: "yesterday"}.get(offset) or f"{-offset} days ago"
    run = f" · {plural(insights.streak, 'day', 'days')} in a row" if insights.streak else ""
    return f"Last studied {last}{run}"


def _insights(insights: Insights) -> str:
    rows = [
        row("Retention (30d)", "-" if insights.retention is None else f"{insights.retention}%", "good"),
        row("Avg cards/day", "-" if insights.cards_a_day is None else number(insights.cards_a_day)),
        row("Mature cards", number(insights.mature)),
    ]
    return section("Insights", "".join(rows))


# Finish this deck
##########################################################################


def _days_a_week(finish: Finish, deck: DeckId) -> int:
    """As many as the user studied lately, until they choose."""
    chosen = (aqt.mw.pm.profile or {}).get(DAYS_KEY, {}).get(deck)
    return chosen or finish.usual_days or 7


@on_click("days", Overview)
def _choose_days(_page: Any, value: str) -> None:
    mw, days = aqt.mw, int(value)
    if 1 <= days <= 7:
        mw.pm.profile.setdefault(DAYS_KEY, {})[mw.col.decks.get_current_id()] = days
        _show()


def _finish(finish: Finish, counts: Any) -> str:
    days = _days_a_week(finish, aqt.mw.col.decks.get_current_id())
    minutes, (low, high) = finish.minutes(days), finish.likely
    options = "".join(f"<option {'selected' if it == days else ''}>{it}</option>" for it in range(1, 8))
    rows = [
        row("Study time", f"about {rounded(minutes)}", "good"),
        row("Likely", f"{rounded(minutes * low)} to {rounded(minutes * high)}"),
        '<label class="rv-row"><span>Study days a week</span>'
        f"""<select onchange="pycmd('ranvier:days:' + this.value)">{options}</select></label>""",
    ]
    done_by, minutes_a_day = finish.done_by(days), finish.minutes_a_day(days)
    if done_by and minutes_a_day:
        rows.append(row("Done by", day_name(done_by)))
        rows.append(row("Time per study day", f"about {rounded(minutes_a_day)}"))
    rows.append(row("New cards left", number(finish.new_cards)))
    remarks = [
        "All study until your last new card, reviews included. It is counted from your own cards, answers and"
        " speed, without pauses, and every study day makes it more yours."
    ]
    if not finish.is_settled:
        remarks.append(
            "Ranvier is still learning your pace. In the first week of study, or after a long break, this changes the most."
        )
    if not done_by:
        remarks.append("This deck gives you no new cards. You can raise the limit in the deck options.")
    if counts[0] == 0 and counts[2] > 0 and finish.limit > finish.started_today:
        remarks.append(
            "The waiting reviews fill today's limit, so no new cards come. Until you catch up, the day moves back."
        )
    if finish.suspended:
        remarks.append(f"Suspended new cards, not counted: {number(finish.suspended)}")
    return section("Finish This Deck", "".join(rows) + notes(*remarks))
