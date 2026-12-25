<h1 align="center">Ranvier</h1>

<p align="center">
  <em>Named after the nodes of Ranvier, the evenly spaced gaps that let a nerve signal travel faster</em>
</p>

<p align="center">
  An open-source, offline-first Anki-compatible iOS flashcard client with sync server support.
</p>

<p align="center">
  <img src="https://img.shields.io/badge/Swift-6.2-F05138?logo=swift&logoColor=white" alt="Swift 6.2">
  <img src="https://img.shields.io/badge/iOS-18%2B-000000?logo=apple&logoColor=white" alt="iOS 18+">
  <img src="https://img.shields.io/badge/watchOS-11%2B-000000?logo=apple&logoColor=white" alt="watchOS 11+">
  <img src="https://img.shields.io/badge/Rust-FFI-DEA584?logo=rust&logoColor=white" alt="Rust FFI">
  <img src="https://img.shields.io/badge/License-AGPL--3.0-blue" alt="AGPL-3.0">
</p>

---

Ranvier is a modified version of [Amgi](https://github.com/antigluten/amgi) by Vladimir Gusev and its contributors, changed since December 2026. It is not affiliated with Amgi or with Anki. Folders, modules and identifiers in the code still say Amgi.

Ranvier wraps the official [ankitects/anki](https://github.com/ankitects/anki) Rust backend via C FFI, giving you a native SwiftUI experience backed by the same battle-tested engine that powers Anki Desktop and AnkiDroid. Sync your decks with a compatible server you configure, study with FSRS scheduling, and keep your review history in perfect sync across all your devices.

## Screenshots

<p align="center">
  <img src="assets/decks.png" width="19%" alt="Library — due-today hero card with streak, and the deck tree with per-state counts" />
  <img src="assets/study.png" width="19%" alt="Study — today's queue across every deck, with an up-next list" />
  <img src="assets/review.png" width="19%" alt="Review — a card showing the next interval on every rating button" />
  <img src="assets/browse.png" width="19%" alt="Browse — Anki search with deck and tag filter chips" />
  <img src="assets/stats.png" width="19%" alt="Statistics — streak, last-month summary, and the future-due forecast" />
</p>

<!--
  Gallery slots. Drop a PNG at the path and add it to the row above.
  assets/lookup.png       — A card with a dictionary lookup popup
  assets/themes.png       — Appearance settings / theme picker
  assets/deck-options.png — Per-deck options with the FSRS simulator
  assets/widget.png       — Home-screen widget
  assets/watch.png        — watchOS companion app
-->

## Highlights

- **The real FSRS engine** — scheduling, templates, search and sync are the upstream Rust code, not a reimplementation.
- **Offline-first** — everything works without a connection; sync when you have one.
- **Sync with Anki on your Mac** — over your own Wi-Fi, with the [add-on](mac-addon/README.md).
- **Ranvier for the Mac** — Anki with the same engine and look, [built from here](mac-app/README.md).
- **Optional sync server** — study offline or configure a self-hosted or other compatible server you’re authorized to use. Ranvier does not support AnkiWeb. If you previously synced with AnkiWeb, your local collection stays on this device. To resume syncing, set up another server and sign in.
- **Offline dictionary** — tap a word on a card for a Yomitan-compatible lookup, without leaving the review.
- **Beyond the phone** — home-screen widgets, an Apple Watch app that runs the engine on-device, and Shortcuts/Siri actions.
- **Image occlusion, card templates, FSRS simulator** — the power-user surface, not a cut-down mobile client.

The full list is in **[Documentation/FEATURES.md](Documentation/FEATURES.md)**.

## Quick start

Ranvier has no releases yet, so build it from source.

### Build from source

Install the toolchain first — Xcode 26, Rust (stable *and* nightly, for the
watchOS slice), protoc and Tuist (pinned in `mise.toml`).
**[Documentation/BUILDING.md](Documentation/BUILDING.md)** has the exact
commands, plus how to run the tests.

```bash
git clone --recursive https://github.com/seifeldinworks-star/amgi.git
cd amgi

./scripts/build-xcframework.sh            # Rust engine → xcframework
./scripts/generate-protos.sh              # protobuf → Swift types
mise install                             # install the pinned Tuist version
mise exec -- tuist install                # resolve packages for native Xcode targets
mise exec -- tuist generate --path AmgiApp --no-open
open AmgiApp/AmgiApp.xcworkspace
```

## Documentation

| Document | What it covers |
|---|---|
| [Features](Documentation/FEATURES.md) | Everything the app does today |
| [Building](Documentation/BUILDING.md) | Requirements, setup, build, tests, the watch target |
| [Architecture](Documentation/ARCHITECTURE.md) | Layers, package layout, design decisions |
| [Rust bridge](Documentation/RUST_BRIDGE.md) | The C FFI seam, protobuf dispatch, the build pipeline |
| [Data flows](Documentation/DATA_FLOWS.md) | Sync, study, browse, stats and widgets, RPC by RPC |
| [Code style](Documentation/CODE_STYLE.md) | Swift conventions and the module boundaries that matter |
| [Contributing](CONTRIBUTING.md) | Issues, branches, commits, pull requests |
| [Changelog](CHANGELOG.md) | What changed in each release |

`AGENTS.md` at the repo root routes a coding agent to a per-package guide
(`AmgiFeatures/AGENTS.md`, `Sources/AGENTS.md`, …) plus the reference notes in
`agents/`.

## Architecture in one diagram

```
SwiftUI feature modules (AmgiFeatures)
    |
@DependencyClient structs (AnkiClients)
    |
Typed protobuf requests (AnkiProtoBridge)
    |
AnkiBackend (Swift wrapper)
    |
C FFI (4 functions)
    |
Rust dynamic framework (ankitects/anki rslib)
```

Swift owns the UI. Rust owns everything else — database, sync, FSRS scheduling, card templates, search, import/export, statistics.

## Tech stack

- **UI**: SwiftUI with strict concurrency (Swift 6.2, language mode v6)
- **Dependency Injection**: [swift-dependencies](https://github.com/pointfreeco/swift-dependencies) (`@DependencyClient` struct-closure pattern)
- **Backend**: [ankitects/anki](https://github.com/ankitects/anki) Rust crate via C FFI
- **Serialization**: Protocol Buffers (25 .proto service definitions)
- **Database**: SQLite (owned by Rust backend)
- **Dictionary**: [hoshidicts](https://github.com/Manhhao/hoshidicts) for Yomitan dictionaries
- **Build**: Tuist generates the app, widget, watch, library and test targets from Swift manifests

## License

This project is licensed under the **GNU Affero General Public License v3.0 (AGPL-3.0)** because it incorporates [ankitects/anki](https://github.com/ankitects/anki) (copyright Ankitects Pty Ltd), which is also AGPL-3.0. See [LICENSE](LICENSE) for the full license text.

The AGPL requires that if you distribute this software or run it as a network service, you must make the complete source code available under the same license.

## Contributing

Contributions are welcome. See [CONTRIBUTING.md](CONTRIBUTING.md) for guidelines, code style, and the development setup. A list of contributors is maintained in [CONTRIBUTORS.md](CONTRIBUTORS.md).

## Acknowledgments

- **[Vladimir Gusev](https://github.com/antigluten)** and the [Amgi contributors](CONTRIBUTORS.md) for the app that Ranvier is built on
- **[Damien Elmes](https://github.com/dae)** and the [ankitects/anki](https://github.com/ankitects/anki) contributors for the Rust backend that powers this app
- **[Jonathan Schoreels](https://github.com/JSchoreels)** for [anki-rwkv](https://github.com/JSchoreels/anki-rwkv) (MIT), whose manual our RWKV engine is written from and whose trained network the app can download
- **[Bo Peng](https://github.com/BlinkDL)** for [RWKV](https://github.com/BlinkDL/RWKV-LM) (Apache-2.0), the design of that network
- **[open-spaced-repetition](https://github.com/open-spaced-repetition)** for FSRS, and for the benchmark and the first RWKV model for Anki reviews
- **[DreamAfar](https://github.com/DreamAfar)** for the v0.0.3 fork that contributed Image Occlusion, the multi-theme system, the Settings tab, the card template editor, retrievability stats, tag management, the rich note editor, and the GitHub Actions IPA workflow
- **[AnkiDroid](https://github.com/ankidroid/Anki-Android)** for pioneering the Rust backend bridge pattern on mobile
- **[Point-Free](https://www.pointfree.co/)** for [swift-dependencies](https://github.com/pointfreeco/swift-dependencies)
