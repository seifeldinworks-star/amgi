"""Amgi Sync: exchanges study progress with Amgi on the same network, or in deck files."""

import ctypes
import shutil
import socket
from concurrent.futures import Future
from functools import partial
from pathlib import Path

from aqt import gui_hooks, mw
from aqt.import_export.importing import ApkgImporter
from aqt.operations import QueryOp
from aqt.qt import QAction, QDialog, QMainWindow, QMenu, QMessageBox, Qt, qconnect
from aqt.utils import askUser, chooseList, showInfo, showWarning, tooltip

from .deckfile import deck_file_progress
from .merge import MergeRefused, mark_copy, merge_phone
from .server import Phones, Refused, Server

PORT = 27702
CODE_WINDOW = "amgi_sync_code"
_running = None  # (phones, server, Bonjour registration) while a profile is open


def _exchange(phones, id, phone, base, out):
    """Runs on a server thread; Anki's window does the work and stays in step."""
    result = Future()

    def start():
        try:
            _start(phones, id, phone, base, out, result)
        except Exception as error:  # Another add-on's hook, for example.
            result.set_exception(error)

    mw.taskman.run_on_main(start)
    result.result()


def _start(phones, id, phone, base, out, result):
    if not _running or _running[0] is not phones:
        return result.set_exception(Refused("busy", "Anki switched to another profile."))
    if not mw.col or not mw.col.db or mw.progress.busy() or mw.media_syncer.is_syncing():
        return result.set_exception(Refused("busy", "Anki is busy. Try again in a moment."))
    if any(
        window.isVisible() and isinstance(window, (QDialog, QMainWindow)) and window is not mw and window.objectName() != CODE_WINDOW
        for window in mw.app.topLevelWidgets()
    ):
        # An open window could save what it showed before the sync.
        return result.set_exception(Refused("windows_open", "Close Anki's other windows on the Mac, then try again."))

    def work():
        try:
            mw.create_backup_now()
            merge_phone(mw.col, phone, base, id)
            mark_copy(mw.col, id)
        finally:
            # Closing also makes Anki read decks and note types again.
            mw.col.close(downgrade=False)
        shutil.copyfile(mw.col.path, out)

    def done(future):
        try:
            mw.reopen()
            mw.reset()
            error = future.exception()
        except Exception as reopening:
            error = reopening
        if isinstance(error, MergeRefused):
            error = Refused("refused", str(error))
        if error:
            result.set_exception(error)
        else:
            result.set_result(None)
            tooltip("Synced with Anki Premium")

    gui_hooks.collection_will_temporarily_close(mw.col)
    mw.taskman.with_progress(work, done, label="Syncing with Anki Premium...")


def _announce(port):
    """Lists this Mac in Amgi through Bonjour, for as long as Anki runs."""
    registration = ctypes.c_void_p()
    ctypes.CDLL(None).DNSServiceRegister(
        ctypes.byref(registration), 0, 0, None, b"_amgi-sync._tcp", None, None,
        ctypes.c_uint16(socket.htons(port)), ctypes.c_uint16(0), None, None, None,
    )
    return registration


def _open():
    global _running
    _close()
    try:
        # Each Anki profile has its own collection, so its own phones.
        phones = Phones(Path(__file__).parent / "user_files" / Path(mw.pm.profileFolder()).name)
        exchange = partial(_exchange, phones)
        try:
            server = Server(phones, exchange, mw.col.media.dir(), PORT)
        except OSError:
            server = Server(phones, exchange, mw.col.media.dir())  # The port is taken. Bonjour announces the real one.
        _running = (phones, server, _announce(server.port))
    except Exception as error:
        showWarning(f"Amgi Sync could not start: {error}")


def _close():
    global _running
    if _running:
        _, server, bonjour = _running
        _running = None
        if bonjour:
            ctypes.CDLL(None).DNSServiceRefDeallocate(bonjour)
        server.stop()


def _add_phone():
    if _running:
        # Only the newest code works.
        for window in mw.app.topLevelWidgets():
            if window.objectName() == CODE_WINDOW:
                window.close()
        window = QMessageBox(mw)
        window.setObjectName(CODE_WINDOW)
        window.setAttribute(Qt.WidgetAttribute.WA_DeleteOnClose)
        window.setText(
            f"In Anki Premium, choose this Mac and enter:\n\n{_running[0].new_code()}\n\nThe code works once, for 10 minutes."
        )
        window.setTextInteractionFlags(Qt.TextInteractionFlag.TextSelectableByMouse)
        window.show()  # Does not wait, so the phone can sync while the code is still showing.


def _remove_phone():
    phones = _running[0] if _running else None
    known = list(phones.all().items()) if phones else []
    if not known:
        return showInfo("No phone is paired.", title="Remove a Phone")
    id, phone = known[chooseList("Remove which phone?", [phone["name"] for _, phone in known])]
    if askUser(f"Stop syncing with {phone['name']}? The cards on both stay as they are."):
        phones.remove(id)


def _import_deck(import_deck, mw, path):
    """Asks about progress for cards that are here already, then goes on with
    Anki's own import."""

    def ask(count):
        if count and askUser(
            f"This deck file has other study progress for {count} of the cards you already have.\n\n"
            "Use the newest progress of both? Choose No if the deck comes from someone else.",
            title="Import Study Progress",
        ):
            QueryOp(parent=mw, op=take, success=taken).with_progress("Importing progress...").run_in_background()
        else:
            import_deck(mw, path)

    def take(col):
        mw.create_backup_now()
        deck_file_progress(col, path, True)

    def taken(_):
        mw.reset()
        import_deck(mw, path)

    # Anki's import says what is wrong with a file that cannot be read.
    QueryOp(parent=mw, op=lambda col: deck_file_progress(col, path, False), success=ask).failure(
        lambda _: import_deck(mw, path)
    ).with_progress("Reading the deck file...").run_in_background()


def _add_menu():
    menu = QMenu("Amgi Sync", mw)
    for label, action in (("Add a Phone...", _add_phone), ("Remove a Phone...", _remove_phone)):
        item = QAction(label, menu)
        qconnect(item.triggered, action)
        menu.addAction(item)
    mw.form.menuTools.addMenu(menu)


_add_menu()
ApkgImporter.do_import = staticmethod(partial(_import_deck, ApkgImporter.do_import))
gui_hooks.profile_did_open.append(_open)
gui_hooks.profile_will_close.append(_close)
