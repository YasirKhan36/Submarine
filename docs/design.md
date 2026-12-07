# How Submarine works

## One rule: you answer questions, Submarine places things

Every thing stores only what you told Submarine about it. Its position is never stored. It's worked out from those answers and the clock, every frame.

| You tell it | Stored as |
|---|---|
| Task or creature (an idea) | `kind` (stored as `task` or `idea`) |
| How much it matters (one continuous fader, no numbers) | `buoyancy` (0 to 1) |
| A deadline, if there is one (optional clock time) | `due` (with optional clock-time and sub-day lead metadata in `deadlines.json`) |
| How early to bring it back before that deadline | `earlyDays` (or sub-day `leadMinutes` in `deadlines.json`; if unset, more buoyant = earlier) |
| "Keep it on the surface" | `pinned` |

From those, `Sea` in `SubmarineCore.swift` works out one date, **when it surfaces**:

- With a deadline, it surfaces at the deadline minus the lead time.
- Without one, it surfaces at the time it sank plus a rise time set by buoyancy: `90 ^ ((1 − buoyancy) / 0.75)` days. That's the exact inverse of the timed depth scale, so the fader moves things evenly through the timed water: 1 is tomorrow, 0.67 a week, 0.42 a month, just above 0.25 three months.
- At buoyancy 0.25 and below it rests in the **Still Deep** and has no clock at all. It never comes back on its own; it waits until you go down and get it (or drag it up).
- Pinned things are always up.

Something is **up** (on the surface, "think about it now") when it's pinned or its date has passed. Nothing ever sinks again on its own.

**Depth** above the **thermocline** is the time until it surfaces, on a log scale from tomorrow down to three months, so tomorrow and next week sit clearly apart near the top. Below the thermocline is the **Still Deep**, where time stops mattering: the home for things with no date. There, depth is only buoyancy (lighter rests higher), and the Still Deep grows taller with what's in it, so years of ideas never pile up. Deadlines more than three months off wait at the mooring at the top of the Still Deep and cross the thermocline when they're three months away. The bands are named Surface, Shallows (under a week), Twilight (under a month), Midnight (under three months) and the Still Deep. Titles appear beside items, and a depth ruler marks the water.

Buoys are a uniform size. More buoyant things rise faster when the submarine releases them.

**Defaults when you drop something in:** a plain task floats on the surface now; a creature with no date sinks to the Still Deep (buoyancy 0.18) and rests there; a creature or task with a deadline sinks until its lead time before the deadline. Once you move the fader, the defaults stop changing.

## Moving things rewrites the answers (Y → X)

When you drag something to a new depth, Submarine finds the answer that would put it there, and the thing settles where you dropped it:

- **No deadline:** the buoyancy for exactly that rise time (no snapping). The clock restarts from now.
- **Deadline:** how early it surfaces. The deadline itself never moves by dragging.
- **Up through the surface:** it gets pinned to the surface. A creature dragged up through the surface becomes a task.

## Buoy stacks

