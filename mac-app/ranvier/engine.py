"""RWKV on the open collection. The work itself is in `anki-bridge-rs/`, the
dates of the reviewer in `mac-app/rust`."""

from __future__ import annotations

import hashlib
import json
import os
from typing import Any

import aqt
from anki.collection import Collection
from aqt import gui_hooks
from aqt.ranvier import data_folder

SERVICE = 200
DUEL, STUDY_TIMES, START, CARD, FINISH_DECK = 5, 7, 8, 9, 11

# The network that the phone app downloads too. Its authors allow personal use
# and research, so it is not part of this app.
URL = (
    "https://raw.githubusercontent.com/JSchoreels/anki/"
    "fd2ec2dba48d927e0461f81840c0ed88fd881270/qt/aqt/rwkv_inference/sm118/weights.f32.bin"
)
SHA256 = "379168c80e8d546ebac892adda49e9a012b71c92b44cf8c9f94d4202f2530c3c"

_is_starting = False


def call(col: Collection, method: int, **request: Any) -> dict[str, Any] | None:
    """None where the engine has nothing to say."""
    output = col._backend._run_command(SERVICE, method, json.dumps(request).encode())
    return json.loads(output) if output else None


def weights_path() -> str:
    return os.path.join(data_folder(), "rwkv", f"{SHA256[:16]}.bin")


def weights() -> str:
    """Empty until the user downloads the network."""
    path = weights_path()
    return path if os.path.exists(path) else ""


def files(col: Collection) -> dict[str, str]:
    memory = os.path.join(os.path.dirname(col.path), "rwkv-memory.bin")
    return {"weights": weights(), "memory": memory}


def download() -> None:
    from anki.httpclient import HttpClient

    with HttpClient() as client:
        data = client.stream_content(client.get(URL))
    if hashlib.sha256(data).hexdigest() != SHA256:
        raise Exception("The download is not the network that Ranvier was tested with. Please try again later.")
    path = weights_path()
    os.makedirs(os.path.dirname(path), exist_ok=True)
    with open(f"{path}.part", "wb") as file:
        file.write(data)
    os.replace(f"{path}.part", path)


def remove(col: Collection) -> None:
    for path in files(col).values():
        if path and os.path.exists(path):
            os.remove(path)
    start(col)


def start(col: Collection) -> None:
    """Takes seconds once a day, else no time."""
    call(col, START, **files(col))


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


def install() -> None:
    gui_hooks.collection_did_load.append(start_in_background)
    gui_hooks.sync_did_finish.append(start_in_background)

    def on_state(state: str, _before: str) -> None:
        if state in ("deckBrowser", "overview", "review"):
            start_in_background()

    gui_hooks.state_did_change.append(on_state)
