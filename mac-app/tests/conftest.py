"""Collections that exist only for a test, and a network that knows nothing."""

from __future__ import annotations

import os
import struct
import tempfile
from collections.abc import Iterator
from itertools import count
from math import prod
from pathlib import Path

import pytest

# Before anything of Qt is loaded: neither the user's Anki nor their Ranvier may
# be touched, whatever a test does.
HOME = tempfile.mkdtemp(prefix="ranvier-test-")
os.environ.update(HOME=HOME, CFFIXED_USER_HOME=HOME, QT_QPA_PLATFORM="offscreen", ANKI_SINGLE_INSTANCE_KEY=HOME)
os.environ["QTWEBENGINE_CHROMIUM_FLAGS"] = "--disable-gpu"
os.environ.pop("ANKI_BASE", None)

import anki.lang  # noqa: E402
from anki.collection import Collection  # noqa: E402

anki.lang.set_lang("en_US")


def empty_weights() -> bytes:
    """The network with zeros. It always expects 75%."""
    tensors: list[tuple[str, tuple[int, ...]]] = []

    def add(name: str, *shape: int) -> None:
        tensors.append((name, shape))

    def linear(name: str, out: int, into: int, bias: bool = True) -> None:
        add(f"{name}.weight", out, into)
        if bias:
            add(f"{name}.bias", out)

    def norm(name: str, size: int) -> None:
        add(f"{name}.weight", size)
        add(f"{name}.bias", size)

    linear("features2card.0", 128, 92)
    norm("features2card.2", 128)
    linear("features2card.3", 64, 128)
    norm("prehead_norm", 64)
    linear("head_p.0", 128, 64)
    linear("p_linear", 4, 128)
    linear("head_w.0", 64, 64)
    norm("head_w.2", 64)
    linear("head_w.4", 128, 64)
    for name in ("gru_w", "gru_s", "gru_d"):
        add(f"{name}_weight", 3, 128)
        add(f"{name}_bias", 3)
    for stream, layers in enumerate((2, 4, 1, 3, 3)):
        for layer in range(layers):
            block = f"rwkv_modules.{stream}.blocks.{layer}"
            time, channel, first = f"{block}.time_mixer", f"{block}.channel_mixer", layer == 0
            norm(f"{time}.layer_norm", 64)
            norm(f"{time}.out_group_norm", 64)
            add(f"{time}.rkvdag_lerp", 8, 1, 1, 64)
            add(f"{time}.bonus", 1, 1, 4, 16)
            for name in ("W_r", "W_k", "W_v", "W_o"):
                linear(f"{time}.{name}", 64, 64, bias=False)
            for name in ("k_scale_linear", "v_scale_linear"):
                linear(f"{time}.{name}", 4, 64)
            linear(f"{time}.v_lora_simple.A", 1 if first else 2, 1 if first else 64, bias=False)
            linear(f"{time}.v_lora_simple.B_and_lamb", 1 if first else 64, 1 if first else 2)
            for name in ("a_lora_simple", "d_lora_mlp"):
                linear(f"{time}.{name}.A", 4, 64, bias=False)
                linear(f"{time}.{name}.B_and_lamb", 64, 4)
            linear(f"{time}.lora_A_g", 4, 64, bias=False)
            linear(f"{time}.lora_B_g", 64, 4, bias=False)
            size = 64 if (stream, layer) in ((0, 0), (1, 0), (1, 3), (2, 0)) else 1
            norm(f"{channel}.layer_norm", size)
            add(f"{channel}.lerp_k", 1, 1, size)
            for name in ("W_k", "W_v"):
                linear(f"{channel}.{name}", size, size, bias=False)
    file = bytearray(b"ARWKVWEIGHTS1" + struct.pack("<I", len(tensors)))
    for name, shape in tensors:
        file += struct.pack("<H", len(name)) + name.encode() + struct.pack("<B", len(shape))
        file += struct.pack(f"<{len(shape)}I", *shape)
        # How fast it forgets: hardly.
        file += struct.pack("<f", -3.8 if name == "gru_d_bias" else 0) * prod(shape)
    return bytes(file)


_filled = count()


def fill(path: Path) -> None:
    """Twenty cards that were forgotten after one day and never after ten, which
    FSRS cannot believe. So even the empty network is better. And a new card."""
    col = Collection(str(path))
    basic = col.models.by_name("Basic")
    assert basic
    for front in [f"card {number}" for number in range(1, 21)] + ["never seen"]:
        note = col.new_note(basic)
        note.fields[:2] = [front, "back"]
        col.add_note(note, 1)  # type: ignore[arg-type]
    new = col.find_cards("never")[0]
    end = col.sched.day_cutoff
    # A test may run while a day ends, so all of it is well inside the days.
    col.db.execute(
        """
        with recursive steps(step) as (select 0 union all select step + 1 from steps where step < 71),
            learned(id, place) as (select id, row_number() over (order by id) from cards where id != ?1)
        insert into revlog select
            (?2 - 43200 - 86400 * (420 - step / 2 * 11 - step % 2 - place % 7)) * 1000 + place + ?3,
            id, -1, iif(step % 2 = 1 and (place + step / 2) % 2 = 1, 1, 3), 10, 10, 2500, 900, step > 0
        from steps, learned
        """,
        new,
        end,
        # The engine tells two collections apart by the times of their answers.
        next(_filled) * 100,
    )
    col.db.execute(
        "update cards set type = 2, queue = 2, ivl = 100, due = 0, factor = 2500, reps = 72, mod = mod + 1,"
        """ data = '{"s":100.0,"d":5.0}' where id != ?""",
        new,
    )
    col.set_config("fsrs", True)
    col.close()


def add_network() -> None:
    """Where the app would download it to, in the folder of the tests."""
    from aqt.ranvier import engine

    path = Path(engine.network_path())
    assert path.is_relative_to(HOME)
    path.parent.mkdir(parents=True, exist_ok=True)
    path.write_bytes(empty_weights())


@pytest.fixture
def network() -> Iterator[None]:
    from aqt.ranvier import engine

    add_network()
    yield
    Path(engine.network_path()).unlink(missing_ok=True)


@pytest.fixture
def col(tmp_path: Path) -> Iterator[Collection]:
    path = tmp_path / "collection.anki2"
    fill(path)
    col = Collection(str(path))
    yield col
    col.close()
