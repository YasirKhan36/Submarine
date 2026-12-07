<p align="center">
  <img src="docs/images/app-icon.png" width="112" height="112" alt="">
</p>

<h1 align="center">Submarine</h1>

<p align="center">
  A macOS menu bar to-do list and idea keeper shaped like a small sea.<br>
  Tasks are buoys. Ideas are creatures.
</p>

<p align="center">
  <strong><a href="https://github.com/YasirKhan36/Submarine/releases/download/v1.0.0/Submarine-v1.0.0-macos-universal.dmg">Download for Mac</a></strong>
  · <a href="#install">Install</a>
  · <a href="#daily-use">How to use it</a>
  · <a href="#for-developers">For developers</a>
</p>

<p align="center">
  <sub>macOS 14+ · Apple Silicon and Intel · <a href="LICENSE">MIT License</a></sub>
</p>

<p align="center">
  <img src="docs/images/demo-window.png" alt="Submarine's full window showing tasks as buoys on the surface, ideas beneath the water, and Sonar and Tide Scrub in the sidebar" width="780">
</p>

Most task apps turn into a long list of overdue items and folders you stop opening. Submarine keeps only what needs attention now on the surface. Everything else sinks, and floats back up on its own when its time comes: a few days before a deadline, or sooner or later depending on how much it matters to you. Undated ideas settle in the **Still Deep** below three months, where there is no clock, and drift there until you dive down to fetch them.

Your tasks and creatures live in a local JSON file on your Mac. Buoy stacks and descriptions are saved alongside it. There is no account, cloud sync, or telemetry.

## Install

Requires **macOS 14 (Sonoma) or newer** (Apple Silicon and Intel).

