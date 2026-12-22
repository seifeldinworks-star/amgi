"""Brings a phone's changes into the Mac's Anki collection.

`base` is the copy both sides had after their last exchange. Comparing each side
with it shows who changed what, so work done on both sides survives.

Every row written here gets usn -1, Anki's own mark for "changed locally". The
next AnkiWeb sync on the Mac therefore sends it like any change made by hand.
"""

import secrets
import shutil

from anki.decks_pb2 import Deck
from anki.notetypes_pb2 import Notetype
from anki.utils import field_checksum, strip_html_media

SCHEDULE = ["type", "queue", "due", "ivl", "factor", "reps", "lapses", "left", "data"]
CARD = ["id", "nid", "ord", "mod", "did", "odue", "odid", "flags"] + SCHEDULE
NOTE = ["id", "guid", "mid", "mod", "tags", "flds", "sfld", "csum", "flags", "data"]
NOTETYPES = {
    "notetypes": ("id", "id, name, config", ", mtime_secs, usn", ", mtime_secs, -1"),
    "fields": ("ntid", "ntid, ord, name, config", "", ""),
    "templates": ("ntid", "ntid, ord, name, config", ", mtime_secs, usn", ", mtime_secs, -1"),
}
SUSPENDED = -1
NOTE_GRAVE, CARD_GRAVE, DECK_GRAVE = 1, 0, 2


class MergeRefused(Exception):
    """The merge stopped, and the collection is as it was."""


def mark_copy(col, phone_id):
    """Call before copying `col` for a phone. The mark names the copy. An older
    backup has an older mark or none."""
    col.set_config(f"amgiSync-{phone_id}", secrets.token_hex(16))


def merge_phone(col, phone_path, base_path, phone_id):
    """Merges the closed collection at `phone_path` into the open `col`.

    Without a `base_path`, or after an older backup was restored on the Mac,
    nobody knows what was deleted since. The two are then combined: nothing is
    deleted, and the newer version of each card wins.

    All or nothing: on any error `col` keeps its old content. Close and reopen
    `col` afterwards, because Anki keeps decks and note types in memory. The
    file at `phone_path` may change.
    """
    if not base_path or _went_back(col.db, base_path, phone_id):
        base_path = f"{phone_path}-base"
        _with_attached(col.db, {"phone": phone_path}, _shift_days)
        shutil.copyfile(phone_path, base_path)
        _with_attached(col.db, {"phone": phone_path, "base": base_path}, _guess_base)
    _with_attached(col.db, {"phone": phone_path, "base": base_path}, _merge)


def _with_attached(db, files, work):
    attached = []
    try:
        for name, path in files.items():
            db.execute(f"attach database ? as {name}", str(path))
            attached.append(name)
        db.transact(lambda: work(db))
    finally:
        for name in attached:
            db.execute(f"detach database {name}")


def _went_back(db, base_path, phone_id):
    """Whether an older collection took the place of the Mac's. Merging would
    then delete the newer work from the phone.

    Anki never deletes reviews and records deleted notes in `graves`. A full
    upload to AnkiWeb empties that, so the mark decides.
    """
    result = []

    def check(db):
        lost = (db.scalar("select count() from base.notes where id not in (select id from main.notes) "
                          "and id not in (select oid from main.graves where type = ?)", NOTE_GRAVE)
                or db.scalar("select count() from base.revlog where id not in (select id from main.revlog)"))
        mark, base_mark = (db.scalar(f"select val from {side}.config where key = ?", f"amgiSync-{phone_id}") for side in ("main", "base"))
        crt, base_crt = (db.scalar(f"select crt from {side}.col") for side in ("main", "base"))
        result.append(crt != base_crt or (lost and (mark is None or mark != base_mark)))

    _with_attached(db, {"base": base_path}, check)
    return result[0]


def _shift_days(db):
    """Due days count from the day a collection was made. Makes the phone's
    count from the Mac's."""
    mine, theirs = (db.scalar(f"select crt from {side}.col") for side in ("main", "phone"))
    days = round((theirs - mine) / 86400)
    # A larger number is a time, which learning cards have. A new card has a position.
    for column in ("due", "odue"):
        db.execute(f"update phone.cards set {column} = {column} + ? where type != 0 and {column} < 1000000000 "
                   f"and {'odid = 0' if column == 'due' else 'odid != 0'}", days)
    db.execute("update phone.col set crt = ?", mine)


