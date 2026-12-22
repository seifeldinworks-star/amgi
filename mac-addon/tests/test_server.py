"""Plays the phone against the real server, without Anki's window."""

import hashlib
import http.client
import io
import json
import os
import shutil
import socket
import sqlite3
import ssl
import subprocess
import sys
import tempfile
import threading
from pathlib import Path

import anki.lang
import pytest
import truststore
from anki.collection import Collection

sys.path.insert(0, str(Path(__file__).parents[1] / "amgi_sync"))
from merge import mark_copy, merge_phone  # noqa: E402
from server import CODE_TRIES, Changes, Phones, Refused, Server  # noqa: E402

anki.lang.set_lang("en")
CLIENT = ssl._create_unverified_context()


class Phone:
    def __init__(self, server):
        self.server, self.token = server, ""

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
            assert body["proof"] == phones.proof(code.replace("-", ""), "mac", body["id"], self.token)
        return status, body

    def ask(self, path, data=b""):
        status, _, body = self.post(path, data, {"Authorization": f"Bearer {self.token}"})
        return status, body if status == 200 and path in ("/v1/sync", "/v1/sync/blocks", "/v1/media/get") else json.loads(body)

    def sync(self, data):
        """Sends the collection `data` and returns the merged one."""
        status, known = self.ask("/v1/sync/blocks")
        if status != 200:
            return status, known
        with tempfile.TemporaryDirectory() as folder:
            file = Path(folder, "phone")
            file.write_bytes(data)
            upload = b"".join(Changes(file, known))
            status, answer = self.ask("/v1/sync", upload)
            if status != 200:
                return status, answer
            self.traffic = len(upload), len(answer)
            answer = io.BytesIO(answer)
            Changes.apply(file, answer.readline(), answer.read)
            return status, file.read_bytes()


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
            merge_phone(col, phone, base, id)
            mark_copy(col, id)
        finally:
            col.close(downgrade=False)
        shutil.copyfile(path, out)

    (tmp_path / "media").mkdir()
    server = Server(Phones(tmp_path / "state"), exchange, tmp_path / "media")
    server.path = path
    yield server
    server.stop()


@pytest.fixture
def phone(mac):
    phone = Phone(mac)
    assert phone.pair(mac.phones.new_code())[0] == 200
    return phone


@pytest.fixture
def file(tmp_path):
    """The phone's own collection, which the Mac has never seen."""
    file = tmp_path / "phone.anki2"
    add(file, "phone")
    return file


def test_both_sides_end_up_the_same(mac, phone, file):
    for turn in range(4):
        status, body = phone.sync(file.read_bytes())
        assert status == 200, body
        file.write_bytes(body)
        assert words(file) == words(mac.path)
        add(file, f"phone{turn}")
        add(mac.path, f"mac{turn}")
    assert len(words(file)) == 4 + 1 + 6 + 1
    assert len(list(mac.phones.folder.glob("*/*.anki2"))) == 2


def test_only_changes_travel(mac, phone, file):
    file.write_bytes(phone.sync(file.read_bytes())[1])
    col = Collection(str(file))
    for number in range(300):
        note = col.new_note(col.models.by_name("Basic"))
        note.fields = [f"large{number}", f"{number} " * 9000]
        col.add_note(note, 1)
    col.close(downgrade=False)
    file.write_bytes(phone.sync(file.read_bytes())[1])
    assert file.stat().st_size > 10_000_000 and phone.traffic[0] > 10_000_000
    add(file, "phone2")
    add(mac.path, "mac2")
    status, body = phone.sync(file.read_bytes())
    file.write_bytes(body)
    assert status == 200 and words(file) == words(mac.path) >= {"phone2", "mac2"}
    assert max(phone.traffic) < 600_000


@pytest.mark.parametrize("line", [
    b"", b"[]", b'{"size": 10}', b'{"size": -1, "sha256": "", "blocks": []}', b'{"size": 1e3, "sha256": "", "blocks": []}',
    b'{"size": 10, "sha256": "", "blocks": [1]}', b'{"size": 10, "sha256": "", "blocks": [-1]}', b'{"size": 10, "sha256": "", "blocks": ["0"]}',
    b'{"size": 10, "sha256": "", "blocks": [0]}', b'{"size": 99999999999999, "sha256": "", "blocks": []}',
])
def test_broken_changes_are_refused(mac, phone, file, line):
    before = mac.path.read_bytes()
    assert phone.ask("/v1/sync", line + b"\n")[1]["reason"] == "bad_request"
    assert mac.path.read_bytes() == before


def test_changes_to_another_copy_are_refused(mac, phone, file):
    """The hash of the whole file tells."""
    good = phone.sync(file.read_bytes())[1]
    known = phone.ask("/v1/sync/blocks")[1]
    file.write_bytes(good)
    line = json.loads(next(iter(Changes(file, known))))
    line["sha256"] = "0" * 64
    assert phone.ask("/v1/sync", json.dumps(line).encode() + b"\n")[1]["reason"] == "damaged"
    assert phone.sync(good)[0] == 200


def test_lost_answer_is_repeated_safely(mac, phone, file):
    file.write_bytes(phone.sync(file.read_bytes())[1])
    add(file, "new")
    assert phone.sync(file.read_bytes())[0] == 200
    add(file, "newer")
    status, body = phone.sync(file.read_bytes())
    file.write_bytes(body)
    assert status == 200 and words(file) == words(mac.path) == {"alpha", "Élan", "عين", "ßeta", "phone", "new", "newer"}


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


