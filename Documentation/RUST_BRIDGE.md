# The Rust bridge

How Swift talks to the Anki engine. The layer map is in
[ARCHITECTURE.md](ARCHITECTURE.md); the step-by-step recipe for surfacing a new
method lives in [`Sources/AGENTS.md`](../Sources/AGENTS.md), beside the code.

## Four C functions

The entire bridge surface, declared in `anki-bridge-rs/src/lib.rs`:

| Function | Purpose |
|---|---|
| `anki_open_backend(path, lang)` | Open a collection at the given path, returns a handle |
| `anki_run_method(handle, service, method, input, input_len, output, output_len)` | Run an RPC method |
| `anki_free_response(ptr, len)` | Free a response buffer allocated by Rust |
| `anki_close_backend(handle)` | Close the collection and free the handle |

Adding a fifth symbol is a last resort — prefer a new service/method pair routed
through `anki_run_method`.

## Protobuf serialization

```
Swift request struct
    │
    ▼  .serializedData()
Raw bytes (Data)
    │
    ▼  C FFI: anki_run_method()
Rust deserializes → executes → serializes response
    │
    ▼  Raw bytes back to Swift
Response struct
    │
    ▼  init(serializedBytes:)
Swift response struct
```

Every call encodes protobuf, passes bytes through C, and decodes protobuf. No
Objective-C, no Swift-Rust interop crates — just C and bytes.

## Service and method dispatch

The backend exposes services identified by numeric IDs, in two layers:

- **Backend services** (odd IDs: 1, 3, 7, 13, 25, 27, 29, 41) handle
  backend-level operations — open collection, sync — and delegate the rest to
  collection services.
- **Collection services** (even IDs) handle collection-level operations: search,
  scheduling, stats.

A backend service prepends its own methods before delegating, so a method's
index differs between the two layers — `getQueuedCards` is method 3 on
`BackendSchedulerService` (13) and method 0 on `CollectionSchedulerService` (12).
Address everything through the backend table. `CollectionService` (2) in
particular is never dispatched over the FFI at all; its methods arrive through
`BackendCollectionService` (3).

`Sources/AnkiProtoBridge/ServiceCatalog.swift` holds every ID this app uses,
mirroring the generated `backend.rs` upstream. It is the source of truth, and
this document deliberately does not copy it — a table of numbers duplicated into
prose goes stale without anything failing.

## App-only RPCs

Service 200 is ours rather than upstream's, for work upstream has no RPC for:
today, finding notes that share a first field, adding the progress of another
copy of the collection or of a deck file, reading every card and answer for
the statistics by medical system, testing on past answers whether systems and
topics would help FSRS, measuring how long cards take, and running RWKV.
`anki-bridge-rs/src/aux.rs` dispatches it before a call reaches the engine's own
router, and the wire format is JSON via `serde` rather than protobuf, so there is
no `.proto` involved. Only the RWKV states come back as Anki's own
`SchedulingStates`.

### memory-layers

`memory-layers/` is a crate of its own: memory in three layers (system, topic,
card) on top of FSRS, and the test of it on past answers (`trial.rs`). It also
runs the RWKV network (`rwkv.rs`) and compares it with FSRS (`duel.rs`). It depends only on the
`fsrs` crate. Copy nothing into it from `anki-upstream/` or from Amgi, so that it
stays free to use in other apps. `memory_trial.rs` and `rwkv.rs` in
`anki-bridge-rs/src/` turn the study log into its input. It builds on any computer:

```bash
cargo test --release --manifest-path memory-layers/Cargo.toml
```

