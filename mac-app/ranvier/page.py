"""What the pages of this package are made of: their words and cards, and what a
click on them does."""

from __future__ import annotations

import html
from collections.abc import Callable
from datetime import date
from typing import Any

from aqt import gui_hooks

_clicks: dict[str, tuple[type, Callable]] = {}


def install() -> None:
    gui_hooks.webview_did_receive_js_message.append(_on_message)


def on_click(name: str, owner: type) -> Callable:
    """The function that `pycmd('ranvier:name:value')` runs, with the owner of the
    page and the value, if there is one. A page of another owner, such as a card,
    cannot run it."""

    def add(function: Callable) -> Callable:
        _clicks[name] = owner, function
        return function

    return add


def _on_message(handled: tuple[bool, Any], message: str, context: Any) -> tuple[bool, Any]:
    if not message.startswith("ranvier:"):
        return handled
    _, name, *values = message.split(":")
    owner, function = _clicks.get(name, (None, None))
    if owner and isinstance(context, owner):
        function(context, *values)
    return True, None


# Cards
##########################################################################


def section(title: str, body: str, caption: str = "") -> str:
    more = f'<p class="rv-caption">{caption}</p>' if caption else ""
    return f'<h2 class="rv-heading">{title}</h2><section class="rv-card rv-rows">{body}</section>{more}'


def row(label: str, value: str, tone: str = "", detail: str = "") -> str:
    """One line of a card. The label and value are plain text."""
    more = f"<small>{html.escape(detail)}</small>" if detail else ""
    return (
        f'<div class="rv-row"><span>{html.escape(label)}{more}</span>'
        f'<b class="{tone}">{html.escape(value)}</b></div>'
    )


def notes(*texts: str) -> str:
    """Small print at the end of a card."""
    return f'<div class="rv-note">{"".join(f"<p>{text}</p>" for text in texts)}</div>'


# Words
##########################################################################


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
