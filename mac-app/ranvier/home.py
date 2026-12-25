"""The first screen: what is due, the decks in their colors, and the year."""

from __future__ import annotations

import html
from typing import Any

import aqt
from anki.decks import DeckId, DeckTreeNode
from aqt import gui_hooks
from aqt.deckbrowser import DeckBrowser, RenderDeckNodeContext
from aqt.operations.deck import set_current_deck
from aqt.ranvier import look
from aqt.ranvier.study import Today, color_indexes, duration, load, number, plural, waiting
from aqt.ranvier.wrap import replace
from aqt.utils import tr

# Shows a calendar of its own in the same place.
REVIEW_HEATMAP = "1771074083"

_today: Today | None = None
_colors: dict[int, int] = {}


def install() -> None:
    DeckBrowser._body = """
<main class="rv-page">
%(stats)s
<h2 class="rv-heading">Decks</h2>
<table class="rv-decks" cellspacing=0 cellpadding=0>
%(tree)s
</table>
<div id="rv-activity"></div>
<p class="rv-foot"><a href=# onclick="return pycmd('ranvier:duel')">FSRS or RWKV</a></p>
</main>
"""
    DeckBrowser._renderStats = _hero  # type: ignore[method-assign]
    DeckBrowser._renderDeckTree = _decks  # type: ignore[method-assign]
    DeckBrowser._render_deck_node = _deck  # type: ignore[method-assign]
    gui_hooks.deck_browser_did_render.append(lambda _browser: _show_activity())
    gui_hooks.profile_will_close.append(_forget)

    @replace(DeckBrowser, "refresh")
    def refresh(original: Any, browser: DeckBrowser) -> None:
        original(browser)
        # The decks need not wait for the history.
        load(Today.read, _keep)


def _forget() -> None:
    global _today
    _today = None


def _keep(today: Today) -> None:
    global _today
    _today = today
    mw = aqt.mw
    if mw.state == "deckBrowser" and hasattr(mw.deckBrowser, "_render_data"):
        mw.web.eval(
            "{const hero = document.getElementById('rv-hero');"
            f"if (hero) hero.outerHTML = {look.script(_hero(mw.deckBrowser))};}}"
        )
        _show_activity()


# The green card
##########################################################################


def _hero(browser: DeckBrowser) -> str:
    tree = browser._render_data.tree
    new, learn, review = (
        sum(getattr(node, name) for node in tree.children) for name in ("new_count", "learn_count", "review_count")
    )
    due = new + learn + review
    streak = time = bars = ""
    if _today:
        if due:
            time = f'<p class="rv-strong">{look.icon("clock")}about {duration(_today.pace.minutes(new, learn, review))}</p>'
        if _today.streak:
            streak = f'<span class="rv-pill" title="Days in a row">{look.icon("flame")}{number(_today.streak)}</span>'
        bars = _bars([_today.totals.get(offset, 0) for offset in range(-13, 1)])
    return f"""
<section id="rv-hero" class="rv-card rv-filled" style="--fill:var(--rv-banner)">
<header><div><p>Due today</p><h1>{number(due)}</h1>
<p>{"card" if due == 1 else "cards"} across {plural(len(tree.children), "deck", "decks")}</p>{time}</div>{streak}</header>
<div class="rv-bars" title="Your last 14 days">{bars}</div>
<button class="rv-study" onclick="pycmd('ranvier:study')" {"" if due else "disabled"}>Start today's review</button>
<p id="studiedToday"><span>{browser._render_data.studied_today}</span></p>
</section>"""


def _bars(values: list[int]) -> str:
    most = max(values) or 1
    return "".join(
        f'<i class="{"" if value else "none"}" style="height:{max(4, 28 * value / most) if value else 2:.0f}px"></i>'
        for value in values
    )


def study(browser: DeckBrowser) -> None:
    """Straight to the cards of the first deck that has some."""
    deck = next((node for node in browser._render_data.tree.children if waiting(node)), None)
    if not deck:
        return
    mw = browser.mw

    def review(_: Any) -> None:
        mw.col.startTimebox()
        mw.moveToState("review")

    set_current_deck(parent=mw, deck_id=DeckId(deck.deck_id)).success(review).run_in_background(initiator=browser)


# The decks
##########################################################################