def _guess_base(db):
    """Turns `base`, a copy of the phone's collection, into one that makes the
    merge keep everything. A row missing from it counts as new on the phone. A
    row equal to one side's lets the other side win."""
    # Same id, another note.
    db.execute("delete from base.notes where not exists (select 1 from main.notes m where m.id = notes.id and m.guid = notes.guid)")
    db.execute("delete from base.cards where nid not in (select id from base.notes) "
               "or not exists (select 1 from main.cards m where m.id = cards.id and m.nid = cards.nid)")
    db.execute("delete from base.revlog where not exists (select 1 from main.revlog m where m.id = revlog.id and m.cid = revlog.cid)")
    db.execute("delete from base.tags where tag not in (select tag from main.tags)")
    for table in ("decks", "deck_config"):
        db.execute(f"delete from base.{table} where id not in (select id from main.{table})")
    db.execute("delete from base.config where key not in (select key from main.config)")
    # Amgi's own unused note types stay in `base`, so they count as deleted on the Mac.
    new_types = "ntid not in (select id from main.notetypes) and ntid in (select mid from phone.notes)"
    for table, (key, *_) in NOTETYPES.items():
        db.execute(f"delete from base.{table} where {new_types.replace('ntid', key)}")

    same = [id for id in db.list("select id from main.notetypes") if len({
        str([db.all(f"select ord, name from {side}.{table} where ntid = ? order by ord", id) for table in ("fields", "templates")])
        for side in ("main", "phone")}) == 1]
    names = ", ".join(NOTE)
    db.execute(f"insert or replace into base.notes ({names}, usn) select {', '.join(f'm.{name}' for name in NOTE)}, m.usn "
               "from main.notes m join base.notes p using (id) "
               f"where p.mod > m.mod and p.mid = m.mid and m.mid in ({', '.join(map(str, same)) or 'null'})")
    review = "(select coalesce(max(id), 0) from {}.revlog where cid = m.id)"
    chosen = ", ".join("p.ord" if name == "ord" else f"m.{name}" for name in CARD)
    db.execute(f"insert or replace into base.cards ({', '.join(CARD)}, usn) select {chosen}, m.usn "
               "from main.cards m join phone.cards p using (id) join base.cards b using (id) "
               f"where ({review.format('phone')}, p.mod) > ({review.format('main')}, m.mod)")


def _merge(db):
    if len({db.scalar(f"select ver from {side}.col") for side in ("main", "phone", "base")}) > 1:
        raise MergeRefused("Anki Premium and Anki on the Mac use different collection formats. Update both.")
    _merge_notetypes(db)
    db.execute("insert or replace into main.deck_config select id, name, mtime_secs, -1, config from phone.deck_config p "
               "where not exists (select 1 from base.deck_config b where b.id = p.id and b.config = p.config and b.name = p.name) "
               "and not exists (select 1 from main.deck_config m where m.id = p.id and m.mtime_secs > p.mtime_secs)")
    # Preferences. How a collection counts its days belongs to that collection.
    db.execute("insert or replace into main.config (key, usn, mtime_secs, val) select key, -1, mtime_secs, val from phone.config p "
               "where key not in ('creationOffset', 'schedVer', 'sched2021') and key not like 'amgiSync-%' "
               "and not exists (select 1 from base.config b where b.key = p.key and b.val = p.val) "
               "and not exists (select 1 from main.config m where m.key = p.key and m.mtime_secs > p.mtime_secs "
               "and not exists (select 1 from base.config b where b.key = m.key and b.val = m.val))")
    moved_decks = _merge_decks(db)
    layouts = _layouts(db)
    moved_notes = _merge_notes(db, layouts)
    moved_cards = _merge_cards(db, moved_decks, moved_notes, layouts)
    _merge_reviews(db, moved_cards)
    _tidy_decks(db)
    db.execute("insert or ignore into main.tags (tag, usn, collapsed) select tag, -1, collapsed from phone.tags "
               "where tag not in (select tag from base.tags)")
    db.execute("update main.col set mod = max(mod + 1, cast(strftime('%s', 'now') as integer) * 1000)")


