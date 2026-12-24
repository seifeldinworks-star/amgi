# Mac add-on

Lets Ranvier and Anki on the Mac exchange study progress. The Mac keeps syncing
with AnkiWeb as before; Ranvier never contacts AnkiWeb.

## Install

    cd mac-addon/amgi_sync && zip -r ../../build/amgi_sync.ankiaddon . -x '*__pycache__*'

Open the file with Anki and restart Anki. Tools > Ranvier Sync adds and removes
phones. Works on macOS only.

The add-on used to be called Amgi Sync. Its package is still `amgi_sync`, so the
new file replaces the old add-on and keeps the paired phones.

## How a sync goes

1. The phone sends its collection over the local network. Anki must be open.
2. Anki makes a backup, merges the phone's work and sends the result back.
3. The phone replaces its collection with the result.
4. Both exchange the images and sounds that one of them lacks.

The Mac keeps the copy the phone has and the one it was last sent. The next
merge compares both sides with that copy, which a mark in the collection names.
If an answer is lost, the phone sends its work again and nothing is counted
twice.

On the first sync, or after either side went back to an older backup, there is
no such copy. Then nothing is deleted, and the newer version of each card wins.

A sync is refused while another Anki window or dialog is open, because it could
save what it showed before the sync.

| Request | Body | Answer |
|---|---|---|
| `POST /v1/pair` | `{"name", "proof"}` | `{"id", "token", "proof"}` |
| `POST /v1/sync/blocks` | | The SHA-256 of every 16 KB block of the copy the phone was last sent, one after another |
| `POST /v1/sync` | How the closed collection file differs from that copy | How the merged collection differs from the phone's file |
| `POST /v1/media/list` | | `[[name, size, time changed], ...]` |
| `POST /v1/media/hash` | `[name, ...]` | `{name: SHA-1}` |
| `POST /v1/media/get` | `[name, ...]` | A list as above on one line, then the contents of the files |
| `POST /v1/media/put` | The same | `{}` |

Differences are `{"size", "sha256", "blocks": [index, ...]}` on one line, then
the contents of those blocks. Size and hash are those of the whole file.

All but the first take `Authorization: Bearer <token>`. Errors are
`{"reason", "message"}`.

## Security

Connections use TLS with a certificate made on the Mac. Pairing takes a
one-time code of 80 random bits that is never sent. Each side sends an
HMAC-SHA256, keyed with the code without dashes, of these lines:

- Phone: `phone`, the certificate's SHA-256 in hex, the phone's name.
- Mac: `mac`, the certificate's SHA-256 in hex, the phone's id, the token.

The phone must check the Mac's proof and then accept only that certificate.
Tokens are stored hashed. Only private network addresses are answered.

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
| Either side went back to an older backup | The other side's work comes back |
| A preference changed on both | The newer change |
| An image or sound changed on both | The newer file |

An image or sound deleted on one side stays on the other.

## Deck files

Anki's own import leaves the progress of cards you already have as it is. With
the add-on, Anki first asks whether to use the newest progress of the `.apkg`
file and your collection, makes a backup and then opens its normal import. Ranvier
does the same with the same rules, in `amgi_sync/progress.sql`:

- All reviews of both are kept, and the side that studied a card last sets its
  schedule. Today's reviews count toward the daily limits.
- A card in a filtered deck only gets the reviews.
- A file exported without scheduling information changes no progress. In Anki,
  tick "Include scheduling information" when you export.

## Tests

    uv run --python 3.13 --with anki==26.9.4 --with truststore --with pytest pytest mac-addon/tests
