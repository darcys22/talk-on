# Runtime architecture

TALK-ON has one session authority, a data-driven campaign and separate
controllers for physical instruments. The same assignment entry point is used
by play, restarts, headless tests and review captures. There is no second
single-aircraft implementation or index-based mission launcher.

## Module ownership

| Module | Owns | Does not own |
| --- | --- | --- |
| `Campaign` | Post/mission catalog, prerequisites, deterministic assignment generation, resolved tutorial lessons, local completion records | Live units, camera movement, radio calls |
| `Game` autoload | Current assignment/profile, scenario clocks, units/damage/score, notebook and reference-card registry; domain events | Rendering controls or choosing a radio on the player's behalf |
| `Radio` | Five channel presets, two receivers, issued PTT transactions and one conversation registry keyed by aircraft | Printed references, aircraft meshes, audio players |
| `Main` | Scene composition, menus/session entry, input routing and choosing the nearest visible interaction | Campaign generation, radio timing or prop construction |
| `Tower` | Imported room/equipment, post-local navigation/roof geometry, wall paper and instrument anchors | Mission policy or target-order values |
| `Valley` | Rebuildable terrain/scenery, live units, independent identified planes and temporary/persistent strike visuals | Radio confirmation or scoring rules |
| `Player` | Walking/look, camera, held compass/map/handboard/watch | Station teleports or aircraft control |
| `RangingTool` | Portable instrument state, tripod placement/reach, retained world aim, optical readings and real adjustment parts | Moving the observer to the instrument |
| `MechanicalRadio` | Imported knobs/levers/meters/readouts and pointer-to-radio operations | A second copy of radio state |
| `WorkshopControls` | Drafting-deck hinge/clamps and FIELD/RADIOS printer selector | Plot calculations or card snapshots |
| `WorldSurface` | Camera rays and native input mapped onto a paper SubViewport | A full-screen station mode |
| `MapView` / `HandboardView` / `RadioManualView` | Plotting, note editing and facing manual pages | Entering the manual radio grid |
| `CardDrag` | One authored physical card per registry serial, printed-face viewports, placement/drag/discard | Mutating the printed snapshot |
| `VoiceRadioController` | Voice settings, OpenAI PTT orchestration, bounded speech queues and local evaluation | Aircraft state or hidden objective truth |
| `RadioInterpreter` | Strict transcript-to-instruction schema | Plot correction, channel selection or game mutations |
| `VoiceRecognition` / `VoiceSynthesis` | OpenAI protocols for one bounded utterance | Domain validation or UI |
| `VoiceDevice` / `VoiceVault` | Microphone/playback and automatic local encrypted credentials | Channel/call scheduling |
| `Sound` | Room channels, bounded identified spatial voices and finite-effect deadlines | A separate aircraft conversation state machine |

Original GLBs, textures and audio are assets. Blender/Python generators run
outside the game. `ImportedAssets` caches packed scenes; `StaticBatch` merges
fixed scenery while preserving moving equipment and identified units/effects.

## Assignment lifecycle

1. Atlas pins select a post dossier; clicking an unlocked mission row starts it
   directly. `Main.start_assignment(post, mission, seed)` calls
   `Game.start_assignment`.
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
   Current teaching lives in `mission.guidance`; `mission.orders_notice` holds
   one replaceable preparation, new-lesson or completion notice. `orders_changed`
   refreshes the incoming paper and its finite typewriter cue without rebuilding
   Valley units or writing to the radio log. Tactical `mission.orders` stay intact.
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
The map uses that definition's chart bounds, river endpoints, water width and global landmarks.

`Campaign` reserves meadow clearings across all assignments at each fixed post
and for the chosen layout at a generated post. Each entry in `valley.clearings`
holds global east, north and radius in metres. `ValleyLandscape` converts the
landmarks and clearings into the post frame, seeds its own generator from the
landmarks and leaves the road, water and window views open. It groups repeated
models by asset and 520 m cell. `ValleyAssets` applies the GLB mesh transform
once per instance and retains the resulting transforms and bounds on each
MultiMesh. The landscape parent carries the post rotation.

The continuous ground mesh stores local metres in UVs and a field tint per
parcel. Its shader combines roads, riverbanks, water and crop rows with a
two-channel map of ground shadows and gravel lanes. Live contact shadows update
separately from that map. The four surrounding ridge meshes stay separate from
the ground batch so their bounds leave the space around the observer clear.

`Valley` rotates parked vehicles in the post frame. The ground shader
combines their baked contact masks with a world-aligned sun projection
outside the live shadow distance. These masks add no geometry to the
optical query. A damaged vehicle moves to the persistent ground marks
with its transform intact. Its material override leaves the other instances
of the same GLB untouched.

Every assignment has a grid origin. Post 09 retains its original origin for the
introductory chart; rotated/generated sectors choose an origin below their chart
bounds. Grid conversion and printed chart labels use `Game.grid_origin`, keeping
all playable locations representable by spoken three-digit east/north grid groups.
Do not rotate a bearing value to make a visual appear correct: fix the frame
conversion at the owner boundary.

## Optical readings

