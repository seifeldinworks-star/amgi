"""The connection phones use. Knows nothing about Anki's window.

A phone pairs once, with a code shown on the Mac. The code never travels: each
side proves that it knows it, together with the certificate it sees, so a
machine in between cannot pose as the Mac. Afterwards the phone accepts only
that certificate and sends the token it got.
"""

import ctypes
import hashlib
import hmac
import ipaddress
import json
import os
import re
import secrets
import shutil
import sqlite3
import ssl
import subprocess
import threading
import time
import unicodedata
from functools import partial
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
from pathlib import Path

CODE_LIFETIME = 600
CODE_TRIES = 5
MAX_SIZE = 4 * 1024**3
CHUNK = 1024 * 1024
BLOCK = 16 * 1024
WAIT = 40  # Longer than a connection that the phone lost stays open here.


class Awake:
    """Copying for minutes does not count as using the Mac, so it would fall
    asleep, or slow Anki down. Asked for again with every request."""

    SECONDS = 60

    def __init__(self):
        self._system = ctypes.CDLL("/System/Library/Frameworks/IOKit.framework/IOKit")
        self._system.CFStringCreateWithCString.restype = ctypes.c_void_p
        self._words = [self._word(word) for word in ("PreventUserIdleSystemSleep", "Meynert Sync", "TimeoutActionRelease")]
        self._held = ctypes.c_uint32(0)

    def _word(self, text):
        return ctypes.c_void_p(self._system.CFStringCreateWithCString(None, text.encode(), 0x08000100))  # UTF-8

    def extend(self):
        kind, name, then = self._words
        before, self._held = self._held, ctypes.c_uint32(0)
        self._system.IOPMAssertionCreateWithDescription(
            kind, name, None, None, None, ctypes.c_double(self.SECONDS), then, ctypes.byref(self._held)
        )
        if before:
            self._system.IOPMAssertionRelease(before)


class Refused(Exception):
    """Tells the phone why nothing was exchanged."""

    def __init__(self, reason, message, status=409):
        super().__init__(message)
        self.reason, self.status = reason, status


class Phones:
    """The paired phones and, for each, the copies it may still hold."""

    def __init__(self, folder):
        self.folder = Path(folder)
        self.folder.mkdir(parents=True, exist_ok=True)
        self.folder.chmod(0o700)
        self._file = self.folder / "phones.json"
        self._lock = threading.Lock()
        self._code = None
        self.certificate = self._make_certificate()
        pem = self.certificate.read_text()
        self.fingerprint = hashlib.sha256(ssl.PEM_cert_to_DER_cert(pem[pem.index(ssl.PEM_HEADER):])).hexdigest()

    def _make_certificate(self):
        file = self.folder / "mac.pem"
        if not file.exists():
            key, cert = self.folder / "key.tmp", self.folder / "cert.tmp"
            subprocess.run(
                ["/usr/bin/openssl", "req", "-x509", "-newkey", "rsa:2048", "-nodes", "-days", "7300", "-subj", "/CN=Amgi",
                 "-keyout", str(key), "-out", str(cert)],
                check=True, capture_output=True, umask=0o077,
            )
            key.write_text(key.read_text() + cert.read_text())
            os.replace(key, file)
            cert.unlink()
        return file

    def all(self):
        return json.loads(self._file.read_text()) if self._file.exists() else {}

    def _save(self, phones):
        draft = self._file.with_suffix(".tmp")
        draft.touch(mode=0o600)
        draft.write_text(json.dumps(phones))
        os.replace(draft, self._file)

    def new_code(self):
        """80 random bits, so nobody can guess it from what goes over the network."""
        letters = "ABCDEFGHJKLMNPQRSTUVWXYZ23456789"
        code = "".join(secrets.choice(letters) for _ in range(16))
        with self._lock:
            self._code = [code, time.monotonic() + CODE_LIFETIME, CODE_TRIES]
        return "-".join(code[i:i + 4] for i in range(0, 16, 4))

    def proof(self, code, side, *parts):
        return hmac.new(code.encode(), "\n".join([side, self.fingerprint, *parts]).encode(), hashlib.sha256).hexdigest()

    def pair(self, name, proof):
        with self._lock:
            if not self._code or time.monotonic() > self._code[1]:
                raise Refused("no_code", "Choose Add a Phone in Anki first.", 403)
            code = self._code[0]
            if not hmac.compare_digest(self.proof(code, "phone", name).encode(), proof.encode()):
                self._code[2] -= 1
                if self._code[2] <= 0:
                    self._code = None
                raise Refused("wrong_code", "That code is not right.", 403)
            self._code = None
            token = secrets.token_urlsafe(32)
            id = secrets.token_hex(8)
            self._save(self.all() | {id: {"name": name, "token": hashlib.sha256(token.encode()).hexdigest()}})
            return {"id": id, "token": token, "proof": self.proof(code, "mac", id, token)}

    def identify(self, token):
        digest = hashlib.sha256(token.encode()).hexdigest()
        for id, phone in self.all().items():
            if hmac.compare_digest(phone["token"], digest):
                return id
        raise Refused("not_paired", "This phone is not paired with this Mac.", 401)

    def remove(self, id):
        with self._lock:
            self._save({key: phone for key, phone in self.all().items() if key != id})
        shutil.rmtree(self.folder / id, ignore_errors=True)

    def copies(self, id):
        folder = self.folder / id
        folder.mkdir(mode=0o700, exist_ok=True)
        return folder


