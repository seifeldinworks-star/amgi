# Features

What Ranvier does today. For how it is put together, see [ARCHITECTURE.md](ARCHITECTURE.md).

## Studying

- **FSRS scheduling** — the official Rust FSRS engine, not a reimplementation. Ratings, intervals, and review history are computed by the same code as Anki Desktop. If you download RWKV and it proves better on your past answers, it sets the next dates instead, in every deck. The deck options count as before: desired retention (also for one deck), learning steps, maximum interval, fuzz, Easy Days, "Ignore reviews before a date" and "Reschedule cards on change".
- **Review session** — Again/Hard/Good/Easy with the next interval printed on every button, session progress, rating toast with auto-advance, native typed-answer field, tap-to-play audio, and undo.
- **Keyboard control** — rate, reveal, and undo from a hardware keyboard, with the typed-answer field staying up across the reveal.
- **Swipes and taps** — four swipes and three tap zones on the card, each with an action you choose: a rating, undo, replay, edit, card info, bury or suspend. Off by default. A card that scrolls keeps its scrolling, and links, hints and selected text keep their touches.
- **Dual card rendering** — the Rust template engine renders cards exactly like desktop clients. Simple cards are auto-detected and drawn by a native SwiftUI renderer; complex cards fall back to a sandboxed WebKit host. A per-card chip shows which path is active, and the render mode can be pinned per template.
- **MathJax and audio** — formula rendering and card audio playback in both renderers.
- **Today view** — an aggregate "due now" screen across every deck, with an up-next queue ordered by workload.
- **Decks for Today** — turn decks or subdecks off, and their cards no longer count as due on the Library and Study tabs, in Your Session, in the study reminder and on the widget for all decks. They stay in the Library and can be studied from there. Studying a deck always brings its subdecks, so once a subdeck is off, only the subdecks left on count, not the cards that lie directly in the deck above them. A new deck starts on. The choice is kept for each profile on this device and changes no card.
- **Card info** — when a card was added, first and last studied and is due, its FSRS difficulty, stability and chance of recall, and every answer it ever got. On the study screen for this card and the one before, and in the browser.

## Decks

- **Hierarchical deck tree** — recursive expand/collapse with new/learning/review count badges on every node, as a list or a grid.
- **Deck detail** — per-deck counts, retention, average cards/day, mature card count, and subdeck breakdown.
- **Per-deck study options** — FSRS weights editor with simulator and optimizer (which, unlike Anki, also learns from suspended cards), preset CRUD, Easy Days, bury rules, review timer, auto-advance.
- **Custom study** — a session of forgotten cards, cards due in the next days, new cards, leeches, one tag, or everything you started. It shows how many cards match before you start, and says whether your answers change the schedule.
- **Exam plan** — an exam date and a deck give the new cards needed each day, with days kept at the end for reviews only. Suspended cards are not counted, and one tap sets the daily limit.
- **Time estimate** — how long the waiting cards should take, from the time that really passed between your own answers. A pause of more than two minutes does not count, and the latest study days count most. New, learning and review cards each have their own time, and a new user starts with typical ones. During a review the time left stands under the card counter. It goes down with every card, stands still while you are away, and follows the pace of the session.
- **Finish this deck** — on the deck page, how long it takes until the last new card is learned, with every review on the way, and the day you are done at the deck's daily limit. You choose how many days a week you study the deck; it starts with your days of the last four weeks. The reviews are counted from the state of each card, the time from your own speed, and a new user starts from a typical one. The latest days count most, so it follows you after a long break. It shows the range that held for about half of the 889 people it was checked on. Suspended cards are left out.
- **Limits and filtered decks** — extend today's new-card and review limits per deck, and rebuild or empty a filtered deck to return its cards to their home decks.
- **Import** — `.apkg` and `.colpkg` import, including from Files, AirDrop and share sheets, with progress and a way to stop. The learning progress inside a package is an option; if it has other progress for cards you already have, Ranvier asks whether to use the newest of both. Big files are read in place instead of copied first.

## Notes

- **Browser** — search the whole collection with Anki search syntax, deck filter chips (a top-level deck includes its subdecks), tag chips, sorting, and lazy-loaded results.
- **Editor** — rich field editing with accurate field names pulled from the Rust notetype RPC; multi-select for batch operations.
- **Tags** — batch tagging from a selection, plus collection-wide tag management.
- **Duplicates** — find notes that share a first field, which is the question Anki's `dupe:` operator does not answer.
- **Question numbers** — the UWorld and AMBOSS questions behind a deck, a search or selected notes, read from AnKing tags. Copy the next 40 for a custom test, mark them as done, and only see the ones left. The other way round, pasted numbers or a search copied from AMBOSS list their cards: tick the ones you want, unsuspend them, move them to a deck, study them. Both are on the Library under Question Banks.
- **Image occlusion** — create and edit occlusion notes with rectangle, ellipse, polygon, and text masks, with reviewer parity with upstream Anki.
- **Card templates** — a full template editor with front/back/styling source editing, live preview, validation, and notetype field management.

## Dictionary

- **Offline lookup** — tap any word on a card for a Yomitan-compatible lookup, with chained popups, search history, and per-dictionary collapsed memory.
- **Text-to-speech** — a speak button that picks a voice from the word's script.

## Sync and accounts

