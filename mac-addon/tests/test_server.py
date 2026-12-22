"""Plays the phone against the real server, without Anki's window."""

import hashlib
import http.client
import json
import shutil
import socket
import sqlite3
import ssl
import sys
from pathlib import Path

import anki.lang
import pytest
import truststore
from anki.collection import Collection

sys.path.insert(0, str(Path(__file__).parents[1] / "amgi_sync"))
from merge import mark_copy, merge_phone  # noqa: E402
from server import CODE_TRIES, Phones, Refused, Server  # noqa: E402

anki.lang.set_lang("en")
CLIENT = ssl._create_unverified_context()


class Phone:
    def __init__(self, server):
        self.server, self.token, self.base = server, "", ""

    def post(self, path, body=b"", headers=None):
        connection = http.client.HTTPSConnection("127.0.0.1", self.server.port, context=CLIENT, timeout=20)
        try:
            connection.connect()
            self.fingerprint = hashlib.sha256(connection.sock.getpeercert(True)).hexdigest()
            connection.request("POST", path, body, headers or {})
            answer = connection.getresponse()
            return answer.status, answer.headers, answer.read()
        finally:
            connection.close()

    def pair(self, code, name="iPhone"):
        phones = self.server.phones
        proof = phones.proof(code.replace("-", ""), "phone", name)
        status, _, body = self.post("/v1/pair", json.dumps({"name": name, "proof": proof}))
        body = json.loads(body)
        if status == 200:
            self.token = body["token"]
            assert body["proof"] == phones.proof(code.replace("-", ""), "mac", self.token)
        return status, body

    def sync(self, data=b"", remember=True):
        headers = {"Authorization": f"Bearer {self.token}", "X-Amgi-Base": self.base}
        status, headers, body = self.post("/v1/sync", data, headers)
        if status != 200:
            return status, json.loads(body)
        if remember:
            self.base = headers["X-Amgi-Base"]
        return status, body


def add(path, *words):
    col = Collection(str(path))
    for word in words:
        note = col.new_note(col.models.by_name("Basic"))
        note["Front"] = word
        note.tags = [word]
        col.add_note(note, col.decks.id(f"Deck {word}"))
    col.close(downgrade=False)


def words(path):
    col = Collection(str(path))
    try:
        return {col.get_note(id).fields[0] for id in col.find_notes("")}
    finally:
        col.close(downgrade=False)


@pytest.fixture
def mac(tmp_path, monkeypatch):
    monkeypatch.setattr(ssl, "SSLContext", truststore.SSLContext)  # As Anki does at launch.
    path = tmp_path / "mac.anki2"
    add(path, "alpha", "Élan", "عين", "ßeta")

    def exchange(id, phone, base, out):
        col = Collection(str(path))
        try:
            if phone:
                merge_phone(col, phone, base, id)
            mark_copy(col, id)
        finally:
            col.close(downgrade=False)
        shutil.copyfile(path, out)

    server = Server(Phones(tmp_path / "state"), exchange)
    server.path = path
    yield server
    server.stop()


@pytest.fixture
def phone(mac):
    phone = Phone(mac)
    assert phone.pair(mac.phones.new_code())[0] == 200
    return phone


def test_both_sides_end_up_the_same(mac, phone, tmp_path):
    file = tmp_path / "phone.anki2"
    file.write_bytes(phone.sync()[1])
    for turn in range(3):
        add(file, f"phone{turn}")
        add(mac.path, f"mac{turn}")
        status, body = phone.sync(file.read_bytes())
        assert status == 200, body
        file.write_bytes(body)
        assert words(file) == words(mac.path)
    assert len(words(file)) == 10
    assert len(list(mac.phones.folder.glob("*/*.anki2"))) == 2