def _merge_notetypes(db):
    for table, (key, columns, _, _) in NOTETYPES.items():
        known = f"select {columns} from phone.{table} where {key} in (select id from base.notetypes)"
        old = f"select {columns} from base.{table}"
        if db.scalar(f"select count() from ({known} except {old})") or db.scalar(f"select count() from ({old} except {known})"):
            raise MergeRefused("A note type was changed or deleted on the phone. Do that on the Mac instead.")
    # New on the phone, or deleted on the Mac while the phone used it.
    names, card_names = ", ".join(NOTE), ", ".join(CARD)
    for id in db.list("select id from phone.notetypes where id not in (select id from base.notetypes) "
                      "or (id not in (select id from main.notetypes) and id in (select mid from "
                      f"(select {names} from phone.notes except select {names} from base.notes) "
                      "union select n.mid from phone.notes n join "
                      f"(select {card_names} from phone.cards except select {card_names} from base.cards) c on c.nid = n.id))"):
        if db.scalar("select 1 from main.notetypes where id = ?", id):
            for table, (key, columns, _, _) in NOTETYPES.items():
                rows = [f"select {columns} from {side}.{table} where {key} = {id}" for side in ("main", "phone")]
                if db.scalar(f"select count() from ({rows[0]} except {rows[1]})") or db.scalar(f"select count() from ({rows[1]} except {rows[0]})"):
                    raise MergeRefused("A new note type is different on each side.")
            continue
        for table, (key, columns, extra, values) in NOTETYPES.items():
            chosen = columns
            if table == "notetypes":
                clash = "exists (select 1 from main.notetypes m where m.name = p.name)"
                chosen = f"id, case when {clash} then name || ' (phone)' else name end, config"
            db.execute(f"insert into main.{table} ({columns}{extra}) select {chosen}{values} from phone.{table} p where {key} = ?", id)


def _layouts(db):
    """How the Mac rearranged each note type: {id: (fields, cards, sort field)}.

    `fields` lists the old position of every current field, None for a new one.
    `cards` maps old card positions to current ones, or is None for cloze.
    """
    layouts = {}
    for id, config in db.all("select id, config from main.notetypes where id in (select id from base.notetypes)"):
        config = Notetype.Config.FromString(bytes(config))
        maps = []
        for table, kind in (("fields", Notetype.Field.Config), ("templates", Notetype.Template.Config)):
            now, before = (
                [(kind.FromString(bytes(c)).id or name, name) for name, c in db.all(f"select name, config from {side}.{table} where ntid = ? order by ord", id)]
                for side in ("main", "base")
            )
            maps.append([next((i for i, old in enumerate(before) if old[0] == new[0] or old[1] == new[1]), None) for new in now])
            maps.append(len(before))
        fields, field_count, cards, card_count = maps
        if fields != list(range(field_count)) or cards != list(range(card_count)):
            cloze = config.kind == Notetype.Config.KIND_CLOZE
            layouts[id] = (fields, None if cloze else {old: new for new, old in enumerate(cards) if old is not None}, config.sort_field_idx)
    return layouts


def _to_mac_layout(note, layouts):
    if note and note["mid"] in layouts:
        fields, _, sort_field = layouts[note["mid"]]
        old = note["flds"].split("\x1f")
        note["flds"] = "\x1f".join("" if i is None else old[i] for i in fields)
        _index(note, sort_field)
    return note


def _index(note, sort_field):
    fields = [strip_html_media(field) for field in note["flds"].split("\x1f")]
    note["sfld"], note["csum"] = fields[sort_field], field_checksum(fields[0])


