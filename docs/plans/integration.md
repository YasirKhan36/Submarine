# Integration decisions: v1.0.0 + sound + takeover

The base is the public v1.0.0 release (`500f172`). Two lines of work were merged onto it:

- **Takeover** (`takeover/snapshot`, `7d7329f`): Sol's five commits plus the uncommitted takeover tree, frozen without changes (tree `8b6db625`).
- **Sound** (`audio/sound-effects`, `abbb99b`).

Each entry records what was considered, the trade-off, and the call. Where the owner had already decided something in the working threads, the entry says so. Those decisions were not reopened; only how to build them was.

Sources: three-version audit (Sol orchestrator), fresh Opus product review, Sol product review, four Terra xhigh audits, and the takeover's own step-back with its Opus reviewer.

## Foundation

| # | Decision | Alternatives considered | Why |
|---|---|---|---|
| 1 | **Base on v1.0.0. Merge the takeover first, then sound.** | (a) Base on the takeover and cherry-pick sound. (b) Rebuild each feature from scratch on v1.0.0. | Merging keeps authorship and history, and each side's tests travel with it. Rebuilding would throw away verified work: the upgrade fixture, the Sparkle GUI tests and the floater scheduler. The takeover went first because it is 8x larger; resolving the smaller sound diff against it touched 12 hunks instead of re-threading 4,300 lines. |
| 2 | **Conflicts resolve to "both".** Stack-aware remove, undo and restore keep the takeover's pair logic and also play the sound branch's settle, drift and restore cues. Capture keeps its source hatch for the glint. | Pick one side per hunk. | Each side's hunk handled a different concern: pair bookkeeping vs. save-gated feedback. Picking one would have dropped either pair Undo or the cue. |
| 3 | **Capture writes the task and its description under one lock, description first.** If either write fails, nothing is saved, and the hatch keeps the draft. | (a) Task first, then roll the task back if the description fails. (b) Put the description inside `sea.json`. (c) Leave it and warn. | (a) A rollback needs a second write that can also fail, and an agent can read between the two writes. (b) A still-running v1.0.0 MCP server rewrites `sea.json` with only the fields it knows, so it would erase descriptions. That is why the sidecar exists. With description first, the only failure leftover is an orphan description, which `readDescriptions` already prunes. The CLI and MCP use the same write, so a retry can't create a duplicate anywhere. |

## Kept from the takeover

