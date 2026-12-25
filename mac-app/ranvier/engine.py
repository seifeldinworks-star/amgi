"""What the phone's engine answers about the open collection. The work itself is
in `anki-bridge-rs/`, the dates of the reviewer in `mac-app/rust`."""

from __future__ import annotations

import hashlib
import json
import os
from typing import Any

import aqt
from anki.collection import Collection
from anki.decks import DeckId
from anki.scheduler_pb2 import SchedulingStates
from aqt import gui_hooks
from aqt.ranvier import data_folder

# The network that the phone app downloads too. Its authors allow personal use
# and research, so it is not part of this app.
URL = (
    "https://raw.githubusercontent.com/JSchoreels/anki/"
    "fd2ec2dba48d927e0461f81840c0ed88fd881270/qt/aqt/rwkv_inference/sm118/weights.f32.bin"
)
SHA256 = "379168c80e8d546ebac892adda49e9a012b71c92b44cf8c9f94d4202f2530c3c"

# As in `anki-bridge-rs/src/aux.rs`.
_SERVICE = 200
_DUEL, _BUTTONS, _STUDY_TIMES, _START, _CARD, _FINISH_DECK, _STREAK = 5, 6, 7, 8, 9, 11, 12

_is_starting = False


# Its answers
##########################################################################


def buttons(col: Collection, card: int, shown: SchedulingStates, taken: int) -> SchedulingStates | None:
    """What the answer buttons do, now that it is known how many milliseconds the
    answer took. None if they stay as shown: FSRS sets the dates, or something
    else changed them, such as custom scheduling code or an add-on."""
    output = _run(col, _BUTTONS, card=card, taken=taken, shown=list(shown.SerializeToString()))
    return SchedulingStates.FromString(output) if output else None


def card(col: Collection, card: int) -> dict[str, Any] | None:
    """What RWKV knows about a card. None without the network."""
    return _ask(col, _CARD, weights=_weights(), card=card) if has_network() else None


def duel(col: Collection) -> dict[str, Any]:
    """RWKV against FSRS on the past answers. Needs the network."""
    found = _ask(col, _DUEL, **_files(col))
    assert found
    return found


def seconds_a_card(col: Collection) -> list[float]:
    """For a new, a learning and a review card."""
    found = _ask(col, _STUDY_TIMES)
    assert found
    return found["cards"]


def finish(col: Collection, deck: DeckId, new_cards: int, started_today: int, limit: int) -> dict[str, Any]:
    """How long the deck takes until its last new card is learned."""
    found = _ask(col, _FINISH_DECK, deck=deck, newCards=new_cards, startedToday=started_today, limit=limit)
    assert found
    return found


def streak(col: Collection, totals: dict[int, int]) -> int:
    """The days in a row, from the answers of each day; 0 is today, -1 yesterday."""
    found = _ask(col, _STREAK, totals=totals, freezes=True)
    assert found
    return found["days"]


def _ask(col: Collection, method: int, **request: Any) -> dict[str, Any] | None:
    """None where the engine has nothing to say."""
    output = _run(col, method, **request)
    return json.loads(output) if output else None


def _run(col: Collection, method: int, **request: Any) -> bytes:
    return col._backend._run_command(_SERVICE, method, json.dumps(request).encode())


# The network
##########################################################################


def network_path() -> str:
    return os.path.join(data_folder(), "rwkv", f"{SHA256[:16]}.bin")


def has_network() -> bool:
    """False until the user downloads it."""
    return os.path.exists(network_path())


def download() -> None:
    from anki.httpclient import HttpClient

    with HttpClient() as client:
        data = client.stream_content(client.get(URL))
    if hashlib.sha256(data).hexdigest() != SHA256:
        raise Exception("The download is not the network that Ranvier was tested with. Please try again later.")
    path = network_path()
    os.makedirs(os.path.dirname(path), exist_ok=True)
    with open(f"{path}.part", "wb") as file:
        file.write(data)
    os.replace(f"{path}.part", path)


def remove(col: Collection) -> None:
    for path in _files(col).values():
        if path and os.path.exists(path):
            os.remove(path)
    start(col)


def start(col: Collection) -> None:
    """Lets RWKV set the dates where it is better, and FSRS without the network.
    Takes seconds once a day, else no time."""
    _run(col, _START, **_files(col))


def start_in_background(*_: Any) -> None:
    """Nobody waits for it: until it is done, FSRS sets the dates."""
    global _is_starting
    mw = aqt.mw
    if _is_starting or not mw or not mw.col:
        return
    _is_starting = True
    col = mw.col

    def done(future: Any) -> None:
        global _is_starting
        _is_starting = False
        # The collection may have been closed on the way. The next screen
        # tries again.
        if error := future.exception():
            print("RWKV did not start:", error)

    # It reads the collection in short steps, so other work need not wait.
    mw.taskman.run_in_background(lambda: start(col), done, uses_collection=False)


def _weights() -> str:
    return network_path() if has_network() else ""


def _files(col: Collection) -> dict[str, str]:
    memory = os.path.join(os.path.dirname(col.path), "rwkv-memory.bin")
    return {"weights": _weights(), "memory": memory}


def install() -> None:
    gui_hooks.collection_did_load.append(start_in_background)
    gui_hooks.sync_did_finish.append(start_in_background)

    def on_state(state: str, _before: str) -> None:
        if state in ("deckBrowser", "overview", "review"):
            start_in_background()

    gui_hooks.state_did_change.append(on_state)