- **Sync with Anki on your Mac** — on the same Wi-Fi, cards, progress, preferences, images and sounds stay the same on both. Needs the [add-on](../mac-addon/README.md), which backs up before every sync. The Mac can keep syncing with AnkiWeb.
- **AnKing deck from AnkiHub** — AnkiHub lets only its own Anki add-on download its decks, so the deck comes over from Anki on a computer, and so do its updates. Settings lists the steps and how many of its notes are here. A card from AnkiHub opens its page there.
- **Optional sync server** — configure a self-hosted or other authorized compatible server for login, incremental sync, full upload/download, media sync, and bidirectional review sync. AnkiWeb is not supported.
- **Safe sync merge** — when local and server collections diverge, merge them (keeping the cards and reviews of both sides) instead of being forced to overwrite one. Destructive choices require explicit confirmation.
- **A copy before a full download** — a download that replaces the cards on the phone saves a copy of them first, and does not start without it.
- **Multi-profile accounts** — isolated collections per profile, a fast picker in the Library toolbar, and per-profile sync credentials and review history.
- **Offline-first** — everything works offline; sync when you have a connection.

## Statistics

- **Dashboard** — four groups: what you remember, how you study, what is coming, and your cards. Each card says its result in one plain sentence. The visuals follow the question: a ring against your FSRS target, 100 dots for what you know now, a forgetting curve, a 24-hour clock, a difficulty gauge, and areas for time.
- **What to improve** — the weakest medical systems and topics, learned cards that are fading, cards you keep forgetting, missed questions, and high-yield topics never seen. Rings and bars show how far each is from 90% remembered. The high-yield list has a tab for Step 1, Step 2 and Step 3: Step 1 uses the ratings of the AnKing team, the later steps use its practice-exam tags. "Based on what?" next to a list says where it comes from. Each topic opens its numbers, its notes, and a study session of the cards that help most. A radar compares the systems.
- **Medical systems and question banks** — retention, recall and coverage for each system, for all of medicine or one exam, and how ready the cards make you for UWorld, AMBOSS and NBME questions. Read from AnKing tags, deck names, and the preset tags you give your own notes. A card counts in every system it serves.
- **Weak system test** — checks on your past reviews whether FSRS would predict your memory better if every answer also taught the topic and the body system of its card. What counts as passing is shown before the result. It changes no card and no date.
- **FSRS or RWKV** — compares FSRS with RWKV, a small neural network trained on the reviews of many Anki users, on your own past answers. What counts as passing is shown before the result, and charts show the difference. Both have to guess before each study day begins. Once RWKV passes, it says how well you know each card in the medical statistics and picks the cards to study there. A second test asks how well it sets dates: at each answer, how likely the card is known when it comes back. Once that passes, RWKV sets the next date of every card you answer in the app. A chart compares what was promised at each answer with how often you did remember. Card Info shows what RWKV expects of a card, its forgetting curve, and which engine set its date. The forgetting curves in the dashboard come from RWKV as well then. Both tests run again every day, and FSRS takes over where RWKV falls behind. Dates your cards already have stay. The network is a download of 1.4 MB, and removing it brings FSRS back. The watch app and other Anki apps keep using FSRS.
- **Your Session** — on the Study tab you say how many minutes you have, and Ranvier fills them. Cards still being learned come first. Then due cards, forgotten ones and the cards of missed questions take turns, starting with the mistakes you had been sure of, so many due cards do not keep the others away. New high-yield cards fill what is left. Forgotten cards that were suspended come back a session at a time. While RWKV proves right about the cards it is at least 95% sure of, such cards can wait in this session, except one in ten as a check, and unless their deck wants a higher retention than that. New cards, due cards and forgotten ones stay within the daily limits of their deck; cards being learned and cards of missed questions always come.
- **Review heatmap** — full-year contribution-style heatmap that auto-scrolls to today, with a streak counter.
- **Streak** — the current streak and the last seven days. One missed day a week can be saved by a freeze.
- **Study reminder** — an optional daily notification that stays quiet once the daily goal is reached.
- **VoiceOver** — every chart is readable as an audio summary, not an unlabelled image.
- **Scoping** — every graph can be scoped to the whole collection or one deck, over Today / 7 days / 1 month / 3 months / 1 year / all time.

## Beyond the phone

- **Home-screen widgets** — small, medium, and large families driven by a precomputed forecast timeline, configurable per deck through AppIntents, with no background refresh required.
- **Word Spotlight** — words from your vocabulary deck on Home and Lock Screen widgets, with configurable rotation, a Next word action, and optional daily local reminders. Opening Ranvier replenishes the two-week schedule; viewing a word does not grade its card.
- **Apple Watch app** — deck list, card review with audio playback, stats, and sync, with the Anki engine running on-device.
- **Shortcuts and Siri** — study a deck, sync the collection, or ask how many cards are due, from Shortcuts, Spotlight, or by voice.
- **Ranvier for the Mac** — Anki itself with the phone's engine and look, next to the normal Anki. You [build it yourself](../mac-app/README.md).

## Maintenance and appearance

- **Guided first run** — a hello, a daily goal, and where your decks come from.
- **Multi-theme system** — Vivid and Muted palettes with Light/Dark/Follow-System, shared with the widgets through an App Group. Every bundled palette meets WCAG AA contrast, and a test keeps it that way.
- **Database tools** — check database, find empty cards, media check, and backups that can be restored, also when the collection no longer opens. A restore keeps a copy of the current collection first.
- **Automatic backups** — the cards and their history are saved when you leave the app, hourly to weekly. Old copies are thinned out to the numbers of daily, weekly and monthly ones you set, which are shared with Anki on the computer. Pictures and sounds are not in them.

## Under the hood

- **Swift 6.2 strict concurrency** — language mode v6, fully actor-isolated, `Sendable` throughout.
- **Rust owns the data** — Swift never touches SQLite. Every read and write goes through the engine's RPC seam.
