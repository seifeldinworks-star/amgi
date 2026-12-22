# Mac add-on

Lets Amgi and Anki on the Mac exchange study progress. The Mac keeps syncing
with AnkiWeb as before; Amgi never contacts AnkiWeb.

Amgi cannot connect to it yet.

## Install

    cd mac-addon/amgi_sync && zip -r ../../build/amgi_sync.ankiaddon . -x '*__pycache__*'

Open the file with Anki and restart Anki. Tools > Amgi Sync adds and removes
phones. Works on macOS only.

## How a sync goes

1. The phone sends its collection over the local network. Anki must be open.
2. Anki makes a backup, merges the phone's work and sends the result back.
3. The phone replaces its collection with the result.

The Mac keeps the copy the phone has and the one it was last sent. The next
merge compares both sides with that copy. If an answer is lost, the phone sends
its work again and nothing is counted twice.

A sync is refused while another Anki window or dialog is open, because it could
save what it showed before the sync.

| Request | Body | Answer |
|---|---|---|
| `POST /v1/pair` | `{"name", "proof"}` | `{"token", "proof"}` |
| `POST /v1/sync` | The closed collection file, or nothing to get a first copy | The merged collection |

`/v1/sync` takes `Authorization: Bearer <token>` and `X-Amgi-Base`, the id of
the copy the phone has. The answer's `X-Amgi-Base` is the id of the new one.
Errors are `{"reason", "message"}`.

## Security

Connections use TLS with a certificate made on the Mac. Pairing takes a
one-time code of 80 random bits that is never sent. Each side sends an
HMAC-SHA256, keyed with the code without dashes, of these lines:

- Phone: `phone`, the certificate's SHA-256 in hex, the phone's name.
- Mac: `mac`, the certificate's SHA-256 in hex, the token.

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
| The Mac went back to an older backup | The merge stops, so the phone keeps its work |

Collection preferences and media files are not exchanged yet.

## Tests

    uv run --python 3.13 --with anki==26.9.4 --with truststore --with pytest pytest mac-addon/tests
