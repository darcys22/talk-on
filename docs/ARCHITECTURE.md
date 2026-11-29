# Runtime architecture

TALK-ON has one session authority, a data-driven campaign and separate
controllers for physical instruments. The same assignment entry point is used
by play, restarts, headless tests and review captures. There is no second
single-aircraft implementation or index-based mission launcher.

## Module ownership

| Module | Owns | Does not own |
| --- | --- | --- |
| `Campaign` | Post/mission catalog, prerequisites, deterministic assignment generation, resolved tutorial lessons, local completion records | Live units, camera movement, radio calls |
| `Game` autoload | Current assignment/profile, scenario clocks, units/damage/score, manual target order, notebook and reference-card registry; domain events | Rendering controls or choosing a radio on the player's behalf |
| `Radio` | Five stored receiver configurations and one conversation registry keyed by aircraft | Printed references, aircraft meshes, audio players |
| `Main` | Scene composition, menus/session entry, input routing and choosing the nearest visible interaction | Campaign generation, radio timing or prop construction |
| `Tower` | Imported room/equipment, post-local navigation/roof geometry, wall paper and instrument anchors | Mission policy or target-order values |
| `Valley` | Rebuildable terrain/scenery, live units, independent identified planes and temporary/persistent strike visuals | Radio confirmation or scoring rules |
| `Player` | Walking/look, camera, held compass/map/handboard/watch | Station teleports or aircraft control |
| `RangingTool` | Portable instrument state, tripod placement/reach, retained world aim, optical readings and real adjustment parts | Moving the observer to the instrument |
| `MechanicalRadio` | Imported knobs/levers/drums/readouts and pointer-to-radio operations | A second copy of radio state |
| `WorkshopControls` | Drafting-deck hinge/clamps and FIELD/RADIOS printer selector | Plot calculations or card snapshots |
| `WorldSurface` | Camera rays and native input mapped onto a paper SubViewport | A full-screen station mode |
| `MapView` / `HandboardView` | Paper drawing and note editing | Entering the manual radio grid |
| `CardDrag` | One authored physical card per registry serial, printed-face viewports, placement/drag/discard | Mutating the printed snapshot |
| `Sound` | Room channels, bounded identified spatial voices and finite-effect deadlines | A separate aircraft conversation state machine |

Original GLBs, textures and audio are assets. Blender/Python generators run
outside the game. `ImportedAssets` caches packed scenes; `StaticBatch` merges
fixed scenery while preserving moving equipment and identified units/effects.

## Assignment lifecycle

1. The atlas selects a post and mission. `Main.start_assignment(post, mission,
   seed)` calls `Game.start_assignment`.
2. `Campaign.launch` checks the saved prerequisites and creates a bundle. Its
   seeded generator resolves the geography, targets, wind, AIR nets, chart bounds
   and grid origin together. Tutorial followups are already prepared lesson data.
3. A replaced session emits `session_stopped`. `Game` installs the post and
   valley definition, then emits `post_changed` when that definition differs.
4. `Tower` and `Valley` configure/rebuild from the installed profile. `Game`
   initializes live state and emits `mission_started(assignment_snapshot)`.
   `Main` then resets the operator and portable equipment in the new post frame.
5. `Game.tick` advances the scenario and every radio conversation. Tutorial lesson
   handoffs replace units/orders/contacts while retaining the operator, tuning,
   notes, cards and plotting marks.
6. `leave_assignment` stops a session without reporting success. Completion uses
   the same `session_stopped` event to clear calls, planes and transient sound,
   then files progress and emits `mission_ended(result)` for the debrief only.
7. Debrief returns to the atlas. Retry uses the stored `{post_id, mission_id, seed}`
   tuple, so it repeats the same geography instead of generating another post.

Completion cannot overtake another live aircraft call. New calls are rejected
after all targets are destroyed or the session has stopped. Operational time
expiry can still force an end; cancellation clears every outstanding run.

## Coordinates and geographic truth

**Global EN** is metres east/north of the post. `Game.world_of(Vector2(e, n), height)` maps it to
Godot X/Z as `(e, height, -n)`. Zero bearing is global north; bearings increase
clockwise. Compass readings, strike headings, mission clues and map plotting
all use this frame.

**Post-local X/Z** describes the fixed room, furniture, stair flight, roof shaft
and spawn. The tower rotates by the negative profile heading around Y.
`Tower.post_to_world` and `world_to_post` are the shared conversion boundary.
Walking, sliding, floor selection, tripod support/furniture checks and roof-ray
occlusion convert through that frame. The room floor remains at world Y30 and
the roof at Y33.6; authored model Y0 is placed on that floor.