| # | Feature | Alternatives | Decision and why |
|---|---|---|---|
| 4 | **Same-day pairs with the steel cradle** | Auto-group same-day buoys behind a count badge; rafts that hold 3 or more; taller stacks; overflow into Tide Table. | **Keep pairs and fix how they behave.** The owner designed this gesture: same day or undated only, grab the bottom to take both and the top to take one, and the pair calls a bigger bird. The owner also rejected the overflow route. Auto-grouping solves density better but replaces a gesture the owner asked for. It's recorded as the fallback if pairs prove insufficient. The fixes make the preview match the outcome: a pair dragged deep springs back instead of showing a depth it won't take. Titles can start a drag, and the visible title wins hit-testing. Inspector **Stack on / Unstack** gives keyboard and VoiceOver users the same operations. |
| 5 | **Labels without boxes, with leader lines** | Dark title cards (the owner rejected them twice); a single caption line in the sky; titles shown only on hover. | **Keep them, and allow up to 3 lines at rest where the row budget allows** (2 underwater). The owner asked for 3 lines; the takeover shipped 2 and 1. Under crowding, labels that don't fit their row budget hide until hover or selection rather than pushing the hatch off screen. That is the measured failure at 24 surfaced tasks. |
| 6 | **9.5pt titles** | Return to 10.5pt (the fresh Opus review recommended this). | **Keep 9.5pt.** The owner asked for smaller text. The legibility concern is real but comes from the full-window scale (about 8pt on screen); it is noted for a later pass, not reversed here. |
| 7 | **Descriptions as a sidecar field** | Rename Details back to description; parse descriptions only from `Title: description`. | **Keep.** The owner asked for a short title with a one-line description, separate from Details, enterable at capture. The **automatic jump to the description field on typing ": " is removed.** It made the hatch save a different deadline than the CLI, and the visible description field makes it redundant. |
| 8 | **Capture panel rebuild** (joined Task\|Creature control, typed date on the right that reveals the surfacing row, depth controls at the bottom, no nested cards) | v1.0.0 panel; the flat four-corner layout tried mid-thread. | **Keep.** The owner iterated to this layout directly. Fixes: an explicit empty/valid/invalid date state, so invalid text can't keep an old date live. Ordinary Tab order instead of Tab toggling the kind. One owning hatch per capture, so the popup and full window can't each edit a separate draft. Errors appear at the hatch. |
| 9 | **Depth ruler, 3-day resting reach, 400×540 popup** | Pinch zoom (the owner rejected it); a Settings picker only; the v1.0.0 fixed scale (about half a day visible). | **Keep.** All three were the owner's requests. The ruler is deliberate and keeps depth meaning one thing at a time. |
| 10 | **Floater outings on watched time, with catch memory** | v1.0.0's 40% chance to rise after each leg; fixed cooldowns; per-scene timers. | **Keep.** The owner asked for smart pacing rather than brute force, and calm in the abyss. Watched time means closing the popup doesn't build up outings. Catch memory that grows is the least mechanical option tested. Ideas still surface through search and reveal on purpose. |
| 11 | **Headlamp follows the selection** | Lamp tracks the angle only (current); a steady selection highlight. | **Keep, and finish it.** The sub now holds a forward standoff so the buoy is in front of the bow, and the beam is clamped to its cone. The old test passed even when the beam pointed backward through the hull. The owner asked for this directly. |
| 12 | **Uniform, smaller buoys (0.7)** | Size by buoyancy (v1.0.0). | **Keep.** The owner asked for it, and depth already encodes timing. |
| 13 | **Sparkle with background download and Restart to update** | A check that opens the download page; dialog confirmation for every step (Sol's first version); silent install only on quit. | **Keep.** The owner asked for "like T3 Code". A menu-bar app rarely quits, so an explicit **Restart to update** is needed as well as install-on-quit. **Restarting now checks that pending edits reached disk**, and asks before quitting if they didn't. The quarantine strip on move-to-Applications is restored; without it, App Translocation blocks Sparkle. |
| 14 | **Release build number from one place, and release refuses a non-increasing build** | Rely on a checklist. | Sparkle silently offers nothing when a build number repeats. That would quietly strand every installed copy. |

## Kept from sound

| # | Feature | Alternatives | Decision and why |
|---|---|---|---|
| 15 | **18 recorded takes, default off, toggle in Welcome and Settings** | Synthesized ticks driven by pitch and depth (proposed by Opus); fewer cues. | **Keep the recordings and levels as tuned.** The owner tuned these by ear across several rounds and said they're quiet enough. Synthesis would restart that tuning and risk sounding toy-like. It's recorded as a future option. |
| 16 | **Tactile visuals: pickup bob and ripple, tow light, hatch glint** | Sound only. | **Keep.** The owner's direction was "small juicy feedback" that works with sound off. The capture launch regains a small pop overshoot and a few bubbles, still with no camera shake, and Reduce Motion is respected. |
| 17 | **Feedback timing fixes** | Leave the shared 0.5 s expiry. | Each arrival gets a generation and per-scene consumption, so the hatch that was used always glints. A re-grab cancels a pending landing cue. Fader cues come from the state inside the locked write, so they never credit another writer's change. Players are preloaded, which removes the per-cue disk load on the main thread. |

## Cut or simplified

| # | What | Why |
|---|---|---|
| 18 | `QuietChip`, `QuietKindPicker`, the inspector's separate kind control, and four permanently hidden label nodes per item | Dead or duplicate code; one kind control everywhere. |
| 19 | The stack sidecar storing a whole `Calendar` per stack, replaced by a day key | Never shipped publicly, so it can be simplified before it becomes a compatibility contract. |
| 20 | Per-frame label string building, and spacing that compares every item with every other each frame | Measured: at 400 items, takeover's p95 for an edit frame was 73 ms vs 41 ms on v1.0.0, against a 16.7 ms frame. Cheap input comparison and nearby-only spacing keep behavior the same. |

## Deferred, with reasons

- **Taller stacks or auto-grouping.** Waiting to see whether pairs plus the label budget meet real days; see #4.
- **A shared feedback-event bus** for sound, visuals and haptics. It's the right shape, but a refactor of every play site belongs in its own change after this behavior is pinned by tests.
- **A stable self-signed signing identity**, so Calendar permission survives updates. It needs the release Mac's keychain; it's tracked for the release checklist.
- **Draggable or toggleable clouds**, and the **app-wide edge padding audit**. Both are owner backlog items on the companion board.
- **Revival of a stale pair** when a v1.0.0 writer settles and restores a member between app reads. It's rare, and a fix that can't cause false unstacks needs a lifecycle marker; see the worker report in the PR.
