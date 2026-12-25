# Ranvier

Ranvier is an offline-first iOS flashcard app compatible with Anki.
It is a modified version of [Amgi](https://github.com/antigluten/amgi).

**Two names, on purpose.** Everything a person reads says Ranvier. Everything a
person's data or a Mac depends on still says `amgi`: bundle and App Group ids,
the `amgi://` links, `AmgiWidget`, the `amgi.*` settings, the `#Amgi::` tags, the
`amgiSync-*` marks in a collection, `_amgi-sync._tcp` and the `amgi_sync`
package. Changing one of those loses cards, logins, widgets or the Mac pairing.
Module and folder names (`AmgiUI`, `AmgiApp`, …) also stay, so that fixes from
the original app still merge. Keep the credits to Amgi and Anki.

It supports sync servers and includes an offline dictionary.
The build compiles the upstream Rust engine (`anki-upstream/`, AGPL-3.0) into an XCFramework.
Swift calls the engine through a C interface with protobuf messages.

**Rust owns**: the SQLite collection, sync, FSRS scheduling, card template
rendering, search, import/export.
**Swift owns**: SwiftUI, navigation, charts, keychain,
dictionary UI, widgets.

## Where things live

Read the matching guide before editing a module, including its tests or manifest.
Read `agents/code-style.md` before writing, moving or reviewing Swift.

| Path | What | Read first |
|---|---|---|
| `Sources/`, `Tests/`, root `Project.swift` | `AnkiBridge` modules and tests | `Sources/AGENTS.md` |
| `AmgiFeatures/` | Every screen, plus the sinks they share | `AmgiFeatures/AGENTS.md` |
| `AmgiUI/` | `Theme` (palettes, tokens) and `UI` (shared components) | `AmgiUI/AGENTS.md` |
| `AmgiReader/` | Dictionary lookup types, the C++ dictionary | `AmgiReader/AGENTS.md` |
| `AmgiApp/` | Tuist project: app, widget and watch targets | `AmgiApp/AGENTS.md` |
| `Tuist/` | Shared project settings and remote dependencies | `Tuist/ProjectDescriptionHelpers/` and `Tuist/Package.swift` |
| `anki-bridge-rs/` | The Rust crate exposing the C ABI | `Sources/AGENTS.md` |
| `mac-app/` | Ranvier for the Mac: Python around Anki, patches, tests | `mac-app/README.md` |
| `memory-layers/` | Systems, topics and cards on top of FSRS. No code from Anki or Amgi goes in | `Documentation/RUST_BRIDGE.md` |

`Documentation/` carries the human-facing half: `ARCHITECTURE.md` (layers,
package layout), `RUST_BRIDGE.md` (the C seam and its build pipeline),
`DATA_FLOWS.md` (sync, study, browse, stats, widgets), `BUILDING.md`,
`CODE_STYLE.md` and `FEATURES.md`.

## The layer rule

```
feature code → AnkiClients → AnkiProtoBridge → AnkiBackend → Rust
```

This diagram shows the preferred RPC path, not all target dependencies.
Features call an `AnkiClients` client. If none has the operation, add it there.
Use `backendOffload` for blocking FFI calls outside the main actor.
Only composition roots and transition code manage backend lifetime and open or close collections.

For profile, sync, reset or widget changes, read the collection
lifecycle rules in `AmgiFeatures/AGENTS.md` even when editing another module.

## Local checks

Read `agents/build-and-verify.md` before generation, local architecture checks,
builds, tests or previews.
Use XcodeBuildMCP first. If XcodeBuildMCP is unavailable, use Xcode MCP.
The guide lists shell exceptions for clean builds after module moves and for the separate watch build.
Use disposable test data only. Check the raw `.xcresult` for each requested test.

Edit Tuist manifests, not generated projects.
Declare each new test target in the module’s `Project.swift`.
Register the target in `testGroups` in `AmgiApp/Workspace.swift`.
For graph changes, run `python3 scripts/check-architecture.py` after `tuist install`.
For a module move, read `agents/module-extraction.md` before changing the graph.

## When it looks like the toolchain, not the code

`agents/known-issues.md` — SourceKit phantom errors, the `libcxxshim` warning,
the empty-collection sync path, deck-tree counts on a fresh sync.
