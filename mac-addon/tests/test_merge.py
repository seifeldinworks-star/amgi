"""Runs the merge on throwaway collections with Anki's real engine.

uv run --python 3.13 --with anki==26.9.4 --with truststore --with pytest pytest mac-addon/tests
"""

import os
import shutil
import socket
import sqlite3
import subprocess
import sys
import time
from pathlib import Path

import anki.lang
import pytest
from anki.collection import Collection
from anki.sync_pb2 import SyncCollectionResponse

sys.path.insert(0, str(Path(__file__).parents[1] / "amgi_sync"))
from merge import MergeRefused, mark_copy, merge_phone  # noqa: E402

anki.lang.set_lang("en")  # Anki itself does this at launch.


class Pair:
    """A Mac and a phone that both start from one copy with four notes."""

    def __init__(self, folder):
        self.folder = folder
        self.mac = Collection(str(folder / "mac.anki2"))
        self.ids = {word: add(self.mac, word) for word in ("alpha", "beta", "gamma", "delta")}
        self.split()

    def split(self):
        mark_copy(self.mac, "id")
        self.mac.close(downgrade=False)
        for name in ("phone", "base"):
            shutil.copy(self.folder / "mac.anki2", self.folder / f"{name}.anki2")
        self.mac = Collection(str(self.folder / "mac.anki2"))
        self.phone = Collection(str(self.folder / "phone.anki2"))

    def merge(self):
        self.phone.close(downgrade=False)
        try:
            merge_phone(self.mac, self.folder / "phone.anki2", self.folder / "base.anki2", "id")
        finally:
            self.mac.close(downgrade=False)
            self.mac = Collection(str(self.folder / "mac.anki2"))
        problems, ok = self.mac.fix_integrity()
        assert ok, problems


def add(col, front, deck="Default"):
    note = col.new_note(col.models.by_name("Basic"))
    note["Front"], note["Back"] = front, f"{front} back"
    col.add_note(note, col.decks.id(deck))
    return note.id


def card(col, note):
    return col.get_note(note).cards()[0]


def study(col, note, ease=4):
    time.sleep(0.005)
    c = card(col, note)
    c.start_timer()
    col.sched.answerCard(c, ease)


def later(col, note):
    """Makes this side's change the newer one; `mod` counts whole seconds."""
    col.db.execute("update notes set mod = mod + 60 where id = ?", note)
    col.db.execute("update cards set mod = mod + 60 where nid = ?", note)


def schedule(c):
    return (c.type, c.queue, c.due, c.ivl, c.reps, c.lapses, c.memory_state, c.desired_retention)


@pytest.fixture
def pair(tmp_path):
    p = Pair(tmp_path)
    yield p
    p.mac.close(downgrade=False)


def reviews(col):
    return col.db.scalar("select count() from revlog")


def test_reviews_of_both_sides_survive(pair):
    study(pair.mac, pair.ids["alpha"])
    study(pair.phone, pair.ids["beta"])
    expected = [schedule(card(pair.mac, pair.ids["alpha"])), schedule(card(pair.phone, pair.ids["beta"]))]
    pair.merge()
    assert [schedule(card(pair.mac, pair.ids[w])) for w in ("alpha", "beta")] == expected
    assert reviews(pair.mac) == 2


@pytest.mark.parametrize("last", ["mac", "phone"])
def test_same_card_studied_on_both_keeps_the_last_answer(pair, last):
    order = [pair.phone, pair.mac] if last == "mac" else [pair.mac, pair.phone]
    study(order[0], pair.ids["alpha"], ease=1)
    study(order[1], pair.ids["alpha"], ease=4)
    expected = schedule(card(order[1], pair.ids["alpha"]))
    pair.merge()
    assert schedule(card(pair.mac, pair.ids["alpha"])) == expected
    assert reviews(pair.mac) == 2