def _merge_decks(db):
    """Returns {phone deck id: Mac deck id} for decks made on both sides."""
    moved = {}
    changed = db.list("select id from (select id, name, common, kind from phone.decks "
                      "except select id, name, common, kind from base.decks)")
    for id in changed:
        theirs, mine, old = (
            db.first(f"select name, common, kind, mtime_secs from {side}.decks where id = ?", id) for side in ("phone", "main", "base")
        )
        name, common, kind, mtime = theirs
        clash = db.scalar("select id from main.decks where name = ? and id != ?", name, id)
        if not old and clash:
            moved[id] = clash
            continue
        if old and not mine:
            continue  # Deleted on the Mac. `_tidy_decks` restores it if a card still needs it.
        if mine:
            old = old or mine
            newer = theirs if mtime > mine[3] else mine
            name, kind = (_pick(mine[i], theirs[i], old[i], newer[i]) for i in (0, 2))
            if db.scalar("select id from main.decks where name = ? and id != ?", name, id):
                name = mine[0]
            common = _add_counts(mine[1], common, old[1])
            mtime = max(mtime, mine[3])
        db.execute("insert or replace into main.decks (id, name, mtime_secs, usn, common, kind) "
                   f"values (?, ?, ?, -1, {_blob(common)}, {_blob(kind)})", id, name, mtime)
    return moved


def _blob(data):
    """Anki's database calls take no bytes as arguments, so they go in as hex."""
    return f"x'{bytes(data).hex()}'"


def _add_counts(mine, theirs, old):
    """Today's limits count the cards studied on both devices."""
    a, b, c = (Deck.Common.FromString(bytes(blob)) for blob in (mine, theirs, old))
    if a.last_day_studied != b.last_day_studied:
        return bytes((a if a.last_day_studied > b.last_day_studied else b).SerializeToString())
    before = c if c.last_day_studied == a.last_day_studied else Deck.Common()
    for count in ("new_studied", "review_studied", "milliseconds_studied", "learning_studied"):
        setattr(a, count, getattr(a, count) + getattr(b, count) - getattr(before, count))
    return bytes(a.SerializeToString())


def _merge_notes(db, layouts):
    """Returns {phone note id: Mac note id} for new notes that got another id."""
    moved = {}
    for id in _changed(db, "notes", NOTE):
        theirs, mine, old = (_row(db, side, "notes", NOTE, id) for side in ("phone", "main", "base"))
        for note in (theirs, old):
            _to_mac_layout(note, layouts)
        if not old:
            # The same shared deck imported on both sides gives the same guid.
            twin = db.scalar("select id from main.notes where guid = ?", theirs["guid"])
            theirs["id"] = moved[id] = twin or _free_id(db, "notes", id)
            mine = _row(db, "main", "notes", NOTE, twin) if twin else None
            if mine and (mine["mod"] >= theirs["mod"] or mine["mid"] != theirs["mid"]):
                continue
        elif mine:
            theirs = _merge_note(mine, theirs, old)
            if theirs != mine and theirs["mid"] in layouts:
                _index(theirs, layouts[theirs["mid"]][2])
        if theirs != mine:
            _write(db, "notes", theirs)
    for id in _deleted(db, "notes"):
        if not _touched_on_mac(db, id):
            _delete(db, "notes", id, NOTE_GRAVE)
            for card in db.list("select id from main.cards where nid = ?", id):
                _delete(db, "cards", card, CARD_GRAVE)
    return moved


def _free_id(db, table, id):
    while db.scalar(f"select 1 from main.{table} where id = ?", id):
        id += 1
    return id


def _touched_on_mac(db, note):
    """Whether the Mac edited or studied a note after the last exchange."""
    for table, columns, key in (("notes", NOTE, "id"), ("cards", CARD, "nid")):
        names = ", ".join(columns)
        if db.scalar(f"select count() from (select {names} from main.{table} where {key} = ? "
                     f"except select {names} from base.{table} where {key} = ?)", note, note):
            return True
    return False


