# Ranvier for the Mac

Anki for the Mac, in the version the phone app is built on, with the phone's
engine and look. It is an app of its own: its cards live in
`~/Library/Application Support/Ranvier`, never in Anki's folder, and it can be
installed next to Anki.

What it adds to Anki:

- **RWKV next to FSRS.** *Tools → FSRS or RWKV* compares both on your past
  answers and downloads the network when you ask for it. Where RWKV is better, it
  sets the dates of the cards you answer. It is tested again every day, and FSRS
  takes over if it falls behind. Card Info shows what each of them expects.
- **The look of the phone app**, light and dark, from the same theme file.
- **Due today** with the time it should take, streak and a year of activity.
- **Finish This Deck**: the study time that is left, and the day you are done.
- **Optimizing FSRS learns from suspended cards too**, as on the phone.
- **A quicker browser for big collections** (`ranvier/speed.py`): the list of tags
  opens and filters without long freezes, and more of the collection stays in
  memory. The pages of the main window share one process, which saves memory.

Everything else is Anki, including sync, the browser and add-ons. Anki's own
update check is switched off, because an update would replace this app by Anki.

The features of the phone that are not here: Your Session, Question Banks, the
exam plan, the radar of medical systems, Decks for Today and the dictionary.

## How it is made

| Path | What |
|---|---|
| `ranvier/` | Python that wraps parts of Anki while it starts, and the style sheets |
| `rust/` | The phone's engine calls as a service of Anki's backend |
| `patches/` | The few lines of Anki that cannot be changed from outside |
| `icon/` | The app icon, made by `make.py` from the phone's |
| `tests/` | The engine and the whole app, on collections made for the test |

Inside `ranvier/`, each of these has one owner:

| File | What only it knows |
|---|---|
| `wrap.py` | How to change a part of Anki. A part that is gone is an error |
| `engine.py` | How to ask the phone's engine, and where the network lies |
| `study.py` | How the numbers on the screens are counted |
| `latest.py` | The numbers read last, which go when the profile closes |
| `page.py` | How a card on a page looks, and which click belongs to which screen |

`home.py`, `deck.py`, `review.py`, `card.py` and `duel.py` are the screens, on top
of these.

`scripts/build-mac-app.sh` fetches the version of Anki that `anki-upstream/`
points to, applies the patches, copies the rest in and builds the app. It needs
rustup, ninja and uv, and about 15 GB:

```bash
scripts/build-mac-app.sh test   # build and run the tests
scripts/build-mac-app.sh        # build/mac-app/Ranvier.app
```

`BUILD_DIR` puts the build on another disk.

## A new version of Anki

Move `anki-upstream/` to it, or try it first with `ANKI_REF=<tag>`. The build
stops if a patch no longer applies and names it. The app does
not start if a part of Anki that the Python changes is gone, and names it, so the
tests show it at once.

## Limits

- The app is not signed by a registered developer. On another Mac than the one
  that built it, macOS asks before it opens.
- The RWKV network is for personal use and research, so it is not in the app.
- Add-ons that draw the deck list or the answer buttons themselves replace ours.

Anki is by Ankitects Pty Ltd and contributors, licensed AGPL-3.0-or-later, and so
is this app.
