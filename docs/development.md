# Development

Requires Swift 6 from Xcode 16 or the Command Line Tools. There is no Xcode project: `macos/build.sh` compiles the Swift sources with `swiftc` and generates the app icon and bundles the sound effects.

| File | What's in it |
|---|---|
| `macos/SubmarineCore.swift` | The model, placement rules (`Sea`), wording (`Say`), quick-capture parsing, the JSON store, and the command line. Foundation only. |
| `macos/version.env` | Version and build number used by the app and release scripts. |
| `macos/Descriptions.swift` | Persistent descriptions stored separately from longer details. |
| `macos/BuoyStacks.swift` | Persistent pair links and locked pair operations alongside the v2 sea file. |
| `macos/BuoyLayout.swift` | Measured surface titles and their rendering, pair slots, and handle geometry. |
| `macos/StackRig.swift` | The steel cradle under a stacked pair: its geometry, artwork, and catch animation. |
| `macos/DepthRuler.swift` | The popup's depth ruler: the drawn hairline, ticks and knob that set how far ahead the resting view reaches. |
| `macos/FloaterOutings.swift` | App-session pacing shared by both scenes. |
| `macos/SubmarineUpdates.swift` | AppKit-owned Sparkle controller and update settings. |
| `macos/SubmarineBridge.swift` | `submarine --mcp` (the MCP server agents use), the launcher, and the Claude / Codex / Claude Code connection writers. Foundation only. |
| `macos/SubmarineServices.swift` | Opt-in notifications and the one-way Calendar mirror (EventKit). |
| `macos/SubmarineSoundEffects.swift` | The shared sound effects preference and playback of the cues in `macos/Sounds/`. |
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

Use `bash macos/install.sh --dmg` for a local drag-to-Applications installer or `bash macos/release.sh` for source-build packages. `--fast` or `DMG_FAST=1` builds for the current Mac when iterating on a source package. Release distribution requires both architecture slices.

### Signed distribution