def test_moving_a_card_on_the_mac_does_not_undo_a_phone_review(pair):
    study(pair.phone, pair.ids["alpha"])
    expected = schedule(card(pair.phone, pair.ids["alpha"]))
    deck = pair.mac.decks.id("Cardio")
    pair.mac.set_deck([card(pair.mac, pair.ids["alpha"]).id], deck)
    later(pair.mac, pair.ids["alpha"])
    pair.merge()
    merged = card(pair.mac, pair.ids["alpha"])
    assert (schedule(merged), merged.did) == (expected, deck)


def test_suspending_on_the_mac_survives_a_phone_review(pair):
    study(pair.phone, pair.ids["alpha"])
    pair.mac.sched.suspend_cards([card(pair.mac, pair.ids["alpha"]).id])
    pair.merge()
    merged = card(pair.mac, pair.ids["alpha"])
    assert (merged.queue, merged.reps) == (-1, 1)


def test_unsuspending_on_the_phone_arrives(pair):
    pair.phone.close(downgrade=False)
    pair.mac.sched.suspend_cards([card(pair.mac, pair.ids["alpha"]).id])
    pair.split()
    pair.phone.sched.unsuspend_cards([card(pair.phone, pair.ids["alpha"]).id])
    pair.merge()
    assert card(pair.mac, pair.ids["alpha"]).queue == 0


def test_edits_to_different_fields_and_tags_combine(pair):
    for col, field, tag in ((pair.mac, "Front", "mac"), (pair.phone, "Back", "phone")):
        note = col.get_note(pair.ids["alpha"])
        note[field] = f"edited on {tag}"
        note.tags = [tag]
        col.update_note(note)
    pair.merge()
    note = pair.mac.get_note(pair.ids["alpha"])
    assert note.fields == ["edited on mac", "edited on phone"]
    assert sorted(note.tags) == ["mac", "phone"]
    assert {"mac", "phone"} <= set(pair.mac.tags.all())
    assert pair.mac.find_notes('"Front:edited on mac"') == [note.id]


def test_the_newer_edit_of_one_field_wins_whole(pair):
    for col, text in ((pair.mac, "zebra"), (pair.phone, "apple")):
        note = col.get_note(pair.ids["alpha"])
        note["Front"] = text
        col.update_note(note)
    later(pair.phone, pair.ids["alpha"])
    pair.merge()
    assert pair.mac.get_note(pair.ids["alpha"])["Front"] == "apple"
    row = pair.mac.db.first("select sfld, csum from notes where id = ?", pair.ids["alpha"])
    pair.mac.after_note_updates([pair.ids["alpha"]], mark_modified=False)
    assert row == pair.mac.db.first("select sfld, csum from notes where id = ?", pair.ids["alpha"])


def test_new_notes_and_decks_arrive(pair):
    note = add(pair.phone, "epsilon", "Renal::Stones")
    study(pair.phone, note)
    pair.merge()
    assert pair.mac.decks.name(card(pair.mac, note).did) == "Renal::Stones"
    assert reviews(pair.mac) == 1


def test_the_same_new_deck_on_both_sides_becomes_one(pair):
    here, there = add(pair.mac, "epsilon", "Renal"), add(pair.phone, "zeta", "Renal")
    pair.merge()
    assert card(pair.mac, here).did == card(pair.mac, there).did
    assert [d.name for d in pair.mac.decks.all_names_and_ids()].count("Renal") == 1


def test_different_notes_with_one_id_both_stay(pair):
    here, there = add(pair.mac, "epsilon"), add(pair.phone, "zeta")
    for table, column in (("notes", "id"), ("cards", "nid")):
        pair.phone.db.execute(f"update {table} set {column} = ? where {column} = ?", here, there)
    pair.phone.db.execute("update cards set id = ? where nid = ?", card(pair.mac, here).id, here)
    study(pair.phone, here)
    pair.merge()
    assert [len(pair.mac.find_notes(word)) for word in ("Front:epsilon", "Front:zeta")] == [1, 1]
    assert card(pair.mac, pair.mac.find_notes("Front:zeta")[0]).reps == 1
    assert card(pair.mac, here).reps == 0


