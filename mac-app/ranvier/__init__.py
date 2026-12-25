"""Ranvier for the Mac: Anki with the engine and the look of the phone app.

Anki's own files stay as they are, so that a new version of it can be taken as
it comes. Everything here replaces or wraps parts of it while it starts, before
any add-on is loaded.
"""

from __future__ import annotations

import os
import re
from typing import Any

NAME = "Ranvier"


def data_folder() -> str:
    """Never the folder of Anki, which may be open at the same time."""
    return os.path.expanduser(f"~/Library/Application Support/{NAME}")


def start() -> None:
    """Runs before the app exists."""
    import aqt
    from aqt.main import AnkiQt
    from aqt.profiles import ProfileManager
    from aqt.ranvier import look
    from aqt.ranvier.wrap import before, put, replace

    put(ProfileManager, "_default_base", staticmethod(data_folder))
    put(aqt.AnkiApp, "KEY", f"{NAME}-{aqt.AnkiApp.KEY}")
    look.apply()
    # Home, its bars and the cards are one site with the same rights. One process
    # for them instead of three takes about 100 MB less.
    flags = os.environ.get("QTWEBENGINE_CHROMIUM_FLAGS", "")
    os.environ["QTWEBENGINE_CHROMIUM_FLAGS"] = f"{flags} --process-per-site".strip()

    @before(aqt.AnkiApp, "__init__")
    def name_app(*_: Any) -> None:
        # Qt keeps its own files in a folder with this name.
        aqt.QCoreApplication.setApplicationName(NAME)

    @before(AnkiQt, "__init__")
    def install(*_: Any) -> None:
        # Not sooner: Anki has no language yet while it is imported.
        from aqt.ranvier import card, deck, duel, engine, home, latest, page, review, speed

        for part in (engine, latest, page, home, deck, review, card, duel, speed):
            part.install()

    @replace(AnkiQt, "setWindowTitle")
    def set_title(original: Any, mw: AnkiQt, title: str) -> None:
        original(mw, re.sub(r"\bAnki$", NAME, title))

    # An update of Anki would replace this app with it.
    put(AnkiQt, "setup_auto_update", lambda mw, _log: None)
    put(AnkiQt, "on_check_for_updates", _explain_updates)


def _explain_updates(mw: Any) -> None:
    from anki.utils import version_with_build
    from aqt.utils import showInfo

    showInfo(
        f"This {NAME} is built on Anki {version_with_build()}. It does not update itself: "
        "a new version of Anki comes with the next build of the app.",
        parent=mw,
    )