Sparkle 2.10.1 is fetched from its official release, SHA-256 checked, and linked into the shell build. The app and its embedded helpers are signed ad hoc. The EdDSA key authenticates the HTTPS appcast and each ZIP before extraction. A signed feed failure stays a failure until a valid feed is served. GitHub release lookup is the only automatic update traffic and system profiling is off. macOS handles first-open approval. [Sparkle publishing](https://sparkle-project.org/documentation/publishing/) · [Apple Gatekeeper guidance](https://support.apple.com/en-us/102445)

On the release Mac, generate the production key once with the pinned Sparkle tools. Keep the private key in Keychain and retain a secure backup. Always use the same key for subsequent packages.

```sh
sparkle_dir="$(bash macos/package/fetch-sparkle.sh)"
"$sparkle_dir/bin/generate_keys" --account submarine
export SUBMARINE_SPARKLE_PUBLIC_KEY="$("$sparkle_dir/bin/generate_keys" --account submarine -p)"
```

If Keychain keeps prompting, sign from the private key backup instead: `export SUBMARINE_SPARKLE_KEY_FILE=/path/to/key-backup.txt`. The release script and `appcast.py --key-file` then use that file and never touch Keychain. The key in the file must match `SUBMARINE_SPARKLE_PUBLIC_KEY`.

The first candidate is v1.0.2 build 6. The signed path requires the expected short version and build number. For the first signed feed use `--bootstrap` only while the public v1.0.0 build 5 is latest and its release has no appcast. For subsequent releases omit `--bootstrap`. Staging fetches the latest production feed, verifies its signature using the matching release key, and requires a strictly higher build. Use a fresh output directory for each candidate and stage the cask outside the tracked tap until publication.

```sh
bash macos/release.sh --distribution --bootstrap --version 1.0.2 --build-number 6 \
  --out "$PWD/dist/v1.0.2" --cask-out "$PWD/dist/staged-submarine.rb"
```

The DMG and ZIP contain the same verified bundle. `--notes PATH` embeds the release notes in the signed appcast. The distribution cask uses the ZIP’s final SHA-256 and declares `auto_updates true`. To explicitly upgrade a cask, run `brew update && brew upgrade --cask submarine`. The app reports its running version in Settings. [Homebrew’s cask update documentation](https://docs.brew.sh/FAQ#why-do-some-casks-not-upgrade-with-brew-upgrade)

### Candidate checks before publishing

1. Use disposable test keys and an isolated HTTPS feed. Stage using `--test-distribution --test-feed URL --test-key PATH` with either `--bootstrap` or `--test-previous-feed PATH`. Create the seed with `xcrun swift macos/package/test-sparkle-key.swift --generate PATH` and use its printed public key only for test builds. Use two consecutive build numbers and test that a newer local build receives no older update.
2. On a disposable account, install public v1.0.0 from its downloaded DMG. Save dated and undated tasks, settle a task, change a preference, and connect an MCP test host. Replace the app with the candidate and check the data and preferences. Test v1.0.1 too if its withdrawn installer is available.
3. Download the older updater-enabled candidate through a browser. Run the update from **Check for Updates…**, confirm download and installation, and check the bundle path and build after relaunch. Leave an edit pending before installing. Verify that the same Calendar permission and selected calendar behave as expected. Test macOS 14 and a current macOS release, Apple Silicon and Intel, a standard account using an admin-installed app, and a downloaded or translocated copy. Keep notes on Apple’s prompts and the DMG recovery path where a supported setup blocks the in-app update.
4. Serve a modified appcast, then a valid appcast with a modified ZIP. The original app should stay usable in both cases. Leave an MCP server connected during replacement and check that a reconnect uses the new executable. Exercise Homebrew’s explicit upgrade and confirm it can manage a cask after Sparkle replaces the bundle.

`python3 tests/package.py` checks signed fixtures, altered feed and ZIP bytes, version order, draft asset names, package layout, and quarantine clearing on the moved copy. The offscreen sea test (`tests/buoys.swift`: stacking, peeling, labels, headlamp at the real popup size) and the floater pacing test (`tests/floaters.swift`) compile with the app sources, the same way CI's "Sea scene and floater pacing" step does: swap `@main` out of `SubmarineApp.swift` as in the GUI probe command below, then `xcrun swiftc -swift-version 5 -parse-as-library "${app_sources[@]}" .build/TestSubmarineApp.swift tests/buoys.swift -o .build/buoys-test && .build/buoys-test`. The updater GUI probe uses the real app delegate and Sparkle UI in isolated bundle IDs with a loopback feed. It exercises install and relaunch without changing trust settings or testing browser quarantine, OS permissions, or an admin-owned installation.

```sh
mkdir -p .build
sed 's/^@main struct SubmarineMain/struct SubmarineMain/' macos/SubmarineApp.swift > .build/TestSubmarineApp.swift
app_sources=()
for source in macos/*.swift; do
  if [[ "$source" != macos/SubmarineApp.swift ]]; then app_sources+=("$source"); fi
done
xcrun swiftc -swift-version 5 -parse-as-library -D SUBMARINE_SPARKLE \
  -F "$sparkle_dir" -framework Sparkle -Xlinker -rpath -Xlinker @loader_path/../Frameworks \
  "${app_sources[@]}" .build/TestSubmarineApp.swift tests/sparkle-gui.swift -o .build/sparkle-gui-fixture
python3 tests/upgrade.py --candidate "$PWD/.build/local-update/candidate/Submarine.app" \
  --gui-fixture "$PWD/.build/sparkle-gui-fixture" --public-v1-app /path/to/v1.0.0/Submarine.app
```

### Publishing after approval

1. Upload the DMG, ZIP, `appcast.xml`, and `SHA256SUMS.txt` to a stable **draft** release. Before making it latest, require a successful check of the names and exact staged bytes of all four assets. The verifier also checks the draft’s signed enclosure, version and build, and the latest production build again. Omit `--bootstrap` after the first signed release.

   ```sh
   python3 macos/package/appcast.py --sparkle-dir "$sparkle_dir" \
     --public-key "$SUBMARINE_SPARKLE_PUBLIC_KEY" verify-draft 1.0.2 --build 6 --bootstrap --staged "$PWD/dist/v1.0.2"
   ```

2. Publish the checked draft as the latest stable release. Download its public assets again and compare with staging. Verify the latest appcast, its HTTPS enclosure, and that the newly published app reports it is up to date.
3. After the public ZIP is reachable, publish the generated cask to the tap with its matching checksum. Keep the published version immutable. A correction needs a fresh tag and higher build number.

## Trying the app on throwaway data

```sh
open -n --env SUBMARINE_HOME=/tmp/sub-demo .build/Submarine.app                                   # popup
open -n --env SUBMARINE_HOME=/tmp/sub-demo .build/Submarine.app --args -OpenWindowOnLaunch YES    # full window
open -n --env SUBMARINE_HOME=/tmp/sub-demo .build/Submarine.app --args -ShowWelcome YES           # welcome flow
open -n --env SUBMARINE_HOME=/tmp/sub-demo .build/Submarine.app --args -OpenPopupOnLaunch YES -ShowTip throwBottle -TipOpen YES
```
