# AmgiReader

Declare targets in `AmgiReader/Project.swift`.
Declare the same targets in `AmgiReader/Package.swift`.
The watchOS build includes `Reader` through `AnkiClients`.
Keep it independent of the dictionary runtime.

| Module | Holds | Cxx |
|---|---|---|
| `Reader` | Swift domain types and `Resources/LookupExtraction.js`. Each web view that supports lookup injects `LookupExtractionScript.source`. `ReaderTests` exercises the script in a real `WKWebView`. | no |
| `ReaderDictionary` | Wrapper around `hoshidicts`, the Yomitan-compatible offline dictionary | yes |

## Keep the C++ import in one file

Use `import CHoshiDicts` only in `DictionaryLookupRuntime.swift`.
This file defines an internal actor in `ReaderDictionary`.
The public `+Live.swift` file creates the runtime and delegates operations to it without importing C++.

Keep `cxx: true` and `unsafeBoundary: true` on `ReaderDictionary` and
`ReaderDictionaryTests`. Keep Anki out of the reader modules: `AmgiRoot`
injects `AnkiBackedDictionaryConfigStore` at bootstrap. See the Cxx chain in
`AmgiFeatures/AGENTS.md` before adding another dictionary consumer.

## Lookup

For lookup extraction changes exercise `ReaderTests` on a simulator. Use the
local fixtures in `ReaderDictionaryTests` for dictionary changes.