def check_collection(path):
    """Refuses anything but an intact collection before Anki opens it."""
    try:
        db = sqlite3.connect(f"{Path(path).as_uri()}?mode=ro", uri=True)
        try:
            db.create_collation("unicase", lambda a, b: (a.lower() > b.lower()) - (a.lower() < b.lower()))
            tables = {name for kind, name in db.execute("select type, name from sqlite_master where type != 'index'") if kind == "table"}
            extras = db.execute("select count() from sqlite_master where type in ('trigger', 'view')").fetchone()[0]
            intact = db.execute("pragma quick_check(1)").fetchone()[0] == "ok"
        finally:
            db.close()
    except sqlite3.Error:
        intact = False
    if not intact or extras or not {"col", "notes", "cards", "revlog", "decks", "notetypes"} <= tables:
        raise Refused("damaged", "The phone's collection arrived damaged. Nothing was changed.", 400)


def read_mark(path, id):
    """The name of the copy that a collection file came from."""
    db = sqlite3.connect(f"{Path(path).as_uri()}?mode=ro", uri=True)
    try:
        row = db.execute("select val from config where key = ?", (f"amgiSync-{id}",)).fetchone()
        mark = json.loads(row[0]) if row else ""
    finally:
        db.close()
    return mark if isinstance(mark, str) and re.fullmatch("[0-9a-f]{32}", mark) else ""


