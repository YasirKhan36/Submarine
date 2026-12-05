# Development

Requires Swift 6 from Xcode 16 or the Command Line Tools. There is no Xcode project: `macos/build.sh` compiles the Swift sources with `swiftc` and bundles the app icon and sound effects.

| File | What's in it |
|---|---|
| `macos/SubmarineCore.swift` | The model, placement rules (`Sea`), wording (`Say`), quick-capture parsing, the JSON store, and the command line. Foundation only. |
| `macos/SubmarineBridge.swift` | `submarine --mcp` (the MCP server agents use), the launcher, and the Claude / Codex / Claude Code connection writers. Foundation only. |
| `macos/SubmarineServices.swift` | Opt-in notifications and the one-way Calendar mirror (EventKit). |
| `macos/SubmarineSoundEffects.swift` | The shared sound effects preference and playback of the original cues in `macos/Sounds/`. |
| `macos/SeaScene.swift` | The SpriteKit sea used in both the popup and the window: layout, water physics, the dive camera, floating tip bottle, input. |
| `macos/SeaNodes.swift` | What lives in the sea: buoys and blooms (`ThingNode`), the submarine, the bird. |
| `macos/SeaArt.swift` | How it looks: the time-of-day sky palette and every procedural texture (`Art`). |
| `macos/SubmarineViews.swift` | SwiftUI: the shared `SeaModel`, the hatch capture panel, the popup, the full window (Sea, Tide Table, Recently settled, Connections, Settings, Dive Spec). |
| `macos/SubmarineOnboarding.swift` | First-run experience: moving out of Downloads/DMG (`AppMover`), the 3-page welcome window, menu bar callout, and one-time floating bottle tips (`Tips`, `TipCard`). |
| `macos/SubmarineApp.swift` | The AppKit shell: status item, popup panel, window, menus, entry point. |
| `macos/scripts/generate-icon.swift` | Generates the Retina app icon (`.iconset`) packed into `AppIcon.icns`. |
| `macos/package/` | The DMG background generator and Finder layout settings. |
| `macos/release.sh` | Builds the universal `.app`, `.dmg`, `.zip`, and `SHA256SUMS.txt`. It can also update `Casks/submarine.rb`. |
| `Casks/submarine.rb` | Homebrew Cask formula for `brew install --cask submarine`. |

## Building and testing

```sh
bash macos/build.sh "$PWD/.build/Submarine.app"                      # build only
python3 tests/smoke.py .build/Submarine.app/Contents/MacOS/submarine   # command line + placement
python3 tests/bridge.py .build/Submarine.app/Contents/MacOS/submarine  # MCP server, Recently settled, connections
python3 tests/package.py                                               # installer layout, release artifacts, cask syntax
bash macos/install.sh                                                  # build, install to ~/Applications, open
```

## Packaging a release

```sh
bash macos/install.sh --dmg                     # universal drag-to-Applications DMG into .build/
bash macos/release.sh --update-cask             # universal .app, .dmg, .zip and checksums in dist/
```

Pass `DMG_FAST=1` (or `--fast` to `release.sh`) to build for the current Mac's architecture only when iterating locally.

## Trying the app on throwaway data

```sh
open -n --env SUBMARINE_HOME=/tmp/sub-demo .build/Submarine.app                                   # popup
open -n --env SUBMARINE_HOME=/tmp/sub-demo .build/Submarine.app --args -OpenWindowOnLaunch YES    # full window
open -n --env SUBMARINE_HOME=/tmp/sub-demo .build/Submarine.app --args -ShowWelcome YES           # welcome flow
open -n --env SUBMARINE_HOME=/tmp/sub-demo .build/Submarine.app --args -OpenPopupOnLaunch YES -ShowTip throwBottle -TipOpen YES
```
