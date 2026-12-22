# Mac add-on

Lets Amgi and Anki on the Mac exchange study progress. The Mac keeps syncing
with AnkiWeb as before; Amgi never contacts AnkiWeb.

So far this holds only the merge (`merge.py`). It is not an installable add-on
yet, and nothing in Amgi uses it.

## What wins

| Case | Result |
|---|---|
| Reviews | All of them are kept |
| One card studied on both | The last answer sets its schedule |
| Suspended on one, studied on the other | Studied, and still suspended |
| Different fields of one note edited | Both edits are kept |
| The same field edited on both | The newer edit |
| Deleted on one, untouched on the other | Deleted |
| Deleted on one, edited or studied on the other | Kept |
| Fields or card types rearranged on the Mac | The phone's notes and cards follow |
| A card in a filtered deck changed on both | The Mac's schedule; reviews of both are kept |
| Existing note type changed on the phone | The merge stops and changes nothing |

Collection preferences and media files are not exchanged yet.

## Tests

    uv run --python 3.13 --with anki==26.9.4 --with pytest pytest mac-addon/tests
