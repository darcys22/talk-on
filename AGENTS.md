# Working on TALK-ON

Read [README.md](README.md) for the player workflow,
[docs/DESIGN.md](docs/DESIGN.md) for implemented game rules and direction,
and [docs/ARCHITECTURE.md](docs/ARCHITECTURE.md) for code ownership and contracts.
Keep these documents aligned with shipped behavior. The user wants a coherent,
finished implementation for this scope, with duplicated and obsolete paths removed.

## User requirements that constrain changes

- Keep the pointer visible; hold right mouse and drag to look. Operate machinery
  on the 3D objects. No station-entry prompts, modal station screens or station teleport buttons.
- Visual equipment changes require finished Blender-authored props, imported as
  GLBs with editable source retained. Include construction, materials, fasteners,
  wear and readable details. No single-primitive placeholder props, even for tests.
  Machinery needs actual independently moving wheels, levers, drums and hands.
  Paper ink, terrain and temporary strike effects can use their existing generated
  rendering paths; do not replace a mechanical instrument with a GUI panel.
- Inspect actual rendered scenes after visual changes, including 1440×900 and
  960×600, moving parts, reach, occlusion, readability and clipping. Validate the
  finished model, not a substitute primitive. Retain reproducible authoring tools.
- The compass stays handheld. B opens binoculars directly along the current gaze;
  B/V fully stows them. R carries/stows the rangefinder or enters/leaves a nearby
  placed unit. P places it without entering the sight, or picks it up. R or a click
  on the eyepiece enters a nearby placed unit. Leaving or using a distant tripod
  never moves the observer.
- The rangefinder retains world aim and has its own magnetic bearing and range
  windows. Its eyepiece top row and rear three-window bank share AZT/RNG/ELE
  readings. Keep only those three windows; the tripod's wheels update them
  without duplicate display panels or residual label plaques underneath.
  RNG continuously measures the visible surface under the reticle using actual
  scene geometry, expressed as horizontal metres for plotting. Sky/no return
  shows dashes and cannot create a range note. No manual range drum or moving
  coincidence cue. Mouse wheel and physical coarse/fine zoom wheels change
  magnification, derived from the actual camera projection. Zoom persists with
  the instrument until reset and never changes its aim or records notes.
  Q raises a worn watch with the same time-of-day clock as the wall clock.
  Clicking instrument readings records snapshots on the handboard.
- N opens the authored radio manual. Its two facing pages turn on the book; it
  remains usable beside Tab notes and during held PTT. It must occlude controls
  behind it, preserve page position, and never move the observer. Keep the book
  free of the red ribbon bookmark.
- M raises a read-only held map. Plot on the lower 5.6 × 2.5 m drafting deck along
  the front-left wall: drag rays,
  circles or measured lines, adjust them and mark intersections. Side clamps tilt
  the deck 15–55°; paper, marks and cards follow while the base stays upright.
  The grid fills the plotting paper with equal east/north scale and the whole
  sector visible. Tool choices stay on the left; no title, instruction banner or
  snapshot readout covers the paper. Reference cards can sit anywhere on the grid.
- Notes and free writing use the whole sheet and scroll together. Clicking a
  visible radio-log row copies that exact row. Right-click erases individual notes
  or cards; a right-drag across them still looks. Resting notes sit low on the right;
  Tab raises them, including beside the radio and plotting table.
- Reference cards are small, movable, optional snapshots. FIELD/RADIOS is a real
  printer selector. Several cards coexist and can be moved/discarded independently.
  They never fill or gate the spoken target order. Do not add a card-required step.
  Keep their figures readable: 18.2 × 12.6 cm on printer/clipboard, 78 × 54 cm
  on the plotting paper and 52 × 36 cm on the radio. CardDrag owns mount sizes;
  visual meshes, guards, hits and clamping must agree, including edge grabs.
  During a drag, keep the whole card visible in front of the raised clipboard.
  The card printer faces the central aisle, aligned with the wall-side plotter.
- The radio is one authored dual-watch cabinet. Front: separate early-style
  earpiece and transmitter microphone, a held PUSH TO TALK key, A/B
  two-position transmit lever, separate receiver volume/squelch toggles, frequency windows and RX/TX
  lamps. Side: program R1–R5 type/mode/frequency and assign memories to A/B. One
  MAIN POWER action. Grid/heading drums and confirm/repeat/clear/abort buttons are
  removed: instructions are spoken. Pilot chatter/countdowns belong on the log.
  LOAD A/B is steady green only for the selected memory's exact receiver assignment
  while powered; unassigned lenses stay dark, with no press or signal flash.
  Keep radio text on the wall log: the operator's final transcript, pilot replies,
  procedure refusals and voice-service failures. No radio subtitles or error popups.
  Pilot speech must start audibly before its printed reply: ink follows by about
  0.4 seconds. Provider preparation alone cannot print it. Voice unavailable/global mute
  uses a canonical paper fallback; cancelled, retuned or stale speech adds no ink.
  Receiver volume is speaker gain, never a disconnection; squelch gates idle hiss.
  Incoming speech uses bounded narrowband radio filtering on both platforms.
  Settings retain their own provider diagnostics. Centre-screen notices are only
  for non-radio equipment errors, never routine tutorial or copied-note prose.