def _decks(browser: DeckBrowser, tree: DeckTreeNode) -> str:
    global _colors
    _colors = color_indexes(browser._render_data.tree)
    context = RenderDeckNodeContext(current_deck_id=browser._render_data.current_deck_id)
    return browser._topLevelDragRow() + "".join(browser._render_deck_node(node, context) for node in tree.children)


def _deck(browser: DeckBrowser, node: DeckTreeNode, context: RenderDeckNodeContext) -> str:
    """A row with the ids, classes and commands of Anki's own, on which dragging
    a deck and add-ons rely."""
    did, total = node.deck_id, waiting(node)
    is_top = node.level == 1
    classes = ["deck"] + ["current"] * (did == context.current_deck_id) + ["rv-top"] * is_top
    color = look.deck_color(_colors.get(did, 0))
    parts = [
        f'<span class="{name}-count">{number(count)} {label}</span>'
        for name, count, label in (
            ("new", node.new_count, "new"),
            ("learn", node.learn_count, "learning"),
            ("review", node.review_count, "to review"),
        )
        if count
    ]
    details = " · ".join((["Filtered deck"] if node.filtered else []) + (parts or ["Up to date"]))
    if node.children:
        fold = (
            f'<a class="collapse {"" if node.collapsed else "open"}" href=# title="Subdecks" '
            f"onclick=\"return pycmd('collapse:{did}')\">{look.CHEVRON}</a>"
        )
    else:
        fold = '<span class="collapse"></span>'
    row = f"""
<tr class="{" ".join(classes)}" id="{did}" style="--fill:{color};--level:{node.level - 1}"
 onclick="if (event.shiftKey) return pycmd('select:{did}'); if (!event.target.closest('a')) return pycmd('open:{did}')">
<td>{fold}</td>
<td class="decktd"><a class="deck {"filtered" if node.filtered else ""}" href=# onclick="return pycmd('open:{did}')">{html.escape(node.name)}</a>
<small>{details}</small></td>
<td class="rv-total">{number(total) if total else look.CHECK}</td>
<td class="opts"><a onclick="return pycmd('opts:{did}');" title="{html.escape(tr.actions_options())}">{look.GEAR}</a></td></tr>"""
    if not node.collapsed:
        row += "".join(browser._render_deck_node(child, context) for child in node.children)
    return row


# The year
##########################################################################


def _show_activity() -> None:
    mw = aqt.mw
    addons = mw.addonManager
    has_other = REVIEW_HEATMAP in addons.allAddons() and addons.isEnabled(REVIEW_HEATMAP)
    if not _today or mw.state != "deckBrowser" or has_other:
        return
    mw.web.eval(
        "{const place = document.getElementById('rv-activity');"
        f"if (place) place.innerHTML = {look.script(_activity(_today))};}}"
    )


def _activity(today: Today) -> str:
    size, gap = 11, 3
    step = size + gap
    # Weeks are columns that begin on Sunday.
    last = (today.day(0).weekday() + 1) % 7
    first = -(52 * 7 + last)
    most = max(today.totals.values(), default=0) or 1
    squares, months, month = [], [], None
    for offset in range(first, 1):
        day, count = today.day(offset), today.totals.get(offset, 0)
        column, line = divmod(offset - first, 7)
        # Not in the first weeks, where two names would touch.
        if line == 0 and day.month != month:
            if month is not None:
                months.append(f'<text x="{column * step}" y="9">{day:%b}</text>')
            month = day.month
        level = min(4, count * 5 // most) + 1 if count else 0
        squares.append(
            f'<rect class="l{level}" x="{column * step}" y="{line * step + 16}" width="{size}" height="{size}" rx="3">'
            f"<title>{day:%a, %b} {day.day}: {plural(count, 'review', 'reviews')}</title></rect>"
        )
    total, days = sum(today.totals.values()), sum(1 for count in today.totals.values() if count)
    return f"""
<h2 class="rv-heading">Activity</h2>
<section class="rv-card rv-year">
<svg viewBox="0 0 {53 * step - gap} {7 * step + 13}">{"".join(months)}{"".join(squares)}</svg>
<footer><span>{plural(total, "review", "reviews")} on {plural(days, "day", "days")} in the last year</span>
<span class="rv-legend">Less <svg viewBox="0 0 {5 * step - gap} {size}" width="{5 * step}">{"".join(
        f'<rect class="l{level + 1}" x="{level * step}" y="0" width="{size}" height="{size}" rx="3"/>' for level in range(5)
    )}</svg> More</span></footer>
</section>"""