`RangingTool` supplies one measurement snapshot for the rangefinder eyepiece,
rear AZT/RNG/ELE windows and recorded notes. Azimuth uses global north-clockwise
yaw, range is the live horizontal distance from the optical origin to the nearest
visible surface rounded to a metre, and elevation uses positive-up pitch rounded to 0.01°. The body
has only those three measurement windows; the tripod wheels update their shared
state. The optical overlay owns the shared drawing/click layout for its three readings.

The broad eyecup crops the live 3D camera view. Its displayed magnification is
`tan(normal_fov / 2) / tan(optical_fov / 2)`.
Rangefinder wheel input changes a retained 2–12° optical FOV (default 4°);
the physical zoom wheels provide coarse/fine adjustments. Zoom does
not change aim, notes or observer pose. Equipment reset restores its
default FOV; leaving or picking up the instrument preserves it.

Ranging queries actual visible scene meshes with cached native triangle BVHs,
including multimesh instances. Groves retain CPU copies of their exact rendered
instance transforms, avoiding renderer readback for queries. Camera and measurement share the authored optical
origin. The compatibility renderer moves the optical near plane to 2.5 m only
when a conservative box around the near view is clear. This preserves depth
precision on distant trim. A nearby object restores the 25 mm clip, and the
measurement ray always starts 25 mm from the optical origin.
No mission truth supplies a correct distance. A no-return reading is
explicit and cannot be copied as an old range. Placement keeps the observer's
camera active until a separate eyepiece/R interaction enters the sight.

## Radio and aircraft

`Radio.presets` stores R1–R5 type/mode/frequency; `receivers.A/B` stores assigned
preset, volume, squelch and RX activity. `program_memory` is the side panel's edit
selection; `tx_slot` is the front's transmission choice. Station power/warm-up is
shared. No caller temporarily changes a selected memory to answer a domain query.
MechanicalRadio derives LOAD indicators from the programmed memory and receiver
assignments. Reloading the same memory succeeds without clearing an active RX
state; a changed assignment retires the old RX state.

`begin_transmission(id)` issues an immutable context. `finish_transmission` commits
it on release. `submit_instruction(context, parsed)` is the sole operator-command
path. `cancel_pending_transmissions` invalidates network work while preserving
ongoing aircraft calls; session stop also retires those calls. Contexts carry a
session generation, sequence, channel, flight, call ID and pass, and are consumed
once. A delayed callback cannot target the currently selected channel by accident.

`Radio.conversations` remains keyed by flight. Per-contact `drafts` accumulate
explicitly spoken fields; there is no `Game.target_order`. Readback confirmation,
repeat, correction, clearance and abort are typed instructions using the same
validation path. No provider can create a plane or execute a method name chosen
by a model. Grid syntax/state/contact checks belong to Radio, not a prompt.

`Radio.traffic` carries identified operator/pilot messages including net, flight,
call/pass, recipients and priority. Game prints operator traffic and emits
`radio_traffic` immediately; pilot ink waits in a bounded canonical queue.
`speech_audible` schedules it 400 ms after actual playback at positive gain, never
on synthesis completion. Failure/unavailable speech uses one explicit paper
fallback; cancellation, retuning and expired call/session identities discard
pending ink. Message IDs deduplicate aliases and callbacks. This wall-clock
queue flushes even while the battlefield is paused, without extending a flight.
Voice consumes only pilot traffic. Instructor teaching and lesson
handoffs use incoming orders and never enter this conversation stream. Radio and
strike notices use ordinary `say` and are not automatically spoken. Unmonitored pilot traffic does
not magically appear on the printer. Both receivers independently filter the net;
same-net monitoring deduplicates playback. Retuning/power loss cancels affected
playback, and message validity rejects stale queued approach speech.
`Radio.receiving_slots` owns physical RF connection. `monitoring_slots` also
requires positive speaker volume. Playback validation uses physical connection,
so turning a knob to zero does not permanently discard an active line. Audibility,
paper timing and successful cue delivery remain separate from that connection.

The approach cue has a bounded 8-second delivery allowance followed by a 30-second
run. `speech_delivered` is successful on-air completion, never cancellation or a
muted callback. An absolute per-pass cap prevents network delay/repeats extending
an approach. `aircraft_run_started(call_id,flight,aim,heading,duration)` uses the
actual run duration; Valley and Sound do not infer it from the current receiver.

## Voice, devices and credentials

`VoiceRadioController` composes device capture, OpenAI recognition,
interpretation and prepared pilot synthesis. Its instruction-ready signal is
applied by Main through Radio. Provider output never mutates Game. The interpreter
receives only the transcript and minimal contact context, not unit coordinates,
notes, cards or a hidden correct answer. The actual public callsign and an
allowlisted procedure phase are captured on PTT down and supplied to the
interpreter. Schema output is validated again locally. Command evidence treats
readback/read back/read-back and punctuation equivalently without rewriting raw
ink or figures. A short 'correct over' is accepted only after a delivered readback.
Negated, questioned or reported commands remain nonauthorising.