def _merge_note(mine, theirs, old):
    if not mine["mid"] == theirs["mid"] == old["mid"]:
        raise MergeRefused("A note got another note type.")
    newer = theirs if theirs["mod"] > mine["mod"] else mine
    fields = [side["flds"].split("\x1f") for side in (mine, theirs, old, newer)]
    if len({len(f) for f in fields}) > 1:
        raise MergeRefused("A note has a different number of fields on each side.")
    merged = {name: _pick(mine[name], theirs[name], old[name], newer[name]) for name in NOTE}
    merged["flds"] = "\x1f".join(_pick(*values) for values in zip(*fields))
    a, b, c = (set(side["tags"].split()) for side in (mine, theirs, old))
    tags = sorted((a | b) - (c - a) - (c - b), key=str.lower)
    merged["tags"] = f" {' '.join(tags)} " if tags else ""
    merged["mod"] = max(mine["mod"], theirs["mod"])
    return merged


def _merge_cards(db, moved_decks, moved_notes, layouts):
    """Returns {phone card id: Mac card id} for new cards that got another id."""
    moved = {}
    for id in _changed(db, "cards", CARD):
        theirs, mine, old = (_row(db, side, "cards", CARD, id) for side in ("phone", "main", "base"))
        theirs["did"] = moved_decks.get(theirs["did"], theirs["did"])
        positions = layouts.get(db.scalar("select mid from phone.notes where id = ?", theirs["nid"]), (0, None))[1]
        if positions is not None:
            if theirs["ord"] not in positions:
                continue  # The Mac removed this card from the note type.
            for card in filter(None, (theirs, old)):
                card["ord"] = positions[card["ord"]]
        if not old:
            theirs["nid"] = moved_notes.get(theirs["nid"], theirs["nid"])
            twin = db.scalar("select id from main.cards where nid = ? and ord = ?", theirs["nid"], theirs["ord"])
            theirs["id"] = moved[id] = twin or _free_id(db, "cards", id)
            mine = _row(db, "main", "cards", CARD, twin) if twin else None
            if mine and _last_review(db, "phone", id) <= _last_review(db, "main", twin):
                continue
            if mine:
                theirs["did"], theirs["odid"], theirs["odue"] = mine["did"], mine["odid"], mine["odue"]
        elif mine:
            theirs = _merge_card(mine, theirs, old, *(_last_review(db, side, id) for side in ("main", "phone", "base")))
        elif not db.scalar("select 1 from main.notes where id = ?", theirs["nid"]):
            _write(db, "notes", _to_mac_layout(_row(db, "phone", "notes", NOTE, theirs["nid"]), layouts))
        if theirs != mine:
            _write(db, "cards", theirs)
    for id in _deleted(db, "cards"):
        if _row(db, "main", "cards", CARD, id) == _row(db, "base", "cards", CARD, id):
            _delete(db, "cards", id, CARD_GRAVE)
    return moved


def _last_review(db, side, card):
    return db.scalar(f"select max(id) from {side}.revlog where cid = ?", card) or 0


def _merge_card(mine, theirs, old, my_review, their_review, old_review):
    if mine["odid"] or theirs["odid"]:
        # In a filtered deck the schedule and the deck only make sense together.
        return theirs if mine == old else mine
    newer = theirs if theirs["mod"] > mine["mod"] else mine
    merged = {name: _pick(mine[name], theirs[name], old[name], newer[name]) for name in CARD}
    if max(my_review, their_review) > old_review:
        source, other = (theirs, mine) if their_review > my_review else (mine, theirs)
    elif all(mine[name] == old[name] for name in SCHEDULE):
        source, other = theirs, mine
    elif all(theirs[name] == old[name] for name in SCHEDULE):
        source, other = mine, theirs
    else:
        source, other = newer, mine
    merged.update({name: source[name] for name in SCHEDULE})
    if other["queue"] == SUSPENDED != old["queue"]:
        merged["queue"] = SUSPENDED
    merged["mod"] = max(mine["mod"], theirs["mod"])
    return merged


