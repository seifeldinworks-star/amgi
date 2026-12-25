"""Which engine knows the user's memory better, tested on their own past."""

from __future__ import annotations

from typing import Any

import aqt
from anki.collection import Collection
from aqt import gui_hooks
from aqt.operations import QueryOp
from aqt.qt import QAction, QDialog, Qt, QVBoxLayout, qconnect
from aqt.ranvier import deck, engine, home
from aqt.ranvier.study import number, plural, row
from aqt.utils import askUser, restoreGeom, saveGeom, showWarning
from aqt.webview import AnkiWebView

TITLE = "FSRS or RWKV"
VERDICTS = {
    "passed": ("RWKV wins", "RWKV predicts your memory better. It is tested again every day, and FSRS takes over if it falls behind."),
    "failed": ("FSRS wins", "FSRS predicts your memory at least as well."),
    "unclear": ("Too close to call", "There may be a difference, but it could still be luck. FSRS stays until it is clear."),
    "tooEarly": ("Too early to tell", "So far there are {answers} answers to predict on {days} days."),
}
RULES = (
    "At least 1,000 answers to predict, on 30 different days",
    "At least 0.3% less error than FSRS alone",
    "A gain too steady to be luck",
    "Still ahead on your newest answers",
)
ORIGIN = (
    "RWKV was made by the open-spaced-repetition community and trained on the reviews of many Anki users."
    " Its authors allow personal use and research."
)


def install() -> None:
    gui_hooks.webview_did_receive_js_message.append(_on_message)

    def add_to_menu() -> None:
        mw = aqt.mw
        action = QAction(TITLE, mw)
        qconnect(action.triggered, DuelDialog.open)
        mw.form.menuTools.addAction(action)

    gui_hooks.main_window_did_init.append(add_to_menu)


def _on_message(handled: tuple[bool, Any], message: str, context: Any) -> tuple[bool, Any]:
    """What the pages of this package ask for."""
    if not message.startswith("ranvier:"):
        return handled
    _, what, *rest = message.split(":")
    if what == "duel":
        DuelDialog.open()
    elif what == "study":
        home.study(aqt.mw.deckBrowser)
    elif what == "days":
        deck.choose_days(int(rest[0]))
    elif isinstance(context, DuelDialog):
        {"download": context.download, "remove": context.remove}[what]()
    return True, None


class DuelDialog(QDialog):
    _open: DuelDialog | None = None

    @classmethod
    def open(cls, *_: Any) -> None:
        if cls._open:
            cls._open.activateWindow()
            cls._open.raise_()
        else:
            cls._open = cls()

    def __init__(self) -> None:
        super().__init__(aqt.mw, Qt.WindowType.Window)
        self.mw = aqt.mw
        self.setWindowTitle(TITLE)
        self.web = AnkiWebView(parent=self)
        layout = QVBoxLayout(self)
        layout.setContentsMargins(0, 0, 0, 0)
        layout.addWidget(self.web)
        restoreGeom(self, "ranvierDuel", default_size=(640, 800))
        gui_hooks.profile_will_close.append(self.close)
        self.read()
        self.show()

    def closeEvent(self, event: Any) -> None:
        DuelDialog._open = None
        gui_hooks.profile_will_close.remove(self.close)
        saveGeom(self, "ranvierDuel")
        self.web.cleanup()
        super().closeEvent(event)

    def show_page(self, body: str) -> None:
        from aqt.ranvier import look

        self.web.set_bridge_command(lambda _message: None, self)
        head = f"<style>{look.css("base", "page")}</style>"
        self.web.stdHtml(f'<main class="rv-page">{body}</main>', head=head, context=self)

    def read(self) -> None:
        if not engine.weights():
            return self.show_page(explanation())
        self.show_page('<p class="rv-wait">Going through your reviews...</p>')

        def read(col: Collection) -> dict[str, Any] | None:
            return engine.call(col, engine.DUEL, **engine.files(col))

        self._run(read, lambda duel: self.show_page(result(duel)))

    def download(self) -> None:
        self.show_page('<p class="rv-wait">Downloading...</p>')
        self._run(lambda _col: engine.download(), lambda _: self.read())

    def remove(self) -> None:
        if askUser("FSRS will set all dates again. The dates your cards have already stay.", parent=self, title=TITLE):
            self._run(engine.remove, lambda _: self.read())

    def _run(self, work: Any, done: Any) -> None:
        def if_open(then: Any) -> Any:
            return lambda result: then(result) if DuelDialog._open is self else None

        def fail(error: Exception) -> None:
            showWarning(str(error), parent=self, title=TITLE)
            self.show_page(explanation())

        # In short steps on the collection, so reviewing can go on meanwhile.
        QueryOp(parent=self.mw, op=work, success=if_open(done)).without_collection().failure(
            if_open(fail)
        ).run_in_background()


# The page
##########################################################################


def _percent(share: float) -> str:
    return f"{share * 100:.1f}".removesuffix(".0") + "%"


def _section(title: str, body: str, note: str = "") -> str:
    more = f'<p class="rv-caption">{note}</p>' if note else ""
    return f'<h2 class="rv-heading">{title}</h2><section class="rv-card rv-rows">{body}</section>{more}'


def _rules(title: str, checks: list[bool] | None) -> str:
    marks = {None: ("", "•"), True: ("good", "✓"), False: ("bad", "✗")}
    lines = []
    for place, text in enumerate(RULES):
        tone, mark = marks[checks[place] if checks else None]
        lines.append(f'<div class="rv-row"><span>{text}</span><b class="{tone}">{mark}</b></div>')
    return _section(title, "".join(lines))


