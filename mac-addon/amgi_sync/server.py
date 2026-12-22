"""The connection phones use. Knows nothing about Anki's window.

A phone pairs once, with a code shown on the Mac. The code never travels: each
side proves that it knows it, together with the certificate it sees, so a
machine in between cannot pose as the Mac. Afterwards the phone accepts only
that certificate and sends the token it got.
"""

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
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
from pathlib import Path

CODE_LIFETIME = 600
CODE_TRIES = 5
MAX_SIZE = 4 * 1024**3
CHUNK = 1024 * 1024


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
            return {"token": token, "proof": self.proof(code, "mac", token)}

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


class Server:
    """`exchange(id, phone, base, out)` merges the file `phone` of the phone `id`
    into the Mac's collection and writes the result to `out`. On a first
    exchange `phone` and `base` are None."""

    def __init__(self, phones, exchange, port=0):
        self.phones, self.exchange = phones, exchange
        self._busy = threading.Lock()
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
            elif request.path == "/v1/sync":
                self._sync(request)
            else:
                raise Refused("unknown", "This add-on is older than the app.", 404)
        except Refused as error:
            # Closing on a phone that is still sending would lose the reason.
            while request.unread:
                self._read(request)
            self._send_json(request, error.status, {"reason": error.reason, "message": str(error)})
        except (ConnectionError, TimeoutError, ssl.SSLError):
            raise
        except Exception as error:
            self._send_json(request, 500, {"reason": "failed", "message": str(error)})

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

    def _read(self, request):
        data = request.rfile.read(min(CHUNK, request.unread))
        if not data:
            raise ConnectionError("The phone stopped sending.")
        request.unread -= len(data)
        return data

    def _pair(self, request):
        try:
            self._size(request, 4096)
            body = json.loads(self._read(request))
            name, proof = body["name"], body["proof"]
            if not (isinstance(name, str) and isinstance(proof, str) and 0 < len(name) <= 100):
                raise ValueError
        except (ValueError, KeyError, TypeError):
            raise Refused("bad_request", "The pairing request is not valid.", 400) from None
        return self.phones.pair(name, proof)

    def _sync(self, request):
        size = self._size(request, MAX_SIZE)
        id = self.phones.identify(request.headers.get("Authorization", "").removeprefix("Bearer "))
        if not self._busy.acquire(blocking=False):
            raise Refused("busy", "Another sync is running.")
        try:
            self._sync_one(request, self.phones.copies(id), size)
        finally:
            self._busy.release()

    def _sync_one(self, request, folder, size):
        """Keeps the copy the phone has and the one it is about to get. If the
        answer is lost, the phone comes back with the older one."""
        base_id = request.headers.get("X-Amgi-Base", "")
        base = folder / f"{base_id}.anki2"
        if size and not (re.fullmatch("[0-9a-f]{32}", base_id) and base.exists()):
            raise Refused("start_over", "This Mac no longer has the copy this phone started from.")
        if shutil.disk_usage(folder).free < 3 * size + 500 * CHUNK:
            raise Refused("disk_full", "This Mac is almost out of space.")
        for file in folder.iterdir():
            if file != base:
                file.unlink()
        phone, draft = folder / "phone.tmp", folder / "new.tmp"
        try:
            if size:
                with phone.open("wb") as file:
                    while request.unread:
                        file.write(self._read(request))
                check_collection(phone)
            self.exchange(folder.name, phone if size else None, base if size else None, draft)
            new_id = secrets.token_hex(16)
            new = folder / f"{new_id}.anki2"
            os.replace(draft, new)
        finally:
            for file in (phone, draft):
                file.unlink(missing_ok=True)
        request.send_response(200)
        request.send_header("Content-Type", "application/octet-stream")
        request.send_header("Content-Length", str(new.stat().st_size))
        request.send_header("X-Amgi-Base", new_id)
        request.send_header("Connection", "close")
        request.end_headers()
        with new.open("rb") as file:
            shutil.copyfileobj(file, request.wfile, CHUNK)