Lift one surfaced buoy over another. A steel cradle stands up on the lower buoy, the held buoy hovers over it, and a tag says "Let go to stack" (or why the two can't stack). Let go and the buoy drops into the cradle: the lower buoy ducks under the weight and the clamp snaps shut. The lower buoy's lantern comes off for the cradle and goes back on when the pair comes apart. Both tasks must be undated or due on the same calendar day. Click either body or title to select its task. Drag the upper body to peel it off. Drag the lower body to move both.

Hold a pair in the sky until the larger bird lands, then release to settle both. One Undo restores the pair. A pair released beside the sea, below the surface, or over the submarine returns to its surface slot. Peel the upper buoy first to move, tow, or discard a single item, or use the inspector on the individual task.

Each task keeps its own date, buoyancy and surfacing time. When either task is below the surface, the two are drawn at their own depths. A date edit that makes the dates incompatible, a type change, or an individual removal breaks the link. The link uses the calendar and time zone when it was made.

`buoy-stacks.json` lives next to `sea.json` and shares its writer lock. Older CLI and MCP versions can continue to write the sea file. The app checks links when it reads changes, and the sea file records grouped settlement and restoration in a single write each.

## Vocabulary

| Thing | Word in the UI | In the world |
|---|---|---|
| A task | Task | a buoy |
| An idea | Creature | a glowing creature; in the Still Deep it wanders inside its own random reach and now and then pops a little higher before sinking back (purely visual, never saved) |
| A curious idea | Floater | a creature one buoyancy step above the Still Deep (0.2 to 0.25): timeless like the Still Deep, but it wanders up as high as two weeks deep. Only one floater makes an outing at a time. Above the thermocline it stops, flashes once and darts down when approached. A quick click catches it and gives it at least a minute before its next outing. Outing timing uses watched time in the app session; catch counts persist across launches and expire after a day. |
| Now | Surface (in Daylight) | on the water |
| Later | The Deep | under the water |
| How much it matters | Buoyancy | how fast it rises and how soon it comes back |
| A deadline | Deadline (the calendar button, optional time) | a cloud overhead that darkens and rains as the deadline gets closer (drag or scroll a cloud away, or toggle it per task or in Settings) |
| Finish a task | Settle | a bird carries it away |
| Let something go unfinished | Discard | a shark swims in and eats it |
| Add something | Drop it in | the submarine releases it |

Settled and discarded things are removed from the sea file. Undo is available for 6 seconds.

## The two windows

- **The menu bar popup** is for getting things done. It shows the sky (where finishing happens), the surface, and the shallows, where the submarine patrols. The deep is out of sight until you scroll under. The surface pushes back first, and trackpad momentum can't throw you back up through it.
  At rest the popup's water reaches the next 3 days. A faint depth ruler runs down its right edge, with ticks from 3 hours up to 3 months (3 hours, 6 hours, 12 hours, 1 day, 3 days, 1 week, 2 weeks, 1 month and 3 months); its labels appear only when the pointer is near, and a subtle horizon line marks the 1-day transition between hourly and multi-day scale. Drag any point of the ruler to stretch the scale: pull up to fit more time in view, down to spread things apart. The brass knob marks the bottom of the resting view, and a span let go near a tick settles on it. The choice sticks. Settings offers the same depths as a menu, for the keyboard and VoiceOver, and can reset it. Scrolling still dives; the scale changes only when you drag the ruler.
While diving in either view, select a task to keep the headlamp trained on its buoy. Select another buoy to move the beam. Clear the selection or return to the surface to aim with the pointer again.

- **The full window** is for seeing and organizing everything:
  - **Sea:** the whole depth at once, with a ruler on the right edge, plus its own submarine.
  - **Dive Spec:** the panel for whatever is selected. It shows what you told Submarine, Buoyancy, the deadline, and notes.
  - **Tide Table:** what surfaces when.
  - **Settings.**

## Interaction sound

In the sea, a buoy or creature lifts slightly as it comes under drag, the tow point lights when the submarine can take it, and the hatch catches the light as it closes on a saved capture. These cues work with Sound effects off.

Sound effects are on by default. Welcome and Settings share one preference. Enabling it plays the capture cue as a sample. Each action has a distinct recorded texture, with short edits and restrained levels. Most actions rotate through separate takes. The sound follows the visible or saved outcome. [The SonicFinder](https://researchportal.northumbria.ac.uk/en/publications/the-sonicfinder-an-interface-that-uses-auditory-icons/), [Guidelines for the Creation of Earcons](https://www.dcs.gla.ac.uk/~stephen/earcon_guidelines.shtml)

| Interaction | Sound | When it plays |
|---|---|---|
| Dive and come back up | A muffled hydrophone rush down and a small surface splash up | A deliberate gesture crosses the waterline in the menu bar sea. |
| Sink and float | A deep bubble down and a damped lever up | A drag, haul, Float or Sink control, or buoyancy gesture moves an item across the surface and saves. Making a creature into a task uses the lever cue. |
| Settle, discard, and bring back | A cloth release, a receding water wash, or a light clasp | The item enters or leaves Recently Settled after a successful save. |
| Capture | A short, muted wooden tap | The hatch has saved a task or creature. |
| Sonar | A short damped ping | A manual sweep starts, with at least 1.6 seconds between audible pings. |

Typing, ordinary scrolling, movement during a drag, automatic camera moves, scheduled surfacing, and arrivals from outside the app are silent. Unrelated cues have a short gap between them. A higher-priority action or a quick reversal can interrupt the prior cue. Further repeats within the cue's minimum interval stay quiet. Turning the preference off stops any cue in progress.

A listening study should compare sound on and off over repeated sessions, with capture and settling at their normal frequency. Listen through both laptop speakers and headphones. Look for reassurance after capture, a sense of release after settling, and whether a return cue feels like the same action going the other way. Include quick reversals, a long quiet stretch, and a session with VoiceOver. Every action should remain understandable by its on-screen feedback. [Apple accessibility guidance](https://developer.apple.com/design/human-interface-guidelines/accessibility)

The app bundles short, peak-limited edits of CC0 recordings. To regenerate them, run `python3 macos/scripts/generate-sounds.py` on macOS. The script downloads the sources to an ignored cache and uses `afconvert` to decode them. The app build uses the checked-in WAVs.

- Capture and release. [Wood contact](https://opengameart.org/content/100-cc0-metal-and-wood-sfx), [organic UI sounds](https://opengameart.org/content/51-ui-sound-effects-buttons-switches-and-clicks), [fabric rustles](https://freesound.org/people/Kawgrim/sounds/584866/), [clothes movement](https://freesound.org/people/Joao_Janz/sounds/493501/)
- Water and depth. [Hydrophone submersion](https://freesound.org/people/KolbyRFX/sounds/852167/), [gentle water](https://freesound.org/people/Daen23/sounds/431627/), [water contact](https://opengameart.org/content/water-splash-and-sand-footsteps), [water swish](https://freesound.org/people/crcavol/sounds/154648/), [decanter bubbles](https://freesound.org/people/Kinoton/sounds/395556/), [single bubbles](https://opengameart.org/content/bubble-sound-effects)
- Mechanisms and sonar. [Small lever](https://freesound.org/people/LamaMakesMusic/sounds/403560/), [bottle clasp](https://freesound.org/people/_sinny_/sounds/822397/), [sonar](https://freesound.org/people/jbum/sounds/32093/)

## Art

All sea artwork is generated procedurally at Retina (`@2x`) resolution with CoreGraphics in `SeaArt.swift` (`Art`) — no external bitmap assets — paired with matching nautical field-glass chrome and custom canvas emblems in `SubmarineViews.swift`.

- **Lighting & value hierarchy:** One global upper-right key light (matching the sun or moon) drives sky highlights, angled crepuscular light shafts, subsurface caustics, cloud rims, buoy speculars, and submarine deck sheen, while cool water bounce fills undersides. Background silhouettes (coastal shelves, swaying kelp, pelagic fish, abyssal wreck, marine snow) stay peripheral and value-compressed so tasks and ideas always remain the highest-contrast elements.
- **Metaphor-first silhouettes:** Tasks are enameled maritime buoys with a coral-vermilion surface band (shifting to ocean-absorbed sea-glass underwater), riveted brass seam, top lantern beacon that softly pulses with deadline urgency, and a subtle fathom mooring chain when sunk. Ideas are translucent bioluminescent medusa blooms in three deterministic silhouettes whose glow and tendril motion scale with buoyancy.
- **Atmosphere & micro-detail:** The sky shifts gently across real clock hours (dawn, day, golden hour, dusk, moonlit night) with ordered-dithered ocean depths, layered ocean swell, volumetric deadline storm clouds, an illustrated seabird that sheds drifting feathers on settle, splash rings, glossy bubble trails, and soft abyssal silt wisps.
- **Performance:** Animated shapes avoid per-frame `SKShapeNode` tessellation and `glowWidth` in favor of cached `SKTexture` sprites, GPU-scrolling idle wave tiles, and cached layouts, targeting 60 fps under ~10% idle CPU.