def test_lost_answer_is_repeated_safely(mac, phone, tmp_path):
    file = tmp_path / "phone.anki2"
    file.write_bytes(phone.sync()[1])
    add(file, "new")
    assert phone.sync(file.read_bytes(), remember=False)[0] == 200
    add(file, "newer")
    status, body = phone.sync(file.read_bytes())
    file.write_bytes(body)
    assert status == 200 and words(file) == words(mac.path) == {"alpha", "Élan", "عين", "ßeta", "new", "newer"}


def test_certificate_is_the_one_shown_and_stays(mac, phone):
    assert phone.fingerprint == mac.phones.fingerprint == Phones(mac.phones.folder).fingerprint


def test_a_silent_visitor_does_not_block_a_phone(mac):
    with socket.create_connection(("127.0.0.1", mac.port)):
        assert Phone(mac).pair(mac.phones.new_code())[0] == 200


def test_code_works_once(mac):
    code = mac.phones.new_code()
    assert Phone(mac).pair(code)[0] == 200
    assert Phone(mac).pair(code)[1]["reason"] == "no_code"


def test_code_expires(mac, monkeypatch):
    code = mac.phones.new_code()
    monkeypatch.setattr("server.time.monotonic", lambda: float("inf"))
    assert Phone(mac).pair(code)[1]["reason"] == "no_code"


def test_guessing_voids_the_code(mac):
    code = mac.phones.new_code()
    for _ in range(CODE_TRIES):
        assert Phone(mac).pair("A" * 16)[1]["reason"] == "wrong_code"
    assert Phone(mac).pair(code)[1]["reason"] == "no_code"


def test_secrets_are_private(mac, phone):
    folder = mac.phones.folder
    assert folder.stat().st_mode & 0o077 == 0
    for file in ("mac.pem", "phones.json"):
        assert (folder / file).stat().st_mode & 0o077 == 0
    assert phone.token not in (folder / "phones.json").read_text()


def test_unpaired_and_removed_phones_get_nothing(mac, phone):
    assert Phone(mac).sync()[1]["reason"] == "not_paired"
    phone.sync()
    [id] = mac.phones.all()
    mac.phones.remove(id)
    # Large, so the reason must survive an upload that is still running.
    assert phone.sync(b"x" * 30_000_000) == (401, {"reason": "not_paired", "message": "This phone is not paired with this Mac."})
    assert not list(mac.phones.folder.glob("*/*.anki2"))


@pytest.mark.parametrize("base", ["", "0" * 32, "../../mac"])
def test_unknown_copy_starts_over(mac, phone, base):
    phone.sync()
    phone.base = base
    assert phone.sync(b"x" * 30_000_000)[1]["reason"] == "start_over"


def test_damaged_upload_changes_nothing(mac, phone, tmp_path):
    good = phone.sync()[1]
    before = mac.path.read_bytes()
    trigger = tmp_path / "trigger.anki2"
    trigger.write_bytes(good)
    db = sqlite3.connect(trigger)
    db.execute("create trigger t after insert on revlog begin delete from cards; end")
    db.commit()
    db.close()
    middle = len(good) // 2
    for bad in (b"junk", good[:middle], good[:middle] + b"\xff" * 4096 + good[middle + 4096:], trigger.read_bytes()):
        assert phone.sync(bad)[1]["reason"] == "damaged"
    assert mac.path.read_bytes() == before
    assert phone.sync(good)[0] == 200


def test_reasons_and_failures_reach_the_phone(mac, phone):
    def refuse(*_):
        raise Refused("busy", "Anki is busy.")

    mac.exchange = refuse
    assert phone.sync() == (409, {"reason": "busy", "message": "Anki is busy."})
    mac.exchange = lambda *_: 1 / 0
    assert phone.sync()[1]["reason"] == "failed"
    assert phone.post("/v1/other")[0] == 404
    assert phone.post("/v1/pair", b"[]")[0] == 400


def test_one_sync_at_a_time(mac, phone):
    inner = []
    mac.exchange = lambda id, phone_file, base, out: (inner.append(phone.sync(remember=False)), out.write_bytes(b""))
    assert phone.sync()[0] == 200
    assert inner[0][1]["reason"] == "busy"
