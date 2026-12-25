"""The whole app, hidden, on a collection of its own."""

from __future__ import annotations

import os
import time
from collections.abc import Callable, Iterator
from typing import Any

import pytest
from conftest import HOME, empty_weights, fill


@pytest.fixture(scope="module")
def mw() -> Iterator[Any]:
    import aqt
    import aqt.ranvier
    from aqt.profiles import ProfileManager
    from aqt.ranvier import engine

    aqt.ranvier.start()
    base = ProfileManager.get_created_base_folder(None)
    assert str(base) == os.path.realpath(f"{HOME}/Library/Application Support/Ranvier")
    pm = ProfileManager(base)
    pm.setupMeta()
    pm.setLang("en_US")
    pm.create("Test")
    pm.openProfile("Test")
    pm.save()
    pm.db.close()
    (base / "Test").mkdir(exist_ok=True)
    fill(base / "Test" / "collection.anki2")
    os.makedirs(os.path.dirname(engine.weights_path()))
    with open(engine.weights_path(), "wb") as file:
        file.write(empty_weights())
    assert aqt._run(["anki", "-p", "Test"], exec=False)
    wait(lambda: aqt.mw.state == "deckBrowser")
    yield aqt.mw
    aqt.mw.unloadProfile(lambda: None)
    wait(lambda: aqt.mw.col is None)


def wait(is_true: Callable[[], Any], seconds: float = 20) -> Any:
    from aqt.qt import QCoreApplication

    end = time.monotonic() + seconds
    while time.monotonic() < end:
        QCoreApplication.processEvents()
        if found := is_true():
            return found
        time.sleep(0.01)
    raise AssertionError("it did not happen in time")


def ask(web: Any, script: str) -> Any:
    found: list[Any] = []
    web.page().runJavaScript(script, found.append)
    wait(lambda: found)
    return found[0]


def shows(web: Any, text: str) -> None:
    last = ""

    def is_there() -> bool:
        nonlocal last
        last = ask(web, "document.body ? document.body.innerText : ''") or ""
        # Anki puts invisible marks around numbers.
        last = last.replace("\u2068", "").replace("\u2069", "")
        return text in last

    try:
        wait(is_there, 10)
    except AssertionError:
        raise AssertionError(f"{text!r} is not on the page: {last}") from None


def go_home(mw: Any) -> None:
    """Anki mixes up two pages when the first is left before it is ready, which
    only a test is quick enough for."""
    mw.moveToState("deckBrowser")
    shows(mw.web, "Start today's review")
    wait(lambda: mw.web._domDone and not mw.web._pendingActions)


def test_it_goes_by_its_own_name(mw: Any) -> None:
    from aqt.qt import QCoreApplication

    assert mw.windowTitle() == "Test - Ranvier"
    assert QCoreApplication.applicationName() == "Ranvier"


def test_home_shows_what_waits_and_the_year(mw: Any) -> None:
    mw.moveToState("deckBrowser")
    shows(mw.web, "Due today")
    shows(mw.web, "about ")
    shows(mw.web, "in the last year")
    # What dragging a deck and add-ons look for.
    assert ask(mw.web, "document.querySelectorAll('tr.deck#\\\\31  a.deck').length") == 1
    assert ask(mw.web, "!!window.jQuery('tr.deck').draggable('instance')")


def test_deck_page_and_the_days_a_week(mw: Any) -> None:
    mw.moveToState("overview")
    shows(mw.web, "Finish This Deck")
    shows(mw.web, "Mature cards")
    ask(mw.web, "pycmd('ranvier:days:3')")
    wait(lambda: ask(mw.web, "document.querySelector('.rv-row select').value") == "3")


def test_a_review_with_dates_by_rwkv(mw: Any) -> None:
    from aqt.ranvier import engine

    go_home(mw)
    wait(lambda: not engine._is_starting)
    ask(mw.web, "document.querySelector('#rv-hero button').click()")
    wait(lambda: mw.state == "review" and mw.reviewer.state == "question")
    shows(mw.reviewer.bottom.web, "left")
    card = mw.reviewer.card.id
    mw.reviewer._showAnswer()
    shows(mw.reviewer.bottom.web, "2d")
    colors = "[...document.querySelectorAll('button[data-ease]')].map(it => getComputedStyle(it).backgroundColor)"
    assert len(set(ask(mw.reviewer.bottom.web, colors))) == 4
    mw.reviewer._answerCard(3)
    wait(lambda: mw.reviewer.card and mw.reviewer.card.id != card)
    assert mw.col.get_card(card).ivl == 2
    assert engine.call(mw.col, engine.CARD, weights=engine.weights(), card=card)["dateBy"] == "rwkv"


def test_custom_scheduling_is_left_alone(mw: Any) -> None:
    # A new card has no days to change.
    mw.col.sched.suspend_cards(mw.col.find_cards("is:new"))
    mw.col.set_config("cardStateCustomizer", "states.good.normal.review.scheduledDays = 44;")
    go_home(mw)
    mw.moveToState("review")
    wait(lambda: mw.reviewer.state == "question" and mw.reviewer._states_mutated)
    card = mw.reviewer.card.id
    mw.reviewer._showAnswer()
    wait(lambda: ask(mw.reviewer.bottom.web, "document.querySelectorAll('button[data-ease]').length"))
    mw.reviewer._answerCard(3)
    wait(lambda: mw.reviewer.card and mw.reviewer.card.id != card)
    assert mw.col.get_card(card).ivl == 44
    mw.col.remove_config("cardStateCustomizer")


def test_the_comparison(mw: Any) -> None:
    from aqt.ranvier.duel import DuelDialog

    DuelDialog.open()
    dialog = DuelDialog._open
    shows(dialog.web, "RWKV wins")
    shows(dialog.web, "Who Does What")
    dialog.close()
    assert DuelDialog._open is None


def test_card_info_has_both_engines(mw: Any) -> None:
    from aqt.browser.card_info import CardInfoDialog

    dialog = CardInfoDialog(None, mw, mw.col.get_card(mw.col.find_cards('"card 9"')[0]))
    shows(dialog.web, "Memory (RWKV)")
    shows(dialog.web, "Difficulty")
    dialog.close()


def test_it_never_asks_for_an_update_of_anki(mw: Any, monkeypatch: pytest.MonkeyPatch) -> None:
    import aqt.update

    monkeypatch.setattr(aqt.update, "check_for_update", lambda: pytest.fail("Anki would replace this app"))
    mw.setup_auto_update([])