class Changes:
    """The blocks in which a file differs from another one, so that a sync need
    not send a whole collection twice.

    They travel as one line of JSON, {"size", "sha256", "blocks": [index, ...]},
    and then those blocks one after another.
    """

    @staticmethod
    def hashes(path):
        """The SHA-256 of every block, one after another."""
        with open(path, "rb") as file:
            return b"".join(hashlib.sha256(block).digest() for block in iter(partial(file.read, BLOCK), b""))

    def __init__(self, path, known):
        self.path = path
        size = path.stat().st_size
        hashes = self.hashes(path)
        self.blocks = [i // 32 for i in range(0, len(hashes), 32) if hashes[i:i + 32] != known[i:i + 32]]
        with path.open("rb") as file:
            digest = hashlib.file_digest(file, "sha256").hexdigest()
        self.line = json.dumps({"size": size, "sha256": digest, "blocks": self.blocks}).encode() + b"\n"
        self.size = len(self.line) + sum(min(BLOCK, size - i * BLOCK) for i in self.blocks)

    def __iter__(self):
        yield self.line
        with self.path.open("rb") as file:
            for i in self.blocks:
                file.seek(i * BLOCK)
                yield file.read(BLOCK)

    @staticmethod
    def apply(path, line, read):
        """Changes the file at `path`. `read(size)` returns that many bytes."""
        try:
            change = json.loads(line)
            size, digest, blocks = change["size"], change["sha256"], change["blocks"]
            if not all(type(number) is int and number >= 0 for number in (size, *blocks)) or size > MAX_SIZE:
                raise ValueError
        except (ValueError, TypeError, KeyError):
            raise Refused("bad_request", "The upload is not valid.", 400) from None
        if shutil.disk_usage(path.parent).free < 3 * size + 500 * CHUNK:
            raise Refused("disk_full", "This Mac is almost out of space.")
        with path.open("r+b") as file:
            for i in blocks:
                if i * BLOCK >= size:
                    raise Refused("bad_request", "The upload is not valid.", 400)
                file.seek(i * BLOCK)
                file.write(read(min(BLOCK, size - i * BLOCK)))
            file.truncate(size)
            file.seek(0)
            if hashlib.file_digest(file, "sha256").hexdigest() != digest:
                raise Refused("damaged", "The phone's collection arrived damaged. Nothing was changed.", 400)


class Media:
    """The Mac's folder of pictures and sounds. Files are only added or replaced
    by a newer version, never deleted.

    Files travel as one line of JSON, [[name, size, time changed], ...], and
    then their contents one after another.
    """

    def __init__(self, folder):
        self.folder = Path(folder)

    def list(self):
        files = []
        for entry in os.scandir(self.folder):
            if entry.is_file(follow_symlinks=False) and self._allowed(name := unicodedata.normalize("NFC", entry.name)):
                stat = entry.stat()
                files.append([name, stat.st_size, int(stat.st_mtime)])
        return files

    def _allowed(self, name):
        return isinstance(name, str) and 0 < len(name) <= 255 and name[0] != "." and not re.search(r"[/\\:\0\n]", name)

    def path(self, name):
        if not self._allowed(name):
            raise Refused("bad_request", "A media file has a name that is not allowed.", 400)
        return self.folder / name

    def hashes(self, names):
        return {name: hashlib.sha1(path.read_bytes()).hexdigest() for name in names if (path := self.path(name)).is_file()}

    def describe(self, names):
        stats = [(name, path.stat()) for name in names if (path := self.path(name)).is_file()]
        return [[name, stat.st_size, int(stat.st_mtime)] for name, stat in stats]

    def add(self, name, changed, draft):
        os.utime(draft, (changed, changed))
        os.replace(draft, self.path(name))


class Server:
    """`exchange(id, phone, base, out)` merges the file `phone` of the phone `id`
    into the Mac's collection and writes the marked result to `out`. `base` is
    None when the Mac does not have the copy that the phone started from."""

    def __init__(self, phones, exchange, media, port=0):
        self.phones, self.exchange, self.media = phones, exchange, Media(media)
        self._busy = threading.Lock()
        self._awake = Awake()
        # Anki replaces Python's class with one that only works for clients.
        original = next(kind for kind in ssl.SSLContext.__mro__ if kind.__module__ == "ssl")
        context = original(ssl.PROTOCOL_TLS_SERVER)  # TLS 1.2 or newer.
        context.load_cert_chain(phones.certificate)
        outer = self

        class Handler(BaseHTTPRequestHandler):
            protocol_version = "HTTP/1.1"
            timeout = 30

            def setup(self):
                # The handshake happens here, so a stalled one blocks only its own thread.
                self.request.settimeout(self.timeout)
                self.request = context.wrap_socket(self.request, server_side=True)
                super().setup()
                self.unread = 0

            def finish(self):
                super().finish()
                self.request.close()

            def do_POST(self):
                outer._answer(self)

            def log_message(self, *args):
                pass

        class Listener(ThreadingHTTPServer):
            daemon_threads = True

            def verify_request(self, request, address):
                ip = ipaddress.ip_address(address[0])
                return ip.is_private or ip in ipaddress.ip_network("100.64.0.0/10")  # Tailscale

            def handle_error(self, request, address):
                pass  # A dropped connection. The phone tries again.

        self._listener = Listener(("0.0.0.0", port), Handler)
        self.port = self._listener.server_port
        threading.Thread(target=self._listener.serve_forever, daemon=True).start()

    def stop(self):
        self._listener.shutdown()
        self._listener.server_close()

    def _answer(self, request):
        request.close_connection = True
        try:
            if request.path == "/v1/pair":
                self._send_json(request, 200, self._pair(request))
            elif request.path in ("/v1/sync", "/v1/sync/blocks", "/v1/media/list", "/v1/media/hash", "/v1/media/get", "/v1/media/put"):
                self._answer_paired(request)
            else:
                raise Refused("unknown", "This add-on is older than the app.", 404)
        except (ConnectionError, TimeoutError, ssl.SSLError):
            raise
        except Exception as error:
            # Closing on a phone that is still sending would lose the reason.
            while request.unread:
                self._read(request)
            if not isinstance(error, Refused):
                error = Refused("failed", str(error), 500)
            self._send_json(request, error.status, {"reason": error.reason, "message": str(error)})

    def _send_json(self, request, status, body):
        data = json.dumps(body).encode()
        request.send_response(status)
        request.send_header("Content-Type", "application/json")
        request.send_header("Content-Length", str(len(data)))
        request.send_header("Connection", "close")
        request.end_headers()
        request.wfile.write(data)

    def _size(self, request, limit):
        size = request.headers.get("Content-Length", "")
        if not re.fullmatch("[0-9]{1,12}", size) or int(size) > limit:
            raise Refused("bad_request", "The request has no valid size.", 400)
        request.unread = int(size)
        return request.unread

    def _read(self, request, limit=CHUNK):
        data = request.rfile.read(min(CHUNK, limit, request.unread))
        if not data:
            raise ConnectionError("The phone stopped sending.")
        request.unread -= len(data)
        return data

    def _read_json(self, request, limit):
        try:
            self._size(request, limit)
            data = b""
            while request.unread:
                data += self._read(request)
            return json.loads(data)
        except ValueError:
            raise Refused("bad_request", "The request is not valid.", 400) from None

    def _pair(self, request):
        body = self._read_json(request, 4096)
        name, proof = (body.get(key) if isinstance(body, dict) else None for key in ("name", "proof"))
        if not (isinstance(name, str) and isinstance(proof, str) and 0 < len(name) <= 100):
            raise Refused("bad_request", "The pairing request is not valid.", 400)
        return self.phones.pair(name, proof)

    def _answer_paired(self, request):
        size = self._size(request, MAX_SIZE)
        id = self.phones.identify(request.headers.get("Authorization", "").removeprefix("Bearer "))
        if not self._busy.acquire(timeout=WAIT):
            raise Refused("busy", "Another sync is running.")
        try:
            self._awake.extend()
            folder = self.phones.copies(id)
            if shutil.disk_usage(folder).free < 3 * size + 500 * CHUNK:
                raise Refused("disk_full", "This Mac is almost out of space.")
            if request.path == "/v1/sync/blocks":
                copy = self._last_copy(folder)
                self._send(request, [Changes.hashes(copy) if copy else b""])
            elif request.path == "/v1/sync":
                self._sync(request, id, folder)
            elif request.path == "/v1/media/list":
                self._send_json(request, 200, self.media.list())
            elif request.path == "/v1/media/put":
                self._receive_media(request, folder)
            else:
                names = self._read_json(request, 64 * CHUNK)
                if not isinstance(names, list):
                    raise Refused("bad_request", "The request is not valid.", 400)
                if request.path == "/v1/media/hash":
                    self._send_json(request, 200, self.media.hashes(names))
                else:
                    self._send_media(request, names)
        finally:
            self._busy.release()

    def _sync(self, request, id, folder):
        """Keeps the copy the phone has and the one it is about to get. If the
        answer is lost, the phone comes back with the older one."""
        phone, draft = folder / "phone.tmp", folder / "new.tmp"
        try:
            if copy := self._last_copy(folder):
                shutil.copyfile(copy, phone)
            else:
                phone.touch()
            Changes.apply(phone, self._read_line(request), partial(self._read_all, request))
            check_collection(phone)
            sent = Changes.hashes(phone)  # The merge may change the file.
            base = folder / f"{read_mark(phone, id)}.anki2"
            for file in folder.iterdir():
                if file not in (base, phone):
                    file.unlink()
            self.exchange(id, phone, base if base.exists() else None, draft)
            new = folder / f"{read_mark(draft, id)}.anki2"
            os.replace(draft, new)
        finally:
            for file in folder.glob("*.tmp*"):
                file.unlink()
        changes = Changes(new, sent)
        self._send(request, changes, changes.size)

    def _last_copy(self, folder):
        return max(folder.glob("*.anki2"), key=lambda file: file.stat().st_mtime_ns, default=None)

    def _send(self, request, parts, size=None):
        self._send_file_headers(request, sum(map(len, parts)) if size is None else size)
        for part in parts:
            request.wfile.write(part)

    def _read_line(self, request):
        line = request.rfile.readline(min(request.unread, 64 * CHUNK))
        request.unread -= len(line)
        return line

    def _read_all(self, request, size):
        data = b""
        while len(data) < size:
            if not request.unread:
                raise Refused("bad_request", "The upload is shorter than it says.", 400)
            data += self._read(request, size - len(data))
        return data

    def _receive(self, request, path, size):
        with path.open("wb") as file:
            while size:
                if not request.unread:
                    raise Refused("bad_request", "The upload is shorter than it says.", 400)
                data = self._read(request, size)
                file.write(data)
                size -= len(data)

    def _send_file_headers(self, request, size):
        request.send_response(200)
        request.send_header("Content-Type", "application/octet-stream")
        request.send_header("Content-Length", str(size))
        request.send_header("Connection", "close")
        request.end_headers()

    def _send_media(self, request, names):
        listing = self.media.describe(names)
        line = json.dumps(listing).encode() + b"\n"
        self._send_file_headers(request, len(line) + sum(size for _, size, _ in listing))
        request.wfile.write(line)
        try:
            for name, size, _ in listing:
                with self.media.path(name).open("rb") as file:
                    while size:
                        data = file.read(min(CHUNK, size))
                        if not data:
                            raise OSError
                        request.wfile.write(data)
                        size -= len(data)
        except OSError:
            # Too late for an error message. The phone sees a short answer.
            raise ConnectionError("A media file changed while it was sent.") from None

    def _receive_media(self, request, folder):
        line = self._read_line(request)
        try:
            listing = [(self.media.path(name).name, int(size), int(changed)) for name, size, changed in json.loads(line)]
            if any(size < 0 for _, size, _ in listing):
                raise ValueError
        except (ValueError, TypeError):
            raise Refused("bad_request", "The upload is not valid.", 400) from None
        draft = folder / "media.tmp"
        try:
            for name, size, changed in listing:
                self._receive(request, draft, size)
                self.media.add(name, changed, draft)
        finally:
            draft.unlink(missing_ok=True)
        self._send_json(request, 200, {})