`Campaign` transforms geography once into global EN. `Valley` builds the
continuous ground in the terrain profile's basis and places roads, river,
landmarks and units from the same definition. A definition hash controls scenery
rebuilds, so a new random seed rebuilds even when the category ID stays `random`.
The map uses that definition's chart bounds, river endpoints and global landmarks.

Every assignment has a grid origin. Post 09 retains its original origin for the
introductory chart; rotated/generated sectors choose an origin below their chart
bounds. Grid conversion and printed chart labels use `Game.grid_origin`, keeping
all playable locations representable by the radio's three-digit east/north drums.
Do not rotate a bearing value to make a visual appear correct: fix the frame
conversion at the owner boundary.

## Radio and aircraft

`Radio.sets` holds R1–R5 configuration. These are receiver memories, not five
extra aircraft. `Radio.conversations` holds one call per flight. A call stores an
identified run ID, phase/timer, frozen target packet, heard readback, clearance
and go-around count. The packet contains the contacted flight, original grid and
heading, channel/type/mode and originating memory. It contains no reference card.

`current_conversation()` identifies the tuned net even during temporary power
loss. Operator methods separately require working contact. `active_conversations()`
and `has_active_calls()` are the global scheduling queries. Callers must name the
specific/tuned conversation rather than asking for a fallback global phase.

The phases are sending, readback, inbound and run-in. All calls tick independently.
The same flight cannot be duplicated through another memory. A readback expires
after 90 seconds without acknowledgement; an uncleared flight gets one go-around.
Timeout, abort, return and session stop retire that aircraft's call.

`aircraft_run_started(call_id, flight, aim, heading, duration)` starts an identified
visual/sound run. `aircraft_run_cancelled(call_id)` cancels that run only. Valley
uses a model registry; Sound uses a bounded pool. Neither infers plane identity
from the currently selected receiver.

## Paper, manual orders and interaction

`Game.target_order` contains only the manually entered grid and attack heading.
The contacted aircraft comes from tuning. Notebook readings and printed cards
never write that draft.

Recorded notebook rows carry stable IDs and text/value snapshots. Printed radio
rows also carry source/continuation IDs, and their click regions use the visible
glyph bounds. Notes and free writing share one full-height scroll container.
Reference cards have independent serials, immutable snapshots, mounts, offsets
and stacking order; the active-card getters are selection views of this registry.
There is one card implementation, not a replacement card on every print.

`Main` routes visible pointer input by distance and foreground occlusion. Native
paper controls receive events through `WorldSurface`; authored mechanisms receive
world-ray hits. Captured drags retain ownership through release, including over
HUD controls. Right-click versus right-drag is deferred so erasing a card/note
cannot consume a look gesture. Held tools and the roof deck prevent interaction
with equipment behind them. Menu deployment and restart are the only session
transitions; no station action teleports the observer.

## Sound and resource lifetime

Room loops and UI/paper sounds have named channels. Identified aircraft use one
call-ID registry over up to four flyby/whistle pairs; impacts use four spatial
voices. Attenuation, distance caps and aggregate gain budgets keep simultaneous
runs quiet. One-shot and aircraft deadlines explicitly stop sources rather than
relying exclusively on a backend's `playing`/`finished` state.

`session_stopped` stops transient voices. `shutdown` releases players and waits
for the audio mixer before a headless process exits. Finite effects remain finite
even if a source accidentally has a loop flag. Generated sound clips have no
runtime synthesis path. Paper face viewports and discarded card nodes are freed
with their owning serials; replaced scenery is freed with its branch.

## Verification and extension

`tools/ci_check.sh` is the authoritative suite list. Tests exercise the real main
scene and pointer routes, domain concurrency, grid/coordinate round trips,
persistence in isolated files, seeded reproducibility and actual mixer buffers.
`TestSession` lives under `tests/support`; it builds isolated fixture progress
and calls the same production assignment API. It is excluded from exports and
is not a compatibility mode in runtime code.

Add a fixed post or mission in `data/campaign.json`, using existing templates or
adding a template in `data/missions.json`. Keep the post profile, geography,
orders, map bounds and grid origin coherent. Add imported props through the
existing authoring pipeline and named-anchor contracts. Add behavior to the
module that owns it, then extend its meaningful suite. Avoid a second startup
path, shadow radio phase, duplicate audio timer or test-only runtime fallback.
