# Changelog

Notable changes per release. For everything else, see the
[commit log](https://github.com/antigluten/amgi/commits/main).

Versions are `0.MINOR.PATCH` until 1.0: a minor release carries features, a
patch release carries fixes only.

## Unreleased

The engine moves from Anki `26.05` to `26.11`, with the FSRS version official
Anki 26.11 ships (`fsrs` 6.6.2, was 5.2.0).

- The app is now called Ranvier. Cards, reviews, settings, widgets, logins and the
  pairing with the Mac stay as they are. The Mac add-on is now called Ranvier Sync.
- Feat: sync cards, progress, preferences, images and sounds with Anki on the
  Mac over Wi-Fi. Needs the add-on in `mac-addon/`. On iOS 26 the copy goes on
  after you leave the app or lock the phone.
- Feat: a test on your past reviews of whether FSRS would predict your memory
  better if it knew your weak systems and topics. It changes no card and no date.
- Feat: FSRS or RWKV compares both on your past answers. Where the RWKV network
  is better, it takes over: for what you know now, and for the next date of
  every card you answer in the app. You download it once. It is tested again
  every day, and FSRS takes over if it falls behind. It keeps what it learned, so
  it is ready at once when the app opens, and nothing waits for it.
- Feat: FSRS or RWKV shows how often the promises behind the dates came true. The
  forgetting curves in Statistics come from RWKV where it sets the dates.
- Feat: Your Session on the Study tab. Say how many minutes you have, and Ranvier
  fills them: due and forgotten cards, the cards of questions you got wrong, and
  new high-yield cards last. Suspended cards come back a session at a time.
- Feat: Decks for Today. Choose which decks, or subdecks, count as due in
  Library and Study, from the Library menu or Settings. Your Session, the study
  reminder and the "All Decks" widget keep to them too.
- Feat: a question you got wrong asks whether you were sure. The cards of such
  mistakes come before those of the others.
- Feat: a deck file brings its study progress to cards you already have, on the
  phone and, with the add-on, in Anki on the Mac. It asks first.
- Feat: Question Numbers lists the UWorld and AMBOSS questions behind a deck, a
  search or selected notes, and copies them in portions for a test there.
- Feat: Question Banks on the Library: paste the questions you solved, or get the
  next ones for the cards you have studied.
- Feat: a search copied from AMBOSS, or pasted question numbers, list their
  cards. Tick the ones you want, unsuspend them in one tap, and move them to
  another deck if you like.
- Feat: Settings says how the AnKing deck gets here from AnkiHub, and a card
  from there opens its AnkiHub page.
- Feat: open `.apkg` and `.colpkg` files from Files, AirDrop or a share sheet.
- Feat: Custom Study for forgotten cards, studying ahead, new cards, leeches,
  one tag, or a cram of everything you started.
- Feat: an exam plan turns an exam date into new cards a day.
- Feat: Library, Study and the deck page say how long the waiting cards take,
  from the time that really passes between your answers. While you study, the
  time left counts down with every card.
- Feat: the deck page says how long it takes to finish the whole deck, with the
  reviews on the way, and on which day you are done. You choose how many days a
  week you study it. It counts from what you know of its cards, has an answer from
  the first day, and moves to your own pace, also after a long break.
- Fix: Optimize Weights and Optimize All Presets learn from suspended cards too.
  Someone who suspends what they are done with lost most of their answers.
- Feat: Ranvier for the Mac: Anki with the engine and the look of the phone app,
  as an app of its own next to Anki. You build it yourself, see `mac-app/`.
  Its browser is quicker on big collections, above all the list of tags.
- Feat: a weekly streak freeze and an optional daily study reminder.
- Feat: Statistics answer in plain sentences, with a memory ring, a forgetting
  curve, a study clock and a radar of the medical systems.
- Feat: decks in the Library list and the Study tab are cards in the deck's
  colour, with one total and named counts.
- Feat: coloured icons in the tab bar, Library, Statistics and Settings.
- Feat: What to Improve shows rings, bars and tiles with an icon for each medical
  system, and says what every list is based on.
- Feat: high-yield topics never seen, for Step 1, Step 2 and Step 3.
- Fix: high yield counts the AnKing levels 1 and 2. It counted 1 and 3.
- Fix: deleting a filtered deck, such as Custom Study, no longer says that its
  cards are deleted. They go back to their own decks.
- Fix: pictures now show on cards drawn by the native renderer.
- Fix: a tap on the "All Decks" widget opens the Study tab, not a finished
  session of 0 cards.
- Feat: the cards are backed up by themselves, as often as you choose, with your
  own numbers of daily, weekly and monthly copies.
- Fix: a download from the sync server that replaces the cards on the phone keeps
  a copy of them first. Without the copy it does not start.
- Feat: Card Info shows a card's dates, its FSRS and RWKV numbers, its forgetting
  curve, which of the two set its date, and every answer, from the study screen and
  from Browse.
- Feat: rate a card with swipes and taps, each with an action you choose. Off
  until you turn it on under Settings, Review Behavior.

## 0.2.0 — 2026-09-19

Two things that were quietly broken got fixed: media sync now waits for the
engine to report completion instead of firing and forgetting, and collection
maintenance is addressed through the service the FFI actually dispatches. The
rest is reach and polish — Shortcuts and Siri actions, a streak card, duplicate
detection in the browser, decks as a grid, keyboard control in the reviewer, and
a Human Interface Guidelines pass over the deck, settings and review screens.

No collection format change — the engine is still Anki `26.05`, the same as
0.1.0, so a collection opened in 0.2.0 stays readable by 0.1.0.

### Studying

- Feat: rate, reveal and undo a card from a hardware keyboard, with the
  typed-answer field surviving the reveal.
- Feat: deck import shows progress while it runs instead of an alert once it is
  over.
- Fix: undo no longer borrows the deck-finished haptic.
- Fix: the reviewer releases its audio session when it closes.
- Fix: a deck counts as empty by its card total, not by today's queue, so an
  all-suspended deck no longer claims to be finished.

### Decks

- Feat: the library lists decks as rows or as a grid.
- Feat: HIG pass on deck detail and deck options — semantic toolbar placements,
  real alert titles, confirmations separated from plain alerts.
- Feat: the library toolbar is Sync, New Deck and a More menu, instead of four
  unlabelled icons.

### Notes

- Feat: find duplicate notes that share a first field, through an app-only RPC
  (service 200) rather than Anki's `dupe:` operator, which only answers "who
  else has *this* value".
- Feat: clear unused tags from the tag manager.
- Feat: the image-occlusion editor stores the fitted image rather than the
  camera original.
- Fix: a warning before discarding an unsaved note.
- Fix: a failed browse load offers a retry instead of asking for a pull that
  does nothing.

### Reader

- Feat: both web views share one tap-to-lookup extractor, so a lookup in the
  reviewer behaves exactly like a lookup in the reader.
- Feat: redesigned continue-reading ribbon and cover placeholder.
- Fix: lookups start at the tapped character and honour the configured scan
  length; ruby annotations are no longer tokenized.

### Sync

- Feat: media sync polls the engine for completion instead of firing and
  forgetting, and shows the engine's own progress text. The proto progress
  fields are localized display lines with no numbers to parse, so the previous
  code showed "Syncing media 0/0" for an entire download
  (PR #27, thanks to [@myaumura](https://github.com/myaumura)).
- Fix: a profile switch waits for cancellation before swapping the collection.
- Fix: a failed reopen after a `.colpkg` export is surfaced rather than
  swallowed.

### Statistics

- Feat: a streak card at the top of the dashboard — current streak against the
  same point last month.
- Feat: every chart carries a VoiceOver summary instead of being an unlabelled
  image.

### Beyond the phone

- Feat: Shortcuts and Siri actions — study a deck, sync the collection, ask how
  many cards are due. Available from Shortcuts, Spotlight and voice.

### Appearance

- Feat: a four-step welcome tour on first run, skippable at any point.
- Fix: every bundled palette meets WCAG AA contrast, with a test that fails if a
  future palette does not.

### Under the hood

- Change: package targets dropped the `Amgi` prefix — `AmgiTheme` is `Theme`,
  `AmgiCharts` is `StatsCharts`, `AmgiAppCore` is `AppCore`. Module names only;
  no API behaviour changed.
- Change: `AmgiApp.xcodeproj` is no longer tracked. It is generated from
  `AmgiApp/project.yml`, so run `xcodegen generate` after cloning.
- Change: the guides are split by domain under `Documentation/`, and each
  package carries an `AGENTS.md` describing the rules it enforces.
- Fix: collection maintenance ops are addressed through the backend service;
  `CollectionService` (2) is never dispatched over the FFI.
- Fix: findings from an audit of the staged tree — a reload race in the
  duplicates view, an unguarded `postMessage`, temp `.apkg` cleanup, and
  collection open-path ordering.

## 0.1.0 — 2026-09-02

Adopted `0.MINOR.PATCH` versioning and pinned the engine to Anki `26.05`
(from `25.09.2`). A long correctness and performance pass: blocking engine calls
moved off the main thread, reviews and writes stopped being lost silently,
startup became recoverable, and sync endpoints, card navigation and occlusion
mask serialization were hardened. Adds suspend/bury, per-deck limit extension,
and honest loading states across review, sync and stats.

## 0.0.5 and earlier — 2026-07-27 and before

Foundation: the Rust engine bridge, sync (including self-hosted servers), FSRS
scheduling, the EPUB reader with offline dictionary lookup, image occlusion, the
card template editor, multi-theme support, widgets and the watchOS app. See the
[release history](https://github.com/antigluten/amgi/releases).