def explanation() -> str:
    return f"""
<p>FSRS sums up a card in a few numbers. RWKV is a small neural network that also remembers your other cards, your days and your breaks. This compares how well both would have predicted your past answers.</p>
<p>Where RWKV proves better, it takes over: it says what you know now and sets the next date of each card you answer. Remove it and FSRS does both again.</p>
<p class="rv-caption">The network comes from GitHub. Your reviews stay on this Mac.</p>
{_rules("What Counts as Passing", None)}
<button class="rv-study rv-accent" onclick="pycmd('ranvier:download')">Download RWKV (1.4 MB)</button>
<p class="rv-caption">{ORIGIN}</p>"""


def result(duel: dict[str, Any]) -> str:
    known, dates = duel["known"], duel["dates"]
    title, detail = VERDICTS[known["verdict"]]
    color = {"passed": "positive", "failed": "info"}.get(known["verdict"], "warning")
    detail = detail.format(answers=number(duel["predictions"]), days=duel["days"])
    parts = [
        f'<section class="rv-card rv-filled" style="--fill:var(--rv-fill-{color})"><h1 class="rv-name">{title}</h1><p>{detail}</p></section>'
    ]
    if known["verdict"] != "tooEarly":
        parts += [_jobs(duel), _promises(duel), _periods(known["periods"]), _coming_back(duel["comingBack"])]
    parts += [
        _rules("Knowing What You Remember", known["checks"]),
        _rules("Setting the Next Date", dates["checks"]),
        _section("Your Result", row("Answers predicted", number(duel["predictions"]))),
        """<button class="rv-study rv-danger" onclick="pycmd('ranvier:remove')">Remove RWKV</button>""",
        f'<p class="rv-caption">{ORIGIN}</p>',
    ]
    return "".join(parts)


def _jobs(duel: dict[str, Any]) -> str:
    def winner(contest: dict[str, Any]) -> str:
        return "RWKV" if contest["verdict"] == "passed" else "FSRS"

    def gain(contest: dict[str, Any]) -> str:
        share, low, high = (_percent(value) for value in contest["gain"])
        return row("Less error than FSRS alone", share, detail=f"Likely {low} to {high}")

    if duel["isFsrsOn"]:
        sets_dates = winner(duel["dates"])
        detail = (
            "Whenever you answer a card, in every deck and with its deck options. The dates your cards have already stay."
        )
    else:
        sets_dates = "Neither"
        detail = "FSRS is off in the deck options, so Anki's older rules set all dates."
    return _section(
        "Who Does What",
        row("Knows what you remember now", winner(duel["known"]), "good")
        + gain(duel["known"])
        + row("Sets the next date of a card", sets_dates, "good", detail)
        + gain(duel["dates"]),
    )


def _columns(groups: list[list[tuple[float, str, str]]], most: float) -> str:
    """Each group is columns of a value, its label and its color."""
    columns = "".join(
        "<div>"
        + "".join(
            f'<i style="height:{120 * abs(value) / most:.0f}px;background:var(--rv-fill-{color})"><b>{label}</b></i>'
            for value, label, color in group
        )
        + "</div>"
        for group in groups
    )
    return f'<div class="rv-columns">{columns}</div>'


def _promises(duel: dict[str, Any]) -> str:
    name, color = ("RWKV", "info") if duel["dates"]["verdict"] == "passed" else ("FSRS", "warning")
    promises = duel["promises"]
    # A handful of answers says more about luck.
    shown = [it for it in promises[name.lower()] if it["answers"] >= 20]
    if not shown:
        return ""

    def miss(kind: str) -> str:
        found = promises[kind]
        answers = sum(it["answers"] for it in found) or 1
        off = sum(it["answers"] * abs(it["promised"] - it["recalled"]) for it in found) / answers
        return f"{off * 100:.1f} points"

    chart = _columns(
        [
            [(it["promised"], f"{it['promised']:.0%}", color), (it["recalled"], f"{it['recalled']:.0%}", "positive")]
            for it in shown
        ],
        1.0,
    )
    legend = (
        f'<p class="rv-key"><i style="background:var(--rv-fill-{color})"></i>Promised'
        '<i style="background:var(--rv-fill-positive)"></i>You remembered</p>'
    )
    return _section(
        "Promise and Reality",
        chart + legend + row("RWKV is off by", miss("rwkv")) + row("FSRS is off by", miss("fsrs")),
        f"At each answer {name} says how likely you will know the card when it comes back. Your past answers show how"
        " often that came true, from the least likely cards to the most likely.",
    )


def _periods(periods: list[float]) -> str:
    if not periods:
        return ""
    most = max(abs(gain) for gain in periods) or 1
    chart = _columns([[(gain, _percent(gain), "positive" if gain > 0 else "danger")] for gain in periods], most)
    return _section(
        "Less Error Than FSRS",
        chart,
        f"Your past in {plural(len(periods), 'part', 'parts')}, the newest on the right. Green means that RWKV was"
        " closer to the truth.",
    )


def _coming_back(back: dict[str, Any]) -> str:
    if not back["answers"]:
        return ""
    bars = "".join(
        f'<div class="rv-bar"><span>{label}</span><i style="width:{back[key]:.0%};background:var(--rv-fill-{color})">'
        f"<b>{_percent(back[key])}</b></i></div>"
        for label, key, color in (
            ("You remembered", "recalled", "positive"),
            ("RWKV expected", "rwkv", "info"),
            ("FSRS expected", "fsrs", "warning"),
        )
    )
    return _section(
        "After a Break",
        bars,
        f"The {number(back['answers'])} answers of your first ten study days after a break of two weeks or more.",
    )
