"""Takes study progress from a deck file (.apkg) for cards that Anki already
has. Anki's own import leaves those as they are."""

import shutil
from pathlib import Path
from tempfile import TemporaryDirectory
from zipfile import ZipFile

from anki.collection import Collection
from anki.import_export_pb2 import ImportAnkiPackageOptions, ImportAnkiPackageRequest

RULES = Path(__file__).with_name("progress.sql")
CARDS = {"meta", "collection.anki21b", "collection.anki21", "collection.anki2"}
NO_MEDIA = bytes.fromhex("28b52ffd2000010000")  # Nothing, compressed with zstd.


def deck_file_progress(col, package, take):
    """Returns how many cards of `col` the file has other progress for. With
    `take` it moves into `col`."""
    with TemporaryDirectory() as folder:
        # The engine unpacks the file into an empty collection. Without the
        # pictures and sounds, which can be gigabytes.
        cards = Path(folder, "cards.apkg")
        with ZipFile(package) as source, ZipFile(cards, "w") as target:
            names = CARDS.intersection(source.namelist())
            for name in names:
                with source.open(name) as packed, target.open(name, "w", force_zip64=True) as copy:
                    shutil.copyfileobj(packed, copy)
            target.writestr("media", NO_MEDIA if "collection.anki21b" in names else b"{}")
        path = Path(folder, "other.anki2")
        other = Collection(str(path))
        try:
            other.import_anki_package(
                ImportAnkiPackageRequest(package_path=str(cards), options=ImportAnkiPackageOptions(with_scheduling=True))
            )
            # Exported without progress: the cards look new and must not reset ours.
            if not other.db.scalar("select 1 from revlog limit 1"):
                return 0
        finally:
            other.close(downgrade=False)
        find, today, bring_over = RULES.read_text().replace("-- @today", "-- @take").split("-- @take")
        count = 0

        def compare():
            nonlocal count
            _run(col.db, find)
            count = col.db.scalar("select count() from progress")
            if take:
                studied = col.db.all(today, (col.sched.day_cutoff - 86400) * 1000)
                _run(col.db, bring_over)
                for deck, new, review, milliseconds in studied:
                    col._backend.update_stats(
                        deck_id=deck, new_delta=new, review_delta=review, millisecond_delta=milliseconds
                    )
            col.db.execute("drop table progress")

        col.db.execute("attach database ? as other", str(path))
        try:
            col.db.transact(compare)
        finally:
            col.db.execute("detach database other")
        return count


def _run(db, script):
    for statement in script.split(";\n"):
        if statement.strip():
            db.execute(statement)