@pytest.mark.parametrize("studied", ["mac", "phone"])
def test_the_same_deck_imported_on_both_sides(pair, tmp_path, studied):
    from anki.collection import DeckIdLimit, ExportAnkiPackageOptions, ImportAnkiPackageOptions, ImportAnkiPackageRequest
    source = Collection(str(tmp_path / "shared.anki2"))
    add(source, "shared", "Shared")
    source.export_anki_package(out_path=str(tmp_path / "s.apkg"), options=ExportAnkiPackageOptions(), limit=DeckIdLimit(source.decks.id("Shared")))
    source.close(downgrade=False)
    for col in (pair.mac, pair.phone):
        col.import_anki_package(ImportAnkiPackageRequest(package_path=str(tmp_path / "s.apkg"), options=ImportAnkiPackageOptions()))
    side = getattr(pair, studied)
    study(side, side.find_notes("Front:shared")[0])
    pair.merge()
    (note,) = pair.mac.find_notes("Front:shared")
    assert len(pair.mac.get_note(note).cards()) == 1
    assert (card(pair.mac, note).reps, reviews(pair.mac)) == (1, 1)


def test_deleting_on_one_side_deletes(pair):
    pair.phone.remove_notes([pair.ids["alpha"]])
    pair.mac.remove_notes([pair.ids["beta"]])
    pair.merge()
    assert set(pair.mac.find_notes("")) == {pair.ids["gamma"], pair.ids["delta"]}


def test_work_beats_a_deletion_on_the_other_side(pair):
    pair.phone.remove_notes([pair.ids["alpha"]])
    study(pair.mac, pair.ids["alpha"])
    pair.mac.remove_notes([pair.ids["beta"]])
    study(pair.phone, pair.ids["beta"])
    pair.merge()
    assert card(pair.mac, pair.ids["alpha"]).reps == 1
    assert card(pair.mac, pair.ids["beta"]).reps == 1


@pytest.mark.parametrize("other_side", [study, lambda col, note: col.sched.suspend_cards([card(col, note).id])])
@pytest.mark.parametrize("deleted", ["mac", "phone"])
def test_a_card_studied_then_deleted_on_one_side(pair, deleted, other_side):
    pair.phone.close(downgrade=False)
    study(pair.mac, pair.ids["alpha"])
    pair.split()
    here, there = (pair.mac, pair.phone) if deleted == "mac" else (pair.phone, pair.mac)
    other_side(there, pair.ids["alpha"])
    time.sleep(1.1)  # The last review time counts whole seconds.
    study(here, pair.ids["alpha"])
    here.remove_notes([pair.ids["alpha"]])
    pair.merge()  # Runs Anki's database check.
    assert reviews(pair.mac) == (3 if other_side is study else 2)


def test_a_deck_deleted_on_the_phone_goes_when_empty(pair):
    pair.phone.close(downgrade=False)
    note = add(pair.mac, "epsilon", "Old")
    pair.split()
    pair.phone.decks.remove([pair.phone.decks.id("Old")])
    pair.merge()
    assert "Old" not in [d.name for d in pair.mac.decks.all_names_and_ids()]
    assert note not in pair.mac.find_notes("")


def test_a_subdeck_keeps_a_parent_when_the_other_side_renames_it(pair):
    pair.phone.close(downgrade=False)
    add(pair.mac, "epsilon", "A")
    pair.split()
    pair.mac.decks.rename(pair.mac.decks.id("A"), "P")
    note = add(pair.phone, "zeta", "A::B")
    pair.merge()
    assert pair.mac.decks.name(card(pair.mac, note).did) == "A::B"


def test_a_deck_deleted_and_made_again_takes_the_cards(pair):
    pair.phone.close(downgrade=False)
    note = add(pair.mac, "epsilon", "A")
    pair.split()
    pair.mac.decks.remove([pair.mac.decks.id("A")])
    deck = pair.mac.decks.id("A")
    study(pair.phone, note)
    pair.merge()
    assert (card(pair.mac, note).did, card(pair.mac, note).reps) == (deck, 1)