`rwkv.rs` is written from the integration manual of
[JSchoreels/anki-rwkv](https://github.com/JSchoreels/anki-rwkv) (MIT). The weights
of the network are for personal use and research only. Never add them to this
repository or to a build: `RwkvWeightsClient` downloads one pinned version, checks
its SHA-256, and keeps it in the app's own folder.

### The study log

`anki-bridge-rs/src/study_log.rs` is the only place that reads the table `revlog`
of the open collection. It decides what counts as an answer, what is cramming, and
where the history of a card starts. The statistics, both tests, RWKV and the study
time ask it, so they cannot disagree about the user. Add a new question there
instead of a new query. Merging the logs of two collections is separate:
`progress.sql` does that.

### RWKV at work

`anki-bridge-rs/src/rwkv.rs` keeps one replay of all past answers while the app
runs. It follows the answers of the day, also when one is undone, and starts over
on a new day or when the past changed, as after a sync or when a deck gets another
date for "Ignore reviews before a date". Then RWKV has to pass both tests in
`duel.rs` again. The pass rule is fixed: do not tune it.

Going through all answers takes seconds. `memory-layers/src/walk.rs` therefore saves
the network's memory as it was three days ago, with its past guesses, and the next
start goes on from there with the same result to the last bit. The file is
`rwkv-memory.bin` beside the collection. It only counts if the answers it has seen
are exactly the first ones of today's log, seen by the same network; else all of
them are gone through again. Count `VERSION` up when the network learns, guesses or
is saved another way. The file can be deleted at any time and is not backed up.

`startRwkv` and `engineDuel` bypass the lock of `AnkiBackend`, so the app stays
usable meanwhile. `RwkvEngine` in `AnkiClients` tries again if a sync closes the
collection in between.

`SchedulerClient` asks it for the states of a card before the card is answered.
It returns nothing while RWKV does not set the date: before the replay is ready,
when the test of the dates is not passed, when it does not know the card's past, or
when FSRS is off in the deck options. No card ever waits for a replay.

With such a date the card gets the number of its answers under the key `rwkv` in
Anki's custom data. As long as that number fits, RWKV set the date, which Card Info
shows. An answer on another device changes the number, so it needs no clearing.

`scripts/patches/anki-other-intervals.patch` is the seam in the engine. It hands
Anki's scheduler other days than those of FSRS, for the desired retention of the
deck and before learning steps, the maximum interval, fuzz, load balancing and Easy
Days apply. "Reschedule cards on change" gets its days the same way: `run_upstream`
puts them ready before it passes `UpdateDeckConfigs` on. The build script applies
the patch to `anki-upstream/`, like the others. The review orders by retrievability
and the simulator still use FSRS.

### Optimizing FSRS

Anki fits the FSRS weights to cards that are not suspended. Someone who suspends
what they are done with would lose most of their answers that way, so
`anki-optimize-suspended.patch` drops this for "Optimize All Presets", and
`DeckConfigModel.optimizerSearch` for a single preset. A search set in the preset
still wins. Anki on the Mac keeps its own default; [Ranvier for the Mac](../mac-app/README.md)
has both buttons changed.

### Sessions in a planned order

Your Session and the weak topics decide which card comes when. Anki sorts a
filtered deck by itself, without an order for a given list, and mixes new cards in
evenly. `scripts/patches/anki-listed-order.patch` makes the queue follow the list
when a filtered deck asks for nothing but cards by number (`cid:3,1,2`) in the
order "added", which is what `FilteredSearch.Order.listed` sends. The list is part
of the deck, so the order holds after a pause and after a rebuild. Other filtered
decks are as in Anki. Anki on the Mac shows such a deck in its own order.

## Build pipeline

```
anki-bridge-rs/
├── src/lib.rs          — C FFI exports
├── src/aux.rs          — app-only JSON RPCs (service 200)
├── src/study_log.rs    — reads past answers, for all of those below
├── src/memory_trial.rs — the study log as input for the test of the layers
├── src/rwkv.rs         — RWKV against FSRS, the dates it sets, what it knows of a card
├── src/times.rs        — how long each kind of card takes the user
├── src/finish.rs       — how long a deck takes until its last new card
├── Cargo.toml          — depends on the vendored anki-upstream/rslib
└── targets:
    aarch64-apple-ios              (device)
    aarch64-apple-ios-sim          (simulator)
    aarch64-apple-watchos-sim      (watch simulator, -Z build-std on nightly)
```

`scripts/build-xcframework.sh` compiles each target, wraps each `cdylib` in an
`AnkiRustLib.framework`, and packages them into `AnkiRustLib.xcframework`, which
Tuist links through an `.xcframework` dependency in the repository-root `Project.swift`.

The framework is **dynamic** on purpose. A static archive's symbols are
invisible to XCPreviewAgent's JIT, which broke every package-target SwiftUI
preview that transitively reached `AnkiBackend` with `JITError: Symbols not
found: [_anki_open_backend, …]`. Do not switch `crate-type` back to `staticlib`.

The watchOS slice is arm64-only, so watch builds need `ARCHS=arm64`; the default
multi-arch simulator build fails to link x86_64.

`scripts/generate-protos.sh` runs `protoc --swift_out` against the 25 `.proto`
files under `anki-upstream/proto/anki/` to produce Swift types in
`Sources/AnkiProto/`.

`anki-upstream/` is a submodule pinned to the `26.11` tag. Do not move it
without coordinating: the generated protos and the service/method IDs are tied
to that revision.
