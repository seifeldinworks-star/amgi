"""What RWKV knows about a card, in the card info of Anki."""

from __future__ import annotations

import re
from typing import Any

import aqt
from aqt import gui_hooks
from aqt.ranvier import engine, look
from aqt.ranvier.study import load, row
from aqt.webview import AnkiWebView

NOTES = {
    True: "The curve is what RWKV expected at your latest answer. Its retrievability is for today and counts everything"
    " you have studied since.",
    False: "RWKV starts with the first answer.",
}


def install() -> None:
    gui_hooks.webview_did_inject_style_into_page.append(_on_page)


def _on_page(web: AnkiWebView) -> None:
    page = re.match(r"/card-info/(\d+)", web.url().path())
    weights = engine.weights()
    if not page or not weights or not aqt.mw.col:
        return
    card = int(page[1])

    def show(found: dict[str, Any] | None) -> None:
        if found and not aqt.qt.sip.isdeleted(web):
            web.eval(f"document.body.insertAdjacentHTML('afterbegin', {look.script(section(found))});")

    load(lambda col: engine.call(col, engine.CARD, weights=weights, card=card), show)


def span(days: float) -> str:
    if days < 1:
        return f"{max(1, round(days * 24))} hours"
    if days < 60:
        return f"{days:.1f} days"
    return f"{days / 30.44:.1f} months" if days < 730 else f"{days / 365.25:.1f} years"


def section(found: dict[str, Any]) -> str:
    recall, curve, date_by = found["recall"], found["curve"], found["dateBy"]
    rows = [
        row("Retrievability", "-" if recall is None else f"{recall:.0%}", "good"),
        row("Stability", span(curve["lasts"]) if curve else "-", detail="Until the chance falls to 90%"),
        row("Date set by", {"rwkv": "RWKV", "fsrs": "FSRS"}.get(date_by, "-")),
    ]
    return (
        '<main class="rv-page"><h2 class="rv-heading">Memory (RWKV)</h2>'
        f'<section class="rv-card rv-rows">{"".join(rows)}{_curve(curve) if curve else ""}'
        f'<div class="rv-note"><p>{NOTES[bool(curve)]}</p></div></section></main>'
    )


def _curve(curve: dict[str, Any]) -> str:
    """The chance to remember it, from the latest answer on."""
    width, height, values = 600, 140, curve["recall"]
    steps = len(values) - 1

    def at(days: float, chance: float) -> str:
        return f"{days / curve['span'] * width:.1f},{(1 - chance) * height:.1f}"

    line = " ".join(at(curve["span"] * (step / steps) ** 2, value) for step, value in enumerate(values))
    now = min(curve["since"], curve["span"]) / curve["span"] * width
    return f"""
<div class="rv-curve"><svg viewBox="-4 -4 {width + 8} {height + 8}">
<line x1="0" x2="{width}" y1="{height * 0.1}" y2="{height * 0.1}" class="mark"/>
<line x1="{now:.1f}" x2="{now:.1f}" y1="0" y2="{height}" class="now"/>
<polyline points="{line}"/></svg>
<footer><span>Latest answer</span><span>Dashed: today, {span(curve["since"])} later</span><span>{span(curve["span"])}</span></footer></div>"""