def test_deck_options_set_on_the_mac_survive_a_rename_on_the_phone(pair):
    pair.phone.close(downgrade=False)
    add(pair.mac, "epsilon", "A")
    pair.split()
    preset = pair.mac.decks.add_config("Exam")
    deck = pair.mac.decks.by_name("A")
    pair.mac.decks.set_config_id_for_deck_dict(deck, preset["id"])
    pair.phone.decks.rename(deck["id"], "B")
    pair.phone.db.execute("update decks set mtime_secs = mtime_secs + 60")
    pair.merge()
    assert (pair.mac.decks.name(deck["id"]), pair.mac.decks.get(deck["id"])["conf"]) == ("B", preset["id"])


def test_todays_limits_count_both_devices(pair):
    study(pair.mac, pair.ids["alpha"])
    study(pair.phone, pair.ids["beta"])
    study(pair.phone, pair.ids["gamma"])
    pair.merge()
    assert pair.mac.decks.get(1)["newToday"][1] == 3


def test_a_filtered_deck_on_the_phone_does_not_lose_its_cards(pair):
    study(pair.mac, pair.ids["beta"])
    deck = pair.phone.sched.get_or_create_filtered_deck(0)
    deck.name = "Cram"
    deck.config.search_terms[0].search = "alpha"
    pair.phone.sched.add_or_update_filtered_deck(deck)
    pair.merge()
    assert pair.mac.decks.name(card(pair.mac, pair.ids["alpha"]).did) == "Cram"


def test_a_note_type_changed_on_the_phone_stops_everything(pair):
    study(pair.phone, pair.ids["alpha"])
    kind = pair.phone.models.by_name("Basic")
    pair.phone.models.add_field(kind, pair.phone.models.new_field("Extra"))
    pair.phone.models.update_dict(kind)
    with pytest.raises(MergeRefused):
        pair.merge()
    assert reviews(pair.mac) == 0


def change_type(col, change):
    kind = col.models.by_name("Basic")
    change(col.models, kind)
    col.models.update_dict(kind)


def test_a_field_added_on_the_mac_while_the_phone_works(pair):
    def change(models, kind):
        models.add_field(kind, models.new_field("Extra"))
        models.reposition_field(kind, kind["flds"][2], 0)
    change_type(pair.mac, change)
    note = pair.phone.get_note(pair.ids["alpha"])
    note["Back"] = "edited"
    pair.phone.update_note(note)
    new = add(pair.phone, "epsilon")
    pair.merge()
    assert pair.mac.get_note(note.id).values() == ["", "alpha", "edited"]
    assert pair.mac.get_note(new).values() == ["", "epsilon", "epsilon back"]
    before = pair.mac.db.all("select id, sfld, csum from notes")
    pair.mac.after_note_updates(list(pair.mac.find_notes("")), mark_modified=False)
    assert pair.mac.db.all("select id, sfld, csum from notes") == before


def test_a_field_removed_and_renamed_on_the_mac(pair):
    def change(models, kind):
        models.rename_field(kind, kind["flds"][1], "Answer")
        models.add_field(kind, models.new_field("Extra"))
    change_type(pair.mac, change)
    note = pair.phone.get_note(pair.ids["alpha"])
    note["Back"] = "edited"
    pair.phone.update_note(note)
    pair.merge()
    assert pair.mac.get_note(note.id)["Answer"] == "edited"


def test_card_types_rearranged_on_the_mac(pair):
    pair.phone.close(downgrade=False)
    def two(models, kind):
        reverse = models.new_template("Reverse")
        reverse["qfmt"], reverse["afmt"] = "{{Back}}", "{{Front}}"
        models.add_template(kind, reverse)
    change_type(pair.mac, two)
    pair.split()
    change_type(pair.mac, lambda models, kind: models.remove_template(kind, kind["tmpls"][0]))
    note = add(pair.phone, "epsilon")
    reverse = pair.phone.get_note(pair.ids["alpha"]).cards()[1]
    reverse.start_timer()
    pair.phone.sched.answerCard(reverse, 4)
    pair.merge()
    assert [len(pair.mac.get_note(n).cards()) for n in (note, pair.ids["alpha"])] == [1, 1]
    merged = card(pair.mac, pair.ids["alpha"])
    assert (merged.id, merged.ord, merged.reps) == (reverse.id, 0, 1)