- Five channel memories are distinct from two receivers. Programming selection
  must not change TX selection. Monitor A and B independently; same-net aliases
  must not duplicate a pilot or call. Capture an immutable net/call/pass context
  on PTT down; never route an asynchronous result using the current selector.
- Voice uses OpenAI for recognition, command interpretation and pilot speech through
  one instruction schema. Do not restore alternate providers or comparison paths.
  AI extracts what was spoken; deterministic Radio rules
  validate it. Never send hidden target positions or silently fix/fill numbers
  from notes, cards or mission truth. Supply the actual public callsign and
  conversation phase so short readback acknowledgements have context. Harmless
  spelling, punctuation and spacing changes must not reject an explicit command;
  raw transcripts, recipients and spoken figures remain unchanged. Partial
  recognition cannot trigger actions.
- API credentials are user supplied and local only. Generate an encryption key
  automatically; no passphrase or unlock prompt. Browser keys use Web Crypto /
  IndexedDB, desktop app-data encryption. No credentials in repo, exports, logs,
  evaluation reports or test fixtures. Tests explicitly disable persistence.
- E is held PTT, X switches A/B by default; settings allow rebinding. Operate only
  near the radio. Release/focus loss/pause/device loss must end capture. Late or
  duplicate results cannot act after a cancelled call, pass or session. No global
  battlefield pause for network latency; use the bounded voice approach window.
- Each aircraft has its own call and run. Responses/confirmation/clearance/abort
  require the correctly tuned channel; aliases of one flight are not more planes.
  Other channels remain usable. Every lifecycle exit must release calls and runs.
- The wall drill teaches machine operation from power and A/B programming through spoken grid/heading, checked readback
  and spoken run-in clearance. The opening guide teaches the general mission. Radio-log
  paper under the clock is the conversation/strike-progress display.
  Instructor teaching, lesson introductions and preparation/completion notices
  belong exclusively on incoming orders, including each lesson's current AIR nets.
  Update paper through orders_changed; never disguise teaching as radio traffic.
- Stairs climb continuously to the roof; no floor/optic teleport. Floor heights,
  roof shaft, authored treads and navigation must agree. Retain clear aisles at all
  table angles. Keep the stair rails clear of signs and their mounts; tools stay clear of the vent.
  The elevated windsock points downwind and clears its mast/hood when hanging.
- The home screen is a country atlas: posts, mission lists, saved unlocks and a
  generated-assignment section. Mission rows launch directly when unlocked; post
  pins select a dossier, and locked rows remain nonlaunching previews. Complete the three-lesson untimed tutorial first.
  Keep the startup brief to six short workflow steps and a small control footer;
  detailed guidance belongs on the typewriter, wall drill and held radio manual.
  Fixed and generated posts must change the actual environment and orientation,
  with a matching map and valid grids. Restart repeats the current seed.
- Keep sound quiet, spatial and finite. Multiple runs share a fixed gain budget.
  Explicitly stop one-shots/flybys; never regress to a sustained loud tail.

## Architecture boundaries

- `Campaign` owns catalogs, prerequisites, deterministic bundles and local progress.
  `Game.start_assignment` is the sole startup path. Install profile/geography/grid
  origin before `mission_started(assignment_snapshot)`. Do not add an index launcher.
- `Game` owns session/domain state. `session_stopped` handles completion, abandonment
  and replacement cleanup. `mission_ended(result)` reports a finished assignment;
  abandoning must not award progress. Menus return to the atlas after debrief.
- `Radio` owns receiver memories and one conversations registry keyed by aircraft.
  Query the current or explicitly named call; never add a shared fallback phase.
  Per-contact spoken drafts are separate from notebook/reference cards; there is
  no legacy spoken target order or button-command path.
- `Tower` owns post-local room/navigation transforms and anchors. `Valley` renders
  the installed geography. Keep EN/global north consistent through compass,
  wind, map, orders and strike geometry. Use the shared transform helpers.
- `Main` composes and routes input; controllers own their instruments. Use native
  WorldSurface input on paper and actual authored hit anchors on mechanisms.
  Preserve capture/release and foreground/deck occlusion.
- Voice providers/capture/playback are under `scripts/voice`; Main orchestrates
  domain contexts and structured radio traffic. No provider mutates Game/Radio.
- `Sound` has one identified spatial-flight path. Do not retain parallel legacy
  voices, timers, invented primary-aircraft state or fixture-only runtime adapters.
- Tests use isolated Campaign profiles and `tests/support/test_session.gd` through the
  production assignment path. Never write the user's progress or mute preferences
  from tests. Test/tool helpers are excluded from game exports.

## Definition of done

Run the relevant meaningful tests during development, then the required full
`tools/ci_check.sh` checks before publishing gameplay/architecture changes. Inspect
actual renders for visual work, and verify the Web build when browser behavior
matters. Do not write tests that merely restate an implementation. Update the
README/design/architecture and authored anchor notes when their contracts change.
Keep changes grouped by responsibility and remove unused code instead of leaving
compatibility aliases. No new framework or abstraction without a concrete owner
and use. Follow the user's current repository/publishing instructions; pushes to
main run Windows/Linux/Web builds and Pages deployment.