def test_unpaired_and_removed_phones_get_nothing(mac, phone, file):
    for path in ("/v1/sync", "/v1/media/list", "/v1/media/hash", "/v1/media/get", "/v1/media/put"):
        assert Phone(mac).ask(path)[1]["reason"] == "not_paired"
    phone.sync(file.read_bytes())
    [id] = mac.phones.all()
    mac.phones.remove(id)
    # Large, so the reason must survive an upload that is still running.
    assert phone.ask("/v1/sync", b"x" * 30_000_000) == (401, {"reason": "not_paired", "message": "This phone is not paired with this Mac."})
    assert not list(mac.phones.folder.glob("*/*.anki2"))


def test_a_mark_cannot_name_another_file(mac, phone, file):
    [id] = mac.phones.all()
    col = Collection(str(file))
    col.set_config(f"amgiSync-{id}", "../../mac")
    col.close(downgrade=False)
    assert phone.sync(file.read_bytes())[0] == 200


def test_damaged_upload_changes_nothing(mac, phone, file, tmp_path):
    good = phone.sync(file.read_bytes())[1]
    before = mac.path.read_bytes()
    trigger = tmp_path / "trigger.anki2"
    trigger.write_bytes(good)
    db = sqlite3.connect(trigger)
    db.execute("create trigger t after insert on revlog begin delete from cards; end")
    db.commit()
    db.close()
    middle = len(good) // 2
    for bad in (b"", b"junk", good[:middle], good[:middle] + b"\xff" * 4096 + good[middle + 4096:], trigger.read_bytes()):
        assert phone.sync(bad)[1]["reason"] == "damaged"
    assert mac.path.read_bytes() == before
    assert phone.sync(good)[0] == 200


def test_reasons_and_failures_reach_the_phone(mac, phone, file):
    def refuse(*_):
        raise Refused("busy", "Anki is busy.")

    mac.exchange = refuse
    assert phone.sync(file.read_bytes()) == (409, {"reason": "busy", "message": "Anki is busy."})
    mac.exchange = lambda *_: 1 / 0
    assert phone.sync(file.read_bytes())[1]["reason"] == "failed"
    assert phone.post("/v1/other")[0] == 404
    assert phone.post("/v1/pair", b"[]")[0] == 400


def test_one_sync_at_a_time(mac, phone, file, monkeypatch):
    monkeypatch.setattr("server.WAIT", 0.1)
    inner = []

    def refuse(*_):
        inner.append(phone.ask("/v1/media/list"))
        raise Refused("done", "")

    mac.exchange = refuse
    assert phone.sync(file.read_bytes())[1]["reason"] == "done"
    assert inner[0][1]["reason"] == "busy"


def test_waits_for_a_request_that_is_ending(mac, phone):
    mac._busy.acquire()
    threading.Timer(0.3, mac._busy.release).start()
    assert phone.ask("/v1/media/list")[0] == 200


def pack(*files):
    listing = [[name, len(data), changed] for name, data, changed in files]
    return json.dumps(listing).encode() + b"\n" + b"".join(data for _, data, _ in files)


def test_the_mac_stays_awake_for_a_phone(mac, phone):
    held = lambda: subprocess.run(["pmset", "-g", "assertions"], capture_output=True, text=True).stdout.count(f"pid {os.getpid()}(")
    before = held()
    phone.ask("/v1/media/list")
    phone.ask("/v1/media/list")
    assert held() == before + 1


def test_media_goes_both_ways(mac, phone):
    folder = mac.media.folder
    files = [("قلب.jpg", b"heart", 1_700_000_000), ("empty.mp3", b"", 1_700_000_001), ("big.png", b"x" * 3_000_000, 1_700_000_002)]
    assert phone.ask("/v1/media/put", pack(*files)) == (200, {})
    (folder / ".DS_Store").write_bytes(b"x")
    listing = phone.ask("/v1/media/list")[1]
    assert sorted(listing) == sorted([name, len(data), changed] for name, data, changed in files)
    assert phone.ask("/v1/media/get", json.dumps([name for name, _, _ in files] + ["gone.jpg"]).encode())[1] == pack(*files)
    assert phone.ask("/v1/media/hash", json.dumps(["قلب.jpg", "gone.jpg"]).encode())[1] == {"قلب.jpg": hashlib.sha1(b"heart").hexdigest()}
    assert not list(mac.phones.folder.glob("**/*.tmp"))


@pytest.mark.parametrize("name", ["../mac.anki2", "/etc/hosts", "..", ".hidden", "", "a\nb", 5, None])
def test_media_stays_in_its_folder(mac, phone, name):
    before = mac.path.read_bytes()
    body = json.dumps([[name, 1, 0]]).encode() + b"\nx"
    assert phone.ask("/v1/media/put", body)[1]["reason"] == "bad_request"
    assert phone.ask("/v1/media/get", json.dumps([name]).encode())[0] == 400
    assert mac.path.read_bytes() == before and not list(mac.media.folder.iterdir())


@pytest.mark.parametrize("body", [b"", b"junk", b"{}", b'[["a", 9, 0]]\nshort', b'[["a", -1, 0]]\n', b'[["a"]]\n'])
def test_broken_media_upload_is_refused(mac, phone, body):
    status, answer = phone.ask("/v1/media/put", body)
    assert (status, answer.get("reason")) == (400, "bad_request") or answer == {}
    assert not list(mac.media.folder.iterdir())