@pytest.mark.parametrize("work", [lambda col, ids: add(col, "epsilon"), lambda col, ids: study(col, ids["alpha"])])
def test_a_note_type_deleted_on_the_mac_while_the_phone_used_it(pair, work):
    kind = pair.mac.models.by_name("Basic")["id"]
    pair.mac.models.remove(kind)
    work(pair.phone, pair.ids)
    pair.merge()
    assert pair.mac.models.get(kind)
    assert len(pair.mac.find_notes("")) == 1


@pytest.mark.parametrize("change", [lambda col, note: add(col, "epsilon"), study])
def test_an_older_backup_on_the_mac_gets_the_work_back(pair, change):
    pair.phone.close(downgrade=False)
    pair.mac.close(downgrade=False)
    shutil.copy(pair.folder / "mac.anki2", pair.folder / "backup.anki2")
    pair.mac = Collection(str(pair.folder / "mac.anki2"))
    change(pair.mac, pair.ids["alpha"])
    pair.split()
    pair.mac.close(downgrade=False)
    shutil.copy(pair.folder / "backup.anki2", pair.folder / "mac.anki2")
    pair.mac = Collection(str(pair.folder / "mac.anki2"))
    expected = everything(pair.phone)
    pair.merge()
    assert everything(pair.mac) == expected


def everything(col):
    return {(id, *col.get_note(id).fields, *schedule(card(col, id)), len(col.card_stats_data(card(col, id).id).revlog))
            for id in col.find_notes("")}


@pytest.fixture
def strangers(tmp_path):
    """A Mac and a phone whose collections were made separately, ten days apart."""
    pair = object.__new__(Pair)
    pair.folder = tmp_path
    pair.mac, pair.phone = (Collection(str(tmp_path / f"{name}.anki2")) for name in ("mac", "phone"))
    crt = pair.phone.crt - 10 * 86400
    pair.phone.close(downgrade=False)
    db = sqlite3.connect(tmp_path / "phone.anki2")
    db.execute("update col set crt = ?", (crt,))
    db.commit()
    db.close()
    pair.phone = Collection(str(tmp_path / "phone.anki2"))
    pair.first = lambda: link(pair)
    yield pair
    pair.mac.close()


def link(pair):
    pair.phone.close(downgrade=False)
    merge_phone(pair.mac, pair.folder / "phone.anki2", None, "id")
    pair.mac.close(downgrade=False)
    pair.mac = Collection(str(pair.folder / "mac.anki2"))
    problems, ok = pair.mac.fix_integrity()
    assert ok, problems


def test_first_link_keeps_the_work_of_both(strangers):
    ours, theirs = add(strangers.mac, "mac", "Heart"), add(strangers.phone, "phone", "Heart")
    study(strangers.mac, ours)
    study(strangers.phone, theirs, 4)
    due = strangers.phone.sched.today - card(strangers.phone, theirs).due
    strangers.first()
    assert {strangers.mac.get_note(id).fields[0] for id in strangers.mac.find_notes("deck:Heart")} == {"mac", "phone"}
    assert reviews(strangers.mac) == 2
    assert strangers.mac.sched.today - card(strangers.mac, theirs).due == due


def test_first_link_of_an_empty_phone_adds_nothing(strangers):
    add(strangers.mac, "mac", "Heart")
    before = everything(strangers.mac), [d.name for d in strangers.mac.decks.all_names_and_ids()]
    types = [t.name for t in strangers.mac.models.all_names_and_ids()]
    strangers.first()
    assert (everything(strangers.mac), [d.name for d in strangers.mac.decks.all_names_and_ids()]) == before
    assert [t.name for t in strangers.mac.models.all_names_and_ids()] == types


def test_first_link_takes_the_newer_version_of_shared_cards(pair):
    study(pair.mac, pair.ids["alpha"])
    study(pair.phone, pair.ids["beta"])
    for col, word in ((pair.mac, "gamma"), (pair.phone, "delta")):
        time.sleep(1.1)
        note = col.get_note(pair.ids[word])
        note["Back"] = "newer"
        col.update_note(note)
    pair.phone.remove_notes([pair.ids["gamma"]])
    link(pair)
    assert card(pair.mac, pair.ids["alpha"]).reps == card(pair.mac, pair.ids["beta"]).reps == 1
    assert pair.mac.get_note(pair.ids["gamma"])["Back"] == pair.mac.get_note(pair.ids["delta"])["Back"] == "newer"


