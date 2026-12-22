"""Moves progress through real deck files, both of the kind Anki writes today
and of the older kind."""

import shutil
import time

import pytest
from anki.collection import Collection, ExportAnkiPackageOptions
from anki.import_export_pb2 import ImportAnkiPackageOptions, ImportAnkiPackageRequest
from test_merge import add, card, reviews, schedule, study

from deckfile import deck_file_progress


class Devices:
    """A Mac and a phone with the same two cards."""

    def __init__(self, folder):
        self.folder = folder
        self.mac = Collection(str(folder / "mac.anki2"))
        self.alpha, self.beta = add(self.mac, "alpha"), add(self.mac, "beta")
        self.mac.close(downgrade=False)
        shutil.copy(folder / "mac.anki2", folder / "phone.anki2")
        self.mac = Collection(str(folder / "mac.anki2"))
        self.phone = Collection(str(folder / "phone.anki2"))
        (folder / "phone.media").mkdir(exist_ok=True)

    def export(self, legacy=False, scheduling=True):
        path = str(self.folder / "deck.apkg")
        self.phone.export_anki_package(
            out_path=path,
            options=ExportAnkiPackageOptions(with_scheduling=scheduling, with_media=True, legacy=legacy),
            limit=None,
        )
        return path


@pytest.fixture
def devices(tmp_path):
    d = Devices(tmp_path)
    yield d
    d.mac.close(downgrade=False)
    d.phone.close(downgrade=False)


@pytest.mark.parametrize("legacy", [False, True])
def test_progress_for_cards_that_are_here_already_comes_along(devices, legacy):
    d = devices
    study(d.mac, d.beta)
    study(d.phone, d.alpha)
    studied, mine = schedule(card(d.phone, d.alpha)), schedule(card(d.mac, d.beta))
    picture = d.phone.media.write_data("picture.jpg", b"picture")
    note = d.phone.get_note(d.beta)
    note["Back"] = f'<img src="{picture}">'
    d.phone.update_note(note)
    path = d.export(legacy)

    assert deck_file_progress(d.mac, path, False) == 1
    assert (reviews(d.mac), card(d.mac, d.alpha).type) == (1, 0), "counting changes nothing"

    assert deck_file_progress(d.mac, path, True) == 1
    assert (schedule(card(d.mac, d.alpha)), schedule(card(d.mac, d.beta))) == (studied, mine)
    assert reviews(d.mac) == 2
    assert deck_file_progress(d.mac, path, False) == 0, "nothing is left to bring over"

    d.mac.import_anki_package(
        ImportAnkiPackageRequest(package_path=path, options=ImportAnkiPackageOptions(with_scheduling=True))
    )
    assert (schedule(card(d.mac, d.alpha)), reviews(d.mac)) == (studied, 2), "Anki's own import leaves it alone"
    assert d.mac.fix_integrity()[1]


def test_a_file_without_progress_resets_nothing(devices):
    study(devices.mac, devices.alpha)
    study(devices.phone, devices.alpha)
    assert deck_file_progress(devices.mac, devices.export(scheduling=False), True) == 0
    assert card(devices.mac, devices.alpha).type == 2


def test_an_older_file_does_not_undo_newer_answers(devices):
    study(devices.phone, devices.alpha, ease=1)
    path = devices.export()
    time.sleep(0.01)
    study(devices.mac, devices.alpha, ease=4)
    mine = schedule(card(devices.mac, devices.alpha))
    assert deck_file_progress(devices.mac, path, True) == 1
    assert (schedule(card(devices.mac, devices.alpha)), reviews(devices.mac)) == (mine, 2)


def test_todays_limits_count_the_cards_studied_on_the_other_side(devices):
    d = devices
    study(d.mac, d.beta)
    study(d.phone, d.alpha, ease=1)
    study(d.phone, d.alpha)
    path = d.export()
    for _ in range(2):
        deck_file_progress(d.mac, path, True)
        assert d.mac._backend.counts_for_deck_today(1).new == 2


def test_a_learning_card_keeps_its_step_and_a_new_one_its_place(devices):
    d = devices
    place = card(d.mac, d.beta).due
    study(d.phone, d.alpha, ease=1)
    # The phone's collection is ten days older, so its days count from earlier.
    d.phone.db.execute("update col set crt = crt - 864000")
    assert deck_file_progress(d.mac, d.export(), True) == 1
    assert schedule(card(d.mac, d.alpha)) == schedule(card(d.phone, d.alpha))
    assert card(d.mac, d.beta).due == place


@pytest.mark.parametrize("side", ["mac", "phone"])
def test_a_card_suspended_last_stays_suspended_with_the_new_schedule(devices, side):
    d = devices
    study(d.phone, d.alpha)
    studied = schedule(card(d.phone, d.alpha))
    col = getattr(d, side)
    col.sched.suspend_cards([card(col, d.alpha).id])
    col.db.execute("update cards set mod = mod + 60 where nid = ?", d.alpha)
    deck_file_progress(d.mac, d.export(), True)
    kind, queue, *rest = schedule(card(d.mac, d.alpha))
    assert (kind, queue, *rest) == (studied[0], -1, *studied[2:])


def test_a_broken_file_changes_nothing(devices, tmp_path):
    bad = tmp_path / "bad.apkg"
    bad.write_bytes(b"not a deck")
    with pytest.raises(Exception):
        deck_file_progress(devices.mac, str(bad), True)
    assert deck_file_progress(devices.mac, devices.export(), False) == 0