def _merge_reviews(db, moved_cards):
    names = "ease, ivl, lastIvl, factor, time, type"
    # Two reviews in the same millisecond are two reviews: move the second one.
    for id, cid in db.all("select id, cid from phone.revlog where id not in (select id from base.revlog) order by id"):
        new_id = id
        cid = moved_cards.get(cid, cid)
        while owner := db.scalar("select cid from main.revlog where id = ?", new_id):
            if owner == cid:
                break  # Already here, from an exchange that was cut off.
            new_id += 1
        if owner:
            continue
        db.execute(f"insert into main.revlog (id, cid, usn, {names}) select ?, ?, -1, {names} from phone.revlog where id = ?",
                   new_id, cid, id)
    # A card studied on the side that deleted it keeps the other side's schedule
    # but has reviews of both. Its last review time has to match them, or Anki's
    # database check repairs it and forces a full AnkiWeb sync.
    for cid in db.list("select distinct cid from main.revlog where id not in (select id from base.revlog)"):
        last = db.scalar("select max(id) / 1000 from main.revlog where cid = ? and ease between 1 and 4 "
                         "and (type != 3 or factor != 0)", cid)
        db.execute("update main.cards set data = json_set(data, '$.lrt', ?), usn = -1 "
                   "where id = ? and type != 0 and json_extract(data, '$.lrt') is not ?", last, cid, last)


def _tidy_decks(db):
    """Every card has a deck, every subdeck a parent, and decks that the phone
    deleted go once they are empty."""
    for column in ("did", "odid"):
        for id in db.list(f"select distinct {column} from main.cards where {column} != 0 and {column} not in (select id from main.decks)"):
            side = "phone" if db.scalar("select 1 from phone.decks where id = ?", id) else "base"
            name = db.scalar(f"select name from {side}.decks where id = ?", id)
            same_name = db.scalar("select id from main.decks where name = ?", name)
            if same_name:
                db.execute(f"update main.cards set {column} = ?, usn = -1 where {column} = ?", same_name, id)
                continue
            db.execute("insert into main.decks (id, name, mtime_secs, usn, common, kind) "
                       f"select id, name, mtime_secs, -1, common, kind from {side}.decks where id = ?", id)
            db.execute("delete from main.graves where type = ? and oid = ?", DECK_GRAVE, id)
    for id in _deleted(db, "decks"):
        unchanged = db.scalar("select m.name = b.name and m.kind = b.kind from main.decks m join base.decks b using (id) where id = ?", id)
        name = db.scalar("select name from main.decks where id = ?", id)
        children = db.scalar("select count() from main.decks where substr(name, 1, ?) = ?", len(name) + 1, name + "\x1f")
        if unchanged and not children and not db.scalar("select count() from main.cards where did = ? or odid = ?", id, id):
            _delete(db, "decks", id, DECK_GRAVE)
    for name in db.list("select name from main.decks"):
        parts = name.split("\x1f")
        for depth in range(1, len(parts)):
            parent = "\x1f".join(parts[:depth])
            if not db.scalar("select 1 from main.decks where name = ?", parent):
                # A copy of the Default deck, which always exists.
                db.execute("insert into main.decks (id, name, mtime_secs, usn, common, kind) "
                           "select (select max(id) + 1 from main.decks), ?, mtime_secs, -1, x'', kind from main.decks where id = 1", parent)


def _pick(mine, theirs, old, newer):
    if mine == old:
        return theirs
    return mine if theirs == old else newer


def _changed(db, table, columns):
    """Rows the phone added or changed."""
    names = ", ".join(columns)
    return db.list(f"select id from (select {names} from phone.{table} except select {names} from base.{table}) order by id")


def _deleted(db, table):
    """Rows the phone deleted and the Mac still has, subdecks first."""
    return db.list(f"select id from main.{table} where id in (select id from base.{table}) "
                   f"and id not in (select id from phone.{table}) order by {'name desc' if table == 'decks' else 'id'}")


def _row(db, side, table, columns, id):
    row = db.first(f"select {', '.join(columns)} from {side}.{table} where id = ?", id)
    return dict(zip(columns, row)) if row else None


def _write(db, table, row):
    names, marks = ", ".join(row), ", ".join("?" * len(row))
    db.execute(f"insert or replace into main.{table} ({names}, usn) values ({marks}, -1)", *row.values())
    kind = NOTE_GRAVE if table == "notes" else CARD_GRAVE
    db.execute("delete from main.graves where oid = ? and type = ?", row["id"], kind)


def _delete(db, table, id, kind):
    db.execute(f"delete from main.{table} where id = ?", id)
    db.execute("insert or replace into main.graves (oid, type, usn) values (?, ?, -1)", id, kind)
