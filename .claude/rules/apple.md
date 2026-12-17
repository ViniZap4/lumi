---
paths:
  - "apple-client/**"
---

# Apple client (`apple-client/`, SwiftUI, Swift 6)

Submodule `ViniZap4/lumi-apple`.

## Build & test
```bash
cd apple-client
make bootstrap                              # xcodegen
make open                                   # generate project + open Xcode
swift test                                  # LumiKit + LumiUI suites
# Unsigned Release build for local install / release:
xcodegen generate && xcodebuild -project Lumi.xcodeproj -scheme Lumi -configuration Release \
  -destination 'generic/platform=macOS' -derivedDataPath <tmp> ARCHS="arm64 x86_64" ONLY_ACTIVE_ARCH=NO \
  CODE_SIGN_IDENTITY=- CODE_SIGN_STYLE=Manual DEVELOPMENT_TEAM= build
```
`xcodebuild -quiet` prints spurious "failed with exit code 0" lines; judge by `BUILD SUCCEEDED`. The generated `Lumi.xcodeproj` is not committed.

## Layout
- `Sources/LumiKit/`: platform-agnostic core.
  - `Accounts`, `Books`, `Feed`, `Net`, `Sync`, `CRDT` (yswift), `Offline`: accounts, books, feed, network, sync, CRDT and offline replicas.
  - `Explorer`: tree, Miller nav and shell keymap.
  - `Vim`: full engine with registers, macros, dot-repeat, text objects, ex and the `.vimrc` port.
  - `Preferences`.
  - `L10n` + `Resources/*.xcstrings`: UI copy in pt-BR and English. `L("<table>.<key>", args…)` reads the String Catalog named by the key's first segment, in the chosen language's `.lproj` (`language: auto|pt-BR|en` in `apple.yaml`, same values as the TUI; switches live). Dates go through `L10n.relative`/`L10n.date`; pt-BR plurals carry a `zero` form ("0 notas"). Tests resolve Automático to pt-BR; English tests bind `L10n.$override`. `L10nTests` checks parity and that every `L("…")` key exists.
- `Sources/LumiUI/`: theme, TextKit 2 editor bridges (mode-shaped cursor overlay), markdown reader matching the web prose system.
- `App/`: the `@main` app — the yazi shell, palette, legend, book settings sheet and split preview.

