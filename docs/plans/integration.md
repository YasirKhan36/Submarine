# Integrating sea interactions, capture, and updates

The public v1.0.0 release is the base. It establishes the sea file, the MCP launcher, the meaning of depth, and the fast capture path. The two development lines contribute floaters, stacking, capture, and updates on one side, and optional sound and immediate visual feedback on the other.

## Foundation and data

| # | Decision | Alternatives and trade-offs |
|---|---|---|
| 1 | Integrate both development lines on v1.0.0. | Starting from the takeover branch and cherry-picking sound would obscure the public baseline. Reimplementing the features would duplicate the floater scheduler, upgrade fixtures, and sound tuning. Merging the larger line first kept that work and left the smaller sound integration to reconcile. |
| 2 | Preserve pair-aware removal, grouped Undo, and feedback from successful saves. | Taking either side wholesale in conflicts would lose either pair bookkeeping or save-gated feedback. Carry both where their responsibilities meet, including confirmation at the hatch that accepted the capture. |
| 3 | Write the description first, then the task, under the sea lock. Keep the draft until the task is saved. | Writing the task first makes failure unsafe to retry, and a rollback is another write that can fail. Putting descriptions inside `sea.json` would let a running v1.0.0 process erase them by rewriting the fields it knows. A failed sea write can leave a description with no task, which the next description read prunes. Existing records remain readable if the description file is unavailable. A mixed agent edit writes its description first and reports a partial result by item ID if the sea write then fails. |

## Capture and the sea

| # | Decision | Alternatives and trade-offs |
|---|---|---|
| 4 | Keep two-buoy stacks with a steel cradle. Either both deadlines fall on the same day or both are undated. The bottom lifts both to the larger bird and the top peels off. The inspector provides Stack on and Unstack. | Automatic day groups would handle density with fewer gestures but would replace the requested manual grouping. Taller stacks need more headroom and make completion scope harder to read. A pair can settle together. Sinking remains an individual action, so the pair previews only the release it can accept. |
| 5 | Use boxless labels and leader lines, with up to three whole-word lines for surface titles at rest and two underwater. Bound the label rows and reveal hidden titles on hover or selection. | Cards made the surface busier. A single readout hides every title except the active one. Unlimited rows pushed the capture hatch out of the 24-task popup. A fixed budget trades some simultaneous labels for visible controls and reachable buoys. Reserving the draft label’s footprint lets new text redraw without moving existing labels. |
| 6 | Keep 9.5 pt base title text. | 10.5 pt improves the smallest reading size but reduces room for words and goes against the direction to make titles smaller. The full sea scales the text further. Showing full text on interaction leaves room for a separate legibility pass. |
| 7 | Use an optional one-line description, separate from Details, available during capture. Keep shorthand parsing without moving focus on punctuation. | Renaming Details would remove the distinction between a short caption and longer notes. Moving the caret on a colon made the hatch and CLI interpret the same deadline differently. A visible field supports direct entry while shorthand still works. |
| 8 | Keep the joined Task and Creature control, typed date on the right, surfacing controls revealed by the date, and one active hatch. | The old compact form leaves less room for a description, while nested controls and parallel forms duplicate decisions and draft state. A single owner and an empty, valid, or invalid date state make the draft and its placement predictable. Surface a write failure where the person can retry. |
| 9 | Use a 400 × 540 popup, a three-day resting reach, and a discreet vertical depth ruler. | A fixed scale cannot fit both a glance and longer deadlines. Pinch can change depth scale accidentally in a control already used for diving. A ruler makes scale a deliberate, reversible action with visible stops. |
| 10 | Pace floater outings by watched time and keep a short-lived record of repeated catches. | Per-scene random rolls created a burst of outings on reopening. Fixed cooldowns treat repeated catches like unrelated ones. Shared watched time avoids offscreen buildup. Catch history reduces repetition and leaves deliberate rediscovery to search and reveal. |
| 11 | Position the submarine to light the selected buoy from the bow, within the lamp’s forward cone. | An unrestricted aim can point through the hull even though its angle matches the buoy. A selection highlight alone lacks the requested follow behavior. The submarine repositions smoothly and keeps the beam forward while turning. Once the buoy is within the cone, the beam follows it from the actual rendered lens. |
| 12 | Use uniformly smaller task buoys (0.7 at the base scale). | Sizing by buoyancy makes deep and surface tasks look like different types. Depth already encodes timing. Uniform sizing makes the task bodies consistent and leaves room for labels. |

## Updates and feedback

| # | Decision | Alternatives and trade-offs |
|---|---|---|
| 13 | Download and verify updates in the background, offer **Restart to update**, and install a staged update on ordinary Quit. Check pending edits and offer to keep an unsubmitted capture before termination. | A link to GitHub leaves later installation manual, while a modal prompt for every step interrupts a menu-bar app. Install-on-quit alone is easy to miss for an app that seldom quits. The explicit restart provides a visible choice. The move-to-Applications path also retains the v1.0.0 quarantine handling that avoids running the moved copy from App Translocation. |
| 14 | Centralize the package version and reject a release whose Sparkle build number does not advance. | A checklist can miss a repeated number, in which case Sparkle silently offers no update. Verifying against the previous published build protects installed copies. Disposable fixtures can supply their own previous build. |
| 15 | Keep the 18 tuned recordings, with one default-off preference shared by Welcome and Settings. | Synthesized ticks offer more variation but would discard the listening and level work. Fewer cues would reuse more of the same sound and lose distinctions between opposite actions. |
| 16 | Keep pickup bob and ripple, tow light, a source-hatch glint, and a small capture overshoot that respects Reduce Motion. | Sound alone gives no confirmation with effects muted. Larger motion can hide the object or shake the whole view. A small response at the target makes its outcome legible in place. |
| 17 | Tie feedback to the scene and generation that can consume it, clear landing cues on re-grab, and confirm fader transitions under the store lock. Reuse audio players. | Shared timeouts can retire a cue before its hatch sees it. Comparing a fader’s start and end outside the lock can credit an external writer. Loading each sample on demand adds work to the interaction. Targeted state changes cover these cases without routing all feedback through a new event system. |

## Simplification and remaining limits

| # | Decision | Alternatives and trade-offs |
|---|---|---|
| 18 | Remove unused chips, the duplicate kind control, and permanently hidden label nodes. | Leaving these in place keeps two controls to maintain and allocates nodes that never draw. |
| 19 | Keep the calendar recorded when a pair is created. | A stored day key is smaller, but checking an edited deadline requires the original calendar and time zone. Recomputing in the current time zone could split a pair after travel. |
| 20 | Compare label inputs before constructing text and limit spacing work to nearby items where possible. | Retaining string construction and global comparisons preserves implementation structure at a measured cost. At 400 items, the takeover’s p95 scene CPU time for an edit frame was 73 ms, up from 41 ms in v1.0.0. In a separate interleaved comparison of the combined layout before and after spacing bands, the 400-item edit p95 fell from 93 ms to 62 ms and the idle p95 from 64 ms to 22 ms. A 60 fps frame has 16.7 ms, and concurrent compiler load affected the p95 runs. |

Taller stacks, automatic grouping, a shared feedback layer, draggable clouds, and the overall padding audit remain separate changes. A v1.0.0 writer can settle and restore a pair member between reads. A fix needs a marker that distinguishes restoration from ordinary edits without changing the v1.0.0 file contract.

v1.0.0 requires one manual upgrade because it has no updater. The loopback update fixture checks data and installation behavior. Permission continuity with ad-hoc signing, downloaded-app behavior, and supported OS and hardware combinations need separate release verification.
