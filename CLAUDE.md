# Roomcraft

Native macOS Swift app replacing Sweet Home 3D and SketchUp for architectural floor plans, custom parametric furniture, lossless `.sh3d` round-trip, multi-window 2D/3D/Walk mode (`ZQSD` + `E` + `Space`), and a live local MCP server.

## Hardware & Build Rules
- **Default host**: all coding, agent arms (`/parent`, `host: "zcomputer"`), and `RoomcraftCore` tests run on `zcomputer` (Debian 13, Swift 6.0.3).
- **Mac (MacBook Air M1, 8 Go RAM, no full Xcode)**: keep heavy work off the Mac by default; Pierre allows using the Mac (`host: "local"`, 1 arm at a time max) only when genuinely necessary (e.g. macOS-only check/test).
- **Keep `RoomcraftCore` 100% pure Swift** (no `AppKit`, `SwiftUI`, `SceneKit`, `Metal`, or `ModelIO` imports) so `swift test` passes fast on `zcomputer`.
- **macOS UI (`RoomcraftApp`) builds on GitHub Actions** (`macos-15` arm64 via `workflow_dispatch` or `v*` tag to preserve private repo macOS Action minutes).
- **Never commit real home `.sh3d` plans** into the git repository; use synthetic fixtures in `Tests/`.

## Full Specification
The full specification lives in the owner's private notes (`projet-maison-swift/vue-ensemble.md`); read it before designing modules or adding features if you have access.