1. Download the Mac disk image from the [latest Submarine release](https://github.com/YasirKhan36/Submarine/releases/latest).
2. Double-click the `.dmg` and drag **Submarine** onto **Applications**.
3. Open **Submarine** from **Finder → Applications**. If macOS blocks it, click **Done**, then go to **System Settings → Privacy & Security → Open Anyway** and confirm **Open**.
4. Click the submarine icon in your menu bar to open your sea.

The first time it opens, a short welcome shows you where the icon lives and lets you choose launch-at-login and tips. A few one-time tips then drift by as messages in a bottle. Click one to read it, or throw it to the birds like a finished task; you can replay them anytime in **Settings**.

Prefer Homebrew? `brew tap yasirkhan36/submarine https://github.com/YasirKhan36/Submarine && brew install --cask submarine`. The [installation guide](docs/install.md) covers first launch and updates, including the manual upgrade from v1.0.0.

## Daily use

Click the submarine in your menu bar whenever you want to glance at your sea.

| Morning on the surface | Drop in with the calendar | Dive into the Still Deep |
| :---: | :---: | :---: |
| <img src="docs/images/demo-popup.png" alt="Submarine menu bar popup in daylight showing Ship v1.0 release under a raining storm cloud next to Call Mom in clear sky above the patrolling submarine" width="250"> | <img src="docs/images/demo-capture.png" alt="Submarine capture hatch for Renew passport with December 18 selected in the inline calendar, time presets, and the Sink button" width="250"> | <img src="docs/images/demo-dive.png" alt="Submarine popup scrolled underwater at night showing Renew passport above the shimmering thermocline, the submarine headlamp beam, and glowing creature Kyoto photo zine in the Still Deep" width="250"> |

- **Drop something in:** Click the patrolling submarine inside the sea or press `N` to open its hatch. Type a short title, press `Tab` for the optional one-line description and again for the due date (`⇧Tab` moves back), or write `Title: description` inline. Use the controls (Task or Creature, `↑` / `↓` or the fader to adjust buoyancy, and the round gauge to toggle surfacing now vs. sinking), or type shorthand directly (`Rent due fri`, `~ pocket field recorder` for a creature, `Rent due fri !` to pin a dated item to the surface). Type a due date straight into the date field at the top right (`fri`, `dec 4th`, `3d`, `2w`, or with a time: `fri 3pm`, `in 2h`), pick Tomorrow, 3 days, 1 week or 1 month while it's empty, or click its calendar icon for the month. Once there's a date, the row for when it should surface unfolds underneath.
- **Dive:** Scroll down in the popup. The surface pushes back briefly before letting you break under into Rising water and the Still Deep. Double-click any buoy or creature to open it in the full window, selected. To haul a deep item up, drag it onto the submarine.
- **Stack two surfaced buoys** by lifting one over another and letting go; it drops into a steel cradle on the lower buoy. Both must be undated or due on the same day. Drag the bottom to move both, or the top to peel it off. The larger bird settles the pair with one Undo.
- **Finish or let go:** Drag a task into the sky and hold until a seabird lands on it, then release to settle it. Drag anything off the side to discard it (a shark swims in to take it away). Either action shows a 6-second undo toast, and the item stays restorable for 30 days in **Recently settled**.

| Capture and gestures | Timing and surface actions |
| :---: | :---: |
| <img src="docs/images/demo-timed.png" alt="Capture hatch with fri 3pm typed as the deadline for Send print proofs and the Surface before row expanded with minute and hour options" width="250"> | <img src="docs/images/demo-ruler.png" alt="Menu bar popup with the depth ruler set to Next 3 hours and three timed task buoys staggered beneath the surface" width="250"> |
| <img src="docs/images/demo-pickup.png" alt="Pointer lifting the Call Mom task buoy above a splash and ripples on the water's surface" width="250"> | <img src="docs/images/demo-stack.png" alt="Pick up the film stacked on Mail photo prints in a steel cradle on the water's surface" width="250"> |
| <img src="docs/images/demo-settle.png" alt="A seabird carrying the Call Mom buoy away with the Settled confirmation and Undo button below" width="250"> | <img src="docs/images/demo-shark.png" alt="A shark swallowing the Compare camera bags buoy with the discard confirmation and Undo button below" width="250"> |

### The full window

Press `⌘O` or click the top-right button in the popup to open the full window. It shows the surface through three months of rising water at once, scrolls freely down into the Still Deep, and shifts gently through daylight, golden hour, and moonlit night with your clock.

**Click any buoy or creature to inspect it.** Below, **Ship v1.0 release** is raining because it is due tomorrow, as Dive Spec shows. **Call Mom** floats right beside it under a clear golden sky with no deadline. Edit the title, its one-line description (shown under the title when you click the buoy) and longer Details, adjust buoyancy or lead time, sink it back down, or settle it directly from the panel.

<p align="center">
  <img src="docs/images/demo-inspect-storm.png" alt="Submarine full window at golden hour with Ship v1.0 release selected under a raining storm cloud and Dive Spec showing Surface, due tomorrow, a release checklist, and a Settle button" width="780">
</p>

<p align="center">
  <img src="docs/images/demo-buoyancy.png" alt="Buoyancy bar hovered in Dive Spec for Build cedar bookshelf, showing a white 1w label and a teal Twilight hint that explains the task resurfaces in a week" width="780">
</p>

**Find anything with Sonar, or scrub ahead in time.** Type a query in **Sonar** and press Return (or click the ping button) to sweep an acoustic pulse across the sea and highlight every matching buoy and creature across depth zones. Hold and drag **Tide Scrub** to preview what will have risen to the surface up to 90 days ahead; it springs back to Now when you let go.

| Sonar find & acoustic ping | Tide Scrub (+21 days ahead) |
| :---: | :---: |
| <img src="docs/images/demo-sonar.png" alt="Submarine Sonar search for kyoto highlighting Book Kyoto flights and Kyoto photo zine across the thermocline as a double ring sweeps the sea" width="390"> | <img src="docs/images/demo-tidescrub.png" alt="Submarine full window at golden hour with Tide Scrub held at +21d showing Book Kyoto flights under a storm cloud and Build cedar bookshelf risen to the surface" width="390"> |

The sidebar also holds **Tide Table** (a chronological list of what surfaces when), **Recently settled** (restore settled or discarded items within 30 days), **Connections**, and **Settings** (launch at login, sound effects, weather clouds, how far ahead the menu bar sea shows, tip and welcome replay, and a **Show** button to reveal your sea file in Finder).

## How the sea works

Nothing moves, completes, or reschedules itself behind your back.

Every item stores what you told Submarine about it (whether it's a task or a creature, its buoyancy, and optionally a deadline and lead time) instead of a fixed depth. Submarine places it from those choices and the clock.

- **Surface:** What you should think about now. A storm cloud gathers over any task with a deadline, darkening as the date gets closer and raining once it is due tomorrow or sooner. Undated surface tasks sit under clear sky. Nothing sinks back down on its own once it surfaces.
- **Rising water (tomorrow to three months):** Things coming back later sit on a log depth scale (Shallows, Twilight, Midnight) so tomorrow and next week keep clear separation near the top. Higher buoyancy brings undated items back sooner (from a day out to three months), and gives dated items a longer default lead time.
- **The Still Deep (below three months):** Below the thermocline, time stops. Undated creatures rest here by default and wander until you go get them (dated creatures follow their deadline like tasks). Deadlines more than three months out wait at the top of the Still Deep and cross the thermocline when they come within three months.
- **Floaters:** Set a creature's buoyancy one step above the Still Deep and it becomes a floater, a curious creature that wanders up as high as two weeks deep to look around. Floaters are shy: come too close and they dash back down. Quick hands can still catch one.
- **Dragging updates the item:** Drag a buoy or creature deeper or shallower and Submarine updates its buoyancy (or how early it surfaces before a deadline) to match where you dropped it. Drag a creature up through the surface and it becomes a task.

Quiet sound effects are on by default and can be toggled in Settings.

## Agents and calendar

Agent connections, notifications, and calendar mirroring all live in the **Connections** tab and stay off until you turn them on.

Say you ask Codex or Claude: *"Flesh out my Kyoto photo zine idea with a rough print plan and drop it into Submarine as a creature."* It calls Submarine's local MCP server, and the developed creature lands straight in your Still Deep with its source badge and full notes waiting whenever you dive down for it:

<p align="center">
  <img src="docs/images/demo-agent-idea.png" alt="Submarine full window at night scrolled below the thermocline into the Still Deep with Kyoto photo zine selected, showing Dropped in by Codex, Still Deep no clock status, risograph notes, and surrounding bioluminescent creatures" width="780">
</p>

- **AI agents (MCP)** connect through **Claude Desktop**, **Codex**, or **Claude Code**. When you ask a connected app to work with your sea, it calls the bundled `submarine --mcp` server. The app and the server share `sea.json` using file locking.
- **Notifications and Calendar:** Local notifications nudge you when tasks or creatures surface (scheduled with macOS, no background daemon). Calendar mirroring is one-way via Apple Calendar (EventKit), putting only tasks with deadlines on a calendar you pick (including Google calendars linked in macOS Internet Accounts).

## Questions

<details>
<summary>Does anything leave my Mac?</summary>

Submarine has no account system and collects no telemetry. Updater-enabled releases check GitHub for updates. Your sea lives in `~/Library/Application Support/Submarine/sea.json` and your preferences in `~/Library/Preferences/local.submarine.plist`. If you turn on Calendar mirroring or connect an AI agent, Apple Calendar or that agent app handles its own calendar sync or model calls.

</details>

<details>
<summary>How do updates work, and is there sync across Macs?</summary>

Updater-enabled releases check for and download updates in the background, then install them on restart or quit. You can also check for updates in Settings. Version 1.0.0 requires a manual upgrade; see the [installation guide](docs/install.md). Submarine has no cloud sync and is Mac-only.

</details>

<details>
<summary>How do I uninstall it?</summary>

Quit Submarine (`⌘Q` in the full window), then drag `Submarine.app` to the Trash, or run `brew uninstall --cask submarine` (add `--zap` to also delete saved data). Your `sea.json` is kept unless you remove it. See [Uninstalling Submarine](docs/install.md#uninstalling-submarine) for removing saved data, preferences, and agent connections.

</details>

## For developers

### Build from source

Requires Swift 6 (Xcode 16, or Command Line Tools on macOS 15+: `xcode-select --install`):

```sh
git clone https://github.com/YasirKhan36/Submarine.git
cd Submarine
bash macos/install.sh
```

Building on your own Mac signs the app locally, installs it to `~/Applications`, and opens it straight away without the first-open prompt. Pass `--applications` to install to `/Applications`, `--dmg` to build a universal disk image, or `--uninstall` to remove it.

### Command line

The binary inside `Submarine.app/Contents/MacOS/submarine` drives the CLI (symlink or alias it if you want `submarine` on your `$PATH`):

```sh
submarine --add "Rent due fri"
submarine --add "Pocket field recorder" --creature --buoyancy 0.9
submarine --list --json                 # omit --json for plain text
submarine --settle "rent"               # mark a task done
submarine --drift "<title or id>"       # let an item go unfinished
submarine --gone                        # list Recently settled items
submarine --restore "<title or id>"     # bring a removed item back to the surface
submarine --connections                 # show connected agent hosts
submarine --check                       # verify your sea file
```

Your sea is saved at `~/Library/Application Support/Submarine/sea.json`. Set `SUBMARINE_HOME` for the CLI, MCP server, or a terminal-launched app (`open -n --env SUBMARINE_HOME=/path Submarine.app`) to use a different folder.

### Documentation

- [Installing and uninstalling](docs/install.md): step-by-step setup, macOS "Open Anyway", first-run tips, and uninstall
- [How it works](docs/design.md): the depth model, placement math, vocabulary, and art system
- [Connections](docs/integrations.md) covers the MCP server, notifications, and calendar mirroring.
- [Development](docs/development.md): building, packaging, tests, and how the files are laid out

### Contributing

- [Report a bug or propose a change](https://github.com/YasirKhan36/Submarine/issues)
- [Read the contribution guide](CONTRIBUTING.md) before opening a pull request.
- [Report a security issue privately](SECURITY.md)

[![Build and test status](https://github.com/YasirKhan36/Submarine/actions/workflows/check.yml/badge.svg?branch=main)](https://github.com/YasirKhan36/Submarine/actions/workflows/check.yml)

### License

[MIT](LICENSE)