def test_preferences_go_both_ways(pair):
    pair.mac.set_config("ours", 1)
    pair.phone.set_config("theirs", 2)
    pair.phone.set_config("rollover", 7)
    pair.merge()
    assert [pair.mac.get_config(key) for key in ("ours", "theirs", "rollover")] == [1, 2, 7]


def test_first_link_keeps_the_preferences_of_the_mac(pair):
    pair.mac.set_config("rollover", 5)
    pair.phone.set_config("rollover", 7)
    pair.phone.set_config("theirs", 2)
    link(pair)
    assert [pair.mac.get_config(key) for key in ("theirs", "rollover")] == [2, 5]


def test_deleting_on_the_mac_before_a_full_upload_still_deletes(pair):
    pair.mac.remove_notes([pair.ids["beta"]])
    pair.mac.db.execute("delete from graves")  # As a full upload to AnkiWeb does.
    pair.merge()
    assert pair.ids["beta"] not in pair.mac.find_notes("")


def test_a_failure_halfway_changes_nothing(pair, monkeypatch):
    import merge
    study(pair.phone, pair.ids["alpha"])
    monkeypatch.setattr(merge, "_tidy_decks", lambda db: 1 / 0)
    with pytest.raises(ZeroDivisionError):
        pair.merge()
    assert (reviews(pair.mac), card(pair.mac, pair.ids["alpha"]).reps) == (0, 0)


def test_merging_again_adds_nothing(pair):
    study(pair.phone, pair.ids["alpha"])
    pair.merge()
    before = pair.mac.db.all("select * from cards")
    pair.phone = Collection(str(pair.folder / "phone.anki2"))
    pair.merge()
    assert reviews(pair.mac) == 1
    assert pair.mac.db.all("select * from cards") == before


def test_ankiweb_sees_ordinary_changes(pair, tmp_path):
    """Anki's own sync server stands in for AnkiWeb."""
    with socket.socket() as s:
        s.bind(("127.0.0.1", 0))
        port = s.getsockname()[1]
    env = os.environ | {"SYNC_USER1": "u:p", "SYNC_BASE": str(tmp_path / "server"), "SYNC_HOST": "127.0.0.1", "SYNC_PORT": str(port)}
    server = subprocess.Popen([sys.executable, "-m", "anki.syncserver"], env=env, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
    try:
        for _ in range(100):
            with socket.socket() as s:
                if s.connect_ex(("127.0.0.1", port)) == 0:
                    break
            time.sleep(0.1)
        url = f"http://127.0.0.1:{port}/"
        auth = pair.mac.sync_login("u", "p", url)
        auth.endpoint = url
        pair.mac.close_for_full_sync()
        pair.mac.full_upload_or_download(auth=auth, server_usn=None, upload=True)
        pair.mac.reopen(after_full_sync=True)
        pair.phone.close(downgrade=False)
        pair.split()

        study(pair.phone, pair.ids["alpha"])
        pair.phone.remove_notes([pair.ids["beta"]])
        added = add(pair.phone, "epsilon", "Renal")
        pair.merge()
        assert pair.mac.sync_collection(auth, False).required == SyncCollectionResponse.NO_CHANGES
        assert pair.mac.db.scalar("select count() from cards where usn = -1") == 0

        other = Collection(str(tmp_path / "other.anki2"))
        other.close_for_full_sync()
        other.full_upload_or_download(auth=auth, server_usn=None, upload=False)
        other.reopen(after_full_sync=True)
        assert schedule(card(other, pair.ids["alpha"])) == schedule(card(pair.mac, pair.ids["alpha"]))
        assert set(other.find_notes("")) == {pair.ids[w] for w in ("alpha", "gamma", "delta")} | {added}
        assert reviews(other) == 1
        other.close(downgrade=False)
    finally:
        server.kill()
        server.wait()