Typed voice `error_occurred` signals remain visible in settings and print as
voice-service notices on the wall log during play. Radio refusals also stay on
that paper, without HUD popups or duplicate pilot lines. Non-radio equipment
errors retain their brief HUD notice. Routine voice `status_changed` updates
remain in settings, and normal interaction success or tutorial prose does not
enter the HUD. Incoming orders update on mission and objective events; the radio
log follows its identified text events.
The controller labels errors with the OpenAI step that failed.
Settings distinguish saved controls from unsaved edits; network previews and
tests require applying those edits first.
`transcript_ready` carries final speech to Main before LLM interpretation.
`Radio.record_transcript` validates its issued, released transaction and prints
the operator's words once without granting command authority. Submission uses
that same transcript, preventing rewritten or duplicate operator ink. Cancelled,
stale results cannot write another conversation.

Capture uses 24 kHz mono PCM16. OpenAI
recognition uploads one in-memory PCM WAV to the file-transcription endpoint on
PTT release, using `gpt-transcribe`; no OpenAI recognition token or WebSocket is
created. The previous shipped streaming-model default migrates automatically.
OpenAI pilot speech uses prepared Realtime audio. HTTP/WebSocket wrappers
own deadlines, sanitized errors and cancellation. Known provider error codes and
request-field names identify rejections without exposing arbitrary provider text.
Token acquisition precedes socket
processing and its connection deadline; late tokens after cancellation cannot
open streams. Speech is buffered, bounded and
checked before playback, with explicit stop deadlines on both platform backends.
Each job creates one response and validates response/message/content identities
and event IDs. Final transcript snapshots are compared without silently changing
figures, callsigns or negation. Missing audio/transcript and actual mismatches
have distinct diagnostics.

`VoiceAudio.radio_pcm` applies 330–3000 Hz Butterworth filtering, gentle saturation,
finite 6 ms fades and a 0.65 peak cap before either platform's mixer. Silence remains
silent and duration stays unchanged. Clean microphone preview bypasses this
pilot-only filter. `Sound` gates the quiet idle hiss with receiver squelch and
volume; its finite receiver cue starts with audible playback, never printed text.

Browser `assets/voice/local_voice.js` supplies getUserMedia, Web Crypto/IndexedDB,
resampling and Web Audio playback through JavaScriptBridge. This bypasses the
single-threaded Web sample backend's missing capture/effect features. Native uses
AudioStreamMicrophone/AudioEffectCapture on a muted capture bus and finite WAV
playback. Microphone input is never routed audibly back into the room. Focus loss,
pause, device loss and session exits cancel capture and discard late results.

Browser credentials are encrypted with a generated non-exportable AES-GCM key,
with a unique nonce per save and a stable IndexedDB name across versioned URLs.
Voice settings carry a binding-schema version. Loading unversioned legacy T
PTT changes it once to E and persists the marker; other bindings are preserved.
Normal settings saves mark the current version, so an explicit later T rebind
survives reload. Binding migration rewrites settings through the existing device
boundary. Legacy alternate-provider settings and credentials are removed while
preserving the OpenAI key and current controls.

Desktop credentials use automatically generated local encryption in app-data,
outside the repository. No unlock passphrase, shared API key or server is used.
`persist_settings=false` is an explicit host option set before constructing test
scenes; fixtures cannot load/save real user credentials or preferences.

Local evaluation reports contain configuration/transcripts/latencies/usage,
never credentials or raw audio. Provider tests replace the transport/device seam;
production has no test mode or hidden command facade.

## Paper and interaction

The wall-side drafting deck has a 5.2 × 2.25 m paper surface and a matching
1872 × 810 plotting viewport. MapView fills the sheet with a grid at one east/north
scale, padding the displayed bounds while retaining the full sector and valid
radio grids. Tools occupy a narrow left strip; titles, instructions and snapshot
readouts stay off the plotting paper. The held reference map keeps its original
1240 × 900 layout. Paper, ink and mounted cards follow the authored hinge.

RadioManualView renders `data/radio_manual.json` onto the authored book pages
through the same WorldSurface boundary. Main owns the current spread; Player
owns the held pose/visibility and cover occlusion. It can coexist with notes
without switching input or camera modes.

Notebook readings and printed cards never write spoken drafts. A target order
comes only from what the operator transmitted and what the interpreter extracted.

Recorded notebook rows carry stable IDs and text/value snapshots. Printed radio
rows also carry source/continuation IDs, and their click regions use the visible
glyph bounds. Notes and free writing share one full-height scroll container.
Reference cards have independent serials, immutable snapshots, mounts, offsets
and stacking order; the active-card getters are selection views of this registry.
There is one card implementation, not a replacement card on every print.
`CardDrag.mount_scale` and `mounted_size` own the authored 13×9 cm card's physical
print dimensions: ×1.4 on printer/clipboard, ×6 on map, ×4 on radio. Both paper
guards consume that same size. Hits, drag grab offsets, clipping clearance and
edge clamps follow the visible mesh; restored/default placements are clamped too.
While held, the card uses clipboard size in front of all four paper corners;
its source-local grab point stays under the pointer. Destination sizing applies
on release without rewriting the printed snapshot.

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
