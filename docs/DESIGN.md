# TALK-ON — game design

Implemented design, updated 30 November 2026. This document describes the playable
build, rather than a promise of a six-to-ten-hour finished campaign. See the
[README](../README.md) to play and [Architecture](ARCHITECTURE.md) to change it.

## Experience and setting

The player is a lone forward air controller in an elevated observation post,
watching a contested valley through narrow windows or from an open roof.
The fictional setting combines mid-century field radios with heavy industrial
construction: painted steel, brass, bakelite, timber, leather, paper and cloth.
Machinery is tactile and deliberate. Information has a physical source.

The work is the game: observe, measure, plot, tune, enter an order, check the
pilot and control release. The player is responsible for the numbers and speaks them over push-to-talk. A printed
reference is useful because it preserves information, not because it unlocks a
button. The conflict is seen at a distance, through its terrain, radio traffic,
aircraft, impacts and aftermath.

The main design pillars are:

1. **Manual procedure creates the challenge.** Instruments help the player work;
   they do not silently solve, validate or enter the target order.
2. **Physical information stays readable.** A persistent pointer operates the
   equipment; a handboard carries observations across stations.
3. **Waiting aircraft create overlapping work.** A controller can prepare one
   task while another flight is inbound, then return to the right channel.
4. **The post is the player's place.** Movement, stairs, windows, roof and retained
   instrument aim form one continuous space.
5. **Progression adds pressure after understanding.** Training is patient;
   operational missions add wind, close friendlies, limited sorties and exposure.

## Home screen and progression

The home screen is a country atlas with selectable tower pins and an assignment
dossier. Selecting a post shows its three missions, completion marks and locks.
Clicking an unlocked mission enters it directly; locked rows only preview their
details. There is no separate start button.
It previews a destination; it does not move the operator. Deployment begins the
selected assignment through the campaign's single session entry point.

| Post | Physical facing | Surroundings | Mission sequence |
| --- | --- | --- | --- |
| 09 / River Sector | North | Farm fields, a river crossing, church, barn and crossroads | First light; Armour at the crossroads; Danger close |
| 14 / Quarry Ridge | 118° | Slate palette, quarry roads, compact landmarks and a narrow watercourse | Quarry supply road; Ridge armour; Chapel counterattack |
| 22 / Estuary Watch | 242° | Coastal palette, wide tidal water, causeway and renamed coastal references | Estuary supply run; Causeway armour; Coastal danger close |

The exact facing is a developer reference here; the player reads bearings from
instruments. Posts reuse the finished room/equipment family, with real rotation
and different regional geography. This build does not have three separately
modelled architectural interiors.

**First light is mandatory.** It is a three-lesson untimed introduction. Finishing
all lessons unlocks the other posts and generated assignments. At each post,
success opens the next mission. Completed missions can be replayed. Progress and
best result records are local, in `user://campaign.cfg`; there is no account or
cloud-save service. Abandonment awards nothing.

The bottom of the atlas offers **Random field assignment** after training.
It chooses a biome family and creates a seeded field post with a facing across
all 360 degrees, moved landmarks/roads/river, a coherent enemy formation,
separated friendlies, wind and distinct AIR channels. Geographic clues are built
from that actual arrangement. A retry repeats the stored seed. A fresh dispatch
creates another seed. The country atlas is a strategic selection screen;
regional EN charts are independent around each selected post, not one streamed
country-sized world.

The operator's guide remains available on the atlas. It explains the whole
workflow. The wall radio drill is deliberately narrower: it explains that
machine's power, selection, tuning, target entry and transmission sequence.

## Landscape

The room and roof are the walkable space. From the windows the nearest
features are a farm lane, a cottage and cart shed, fences and telephone lines.
Beyond them, gaps in orchard rows and hedgerows reveal the town, church,
barn and river crossing. Broad oaks, tall poplars along the banks and darker
stands of fir give the woods distinct edges at a distance. The ridges wrap
around the post so there is a horizon behind the stairs as well.

The skyline and the ground tell the same story through binoculars. Shopfronts
face a street, mills sit on the edges of town, and paths join the yards to
the fields. Ripples, gravel, crop rows and soft shadows share the ground
surface. Buildings and trees have real depth and can obscure one another.
The same post keeps its settlements and trees between assignments. Generated
posts reproduce their layout when restarted with the same seed.

Trucks and tanks park at varied angles relative to the post. The canvas
folds, tailboards, road wheels and luggage are part of the 3D models.
Scorched vehicles retain their shape and position after the smoke clears
and remain visible through lesson changes until the assignment resets.

## Continuous observation post

The imported room is 11×8 metres. Its floor is 30 metres above valley datum; the
roof is 3.6 metres higher. Downstairs windows have a narrower clear observation
band, so going upstairs has a practical advantage. Shelves, manuals, headphones,
a thermos, mug, tool rack and service details add working character above the
walking routes. Props should not become arbitrary floor obstructions.

The steel open-grating stairs climb west along the local front wall. A clear
foot approach and aisle separate them from the plotting table. Walking continuously changes body and
eye height through the real tread run to a guarded roof opening. Neither a tool
nor a station button changes floors. The roof's perimeter guard stays below
eye level, leaving a clear view of the valley.

Orders and the dedicated card printer share a rear corner. The wall clock and
radio-log typewriter occupy the centre. One integrated radio cabinet stands in
the other corner beneath its drill sheet. Its front faces the operator; tuning
and secondary controls are on the cabinet's actual right face. The spanner rack
is offset from the high vent. There are no transport buttons for the plot table,
transmission desk or tuner.

A braced roof mast carries large wind direction/velocity meters. Above them is
a real stitched, hollow fabric windsock on a rotating cantilever. It extends and
flutters with wind and droops in calm. Its hanging envelope clears the mast,
fork and meter hood. The sock points away from the wind's source; the printed
wind-from reading stays a global bearing at every post orientation.

## Movement and held equipment

The mouse pointer remains visible. Right-drag changes gaze; movement alone does
not capture the pointer or dismiss an instrument. WASD walks. Left-click/drag and
mouse wheel operate controls where they are in the world. Captured drags release
reliably over paper or HUD controls. Shift gives fine adjustment where supported.

- **B** raises binoculars directly into their optical view along the current gaze.
  **B** again or **V** fully stows them. They provide a quick look and a mil-scale
  range estimate; there is no second click-to-enter step.
- **C** raises a handheld magnetic sighting compass. Its sight and magnified card
  reading allow a target bearing to be read to 0.1°. Click to record it. It remains
  a held instrument, not a compass mounted on the window.
- **R** carries or stows the rangefinder. **P** places its tripod without entering
  the sight. Click its eyepiece or press R nearby to look through it. R leaves the
  placed unit; P picks it up again.
- **Tab** raises the handboard. Lowered, it sits low at the bottom-right; raised,
  it remains readable beside the plotting board or radio.
- **M** raises a handheld read-only map. Measuring and drawing belong to the table.
- **Q** raises a worn mechanical watch with a wrist, strap, hand and coat cuff.
  Its independent hour/minute/second hands share the wall clock's time of day.
  Clicking the dial records a time snapshot. Q puts the arm down again.

The rangefinder retains its world bearing/elevation when the player walks away.
It has separate authored coarse/fine pan, elevation and zoom wheels, live
geometry-based ranging and a built-in magnetic compass. The eyepiece has a broad rounded
aperture, fine concentric reticle and three red readings across its top:
AZT bearing, RNG metres and signed ELE elevation. Its rear instrument bank
shows the same values in the same order. Bearing resolves to 0.1°, the set
ground range to one metre and elevation to 0.01°; positive elevation points upwards.
The tripod's coarse/fine angle wheels update those three body readings. The
player aims at the visible surface under the crosshair and clicks a reading
to record it, inside the sight or on the instrument. RNG uses horizontal distance
from the instrument lens to the nearest visible geometry for map plotting. Sky
or no return shows dashes and cannot produce a range note. Magnification reflects the actual camera
projection. The mouse wheel zooms the rangefinder between 2° and 12° camera FOV,
starting at 4°. The physical zoom wheels provide coarse and fine adjustments.
Zoom persists through leaving, carrying and replacing the instrument,
and resets with a new assignment. Binocular optics retain
their separate mil scale and range estimate.
Tripod placement needs clear, flat support on the operator's floor. It is
rejected over the shaft, stairs or furniture. Use/pickup requires arm's reach
and the same floor. These actions never teleport the operator or rotate the body
to a distant deployed instrument.

## Plotting, notebook and references

The lower drafting deck is 5.6×2.5 metres with a 5.2×2.25-metre plotting sheet,
set back along the front-left wall to open the central walking aisle.
The grid fills the wide paper, retaining equal east/north scale and the full
sector. Tool choices sit in a narrow left strip, with no title, instruction
banner or snapshot readout across the plotting surface. Reference cards can
be placed freely over the grid. The deck's base has proper joinery, shaft,
quadrants and independent side clamp wheels.
Either clamp drags the deck through 15–55°. The paper, ink and mounted cards move
with the hinge; the base and observer remain in place. Walking clearance and
ceiling clearance are checked over the full angle range. The held map keeps
its original proportions.

The chart is north-up and uses the assignment's actual geographic bounds,
landmarks, river and roads. The same EN coordinates drive the landscape and
strike calculations. Each chart has an origin keeping its three-digit radio grid
valid, including southern and western rotated sectors. Grid increments are 10 m.
There is no automatic target marker revealing an enemy's exact location.

Small pencil choices along the left edge leave the grid clear:

| Tool | Gesture and result |
| --- | --- |
| BEARING | Drag from an origin to set a bearing ray; adjust it by dragging |
| CIRCLE | Drag from a centre to set a distance circle; adjust its radius |
| POINT | Mark an intersection/position and record its fix on the handboard |
| MEASURE | Drag a complete measured line; read bearing and line distance |
| Origin grip | Move a construction's origin without replacing the construction |
| Right-click | Erase that construction or point |
| WRITE GRID / measurement click | Record the chosen observation; never enter radio digits |

The handboard begins as blank paper with one heading. Instrument snapshots,
plotted fixes, clock times, saved-channel notes and clicked radio-log rows appear
in order. Recorded rows and free writing share the full usable page and scroll
together. Right-click erases only the chosen recorded observation. Mounted cards
must not steal text focus or make typing impossible elsewhere on the sheet.

Every visible wrapped log row is independently clickable. Clicking copies
exactly its ink, including a continuation row, with a stable source identity.
This is a note, not a parser that writes the heading, grid or frequency controls.
New traffic cannot alter an already copied observation.

The printer is its own small table beside the orders typewriter, facing the
central aisle in line with the plotter. Its physical FIELD/RADIOS selector
chooses between two kinds of reference:

- **FIELD:** recorded bearing, range, grid and any noted AIR frequency, with large
  distinct figures rather than a dense paragraph.
- **RADIOS:** the preset/callsign/type/mode/frequency records the player explicitly
  noted by clicking an R-number. It can print without a completed target plot.

Cards use an authored 13×9 cm source with readable condensed typography. Up to 16
can coexist, each retaining an immutable snapshot and independent placement.
Printer/clipboard instances are 18.2×12.6 cm; chart references are 78×54 cm;
radio references are 52×36 cm. Actual click, clamping, guard and collision bounds
follow each visible size. Preset cards prioritise large memory/frequency columns,
with callsign and type/mode alongside. The clipboard still holds the entire card.
Drag a card freely around the clipboard, chart or radio front. Right-click that
card to discard it; a right-drag still looks around. Printing another card does
not replace the previous one. Notes changing do not update old printed ink.
Cards never gate, fill, validate or choose a target order.

## Held radio manual

**N** opens an authored sixteen-page field manual with facing pages, a stitched
cover, page block, spine and a supporting hand/cuff. Page-turn controls live on
the paper. It remains open alongside the raised handboard, including while using
PTT, and blocks interaction with machinery behind it. It does not move the player.
The selected spread remains available when stowed and raised again.

Its short-brief drill covers machine/A-B setup, spoken numerals, initial calls,
heading versus target bearing, readback acknowledgement, repetition, correction,
clearance, abort, two-aircraft work and lost contact. Worked numbers are fictional.
Original text adapts terminology from public Army and Marine references recorded
in `data/radio_manual.json`; the present drill is not a full nine-line syllabus.

## Voice radio machinery and procedure

The cabinet has two actual receive paths, A and B, backed by five channel memories
R1–R5. Memories store type/modulation/frequency; receivers store their assigned
memory, volume, squelch and activity. A separate selector chooses the transmit
receiver. Programming another memory does not select it for transmission.

The front has a separate early-style bell earpiece and transmitter microphone,
a clearly labelled held PUSH TO TALK key and a two-position A/B transmit lever. Each receiver
has its own frequency/memory window, volume knob, binary squelch lever and receive lamp;
a TX lamp and microphone modulation meter show the current transmission. The
right face holds memory selection, type/mode, coarse/fine tuning, signal meter,
assign-to-A and assign-to-B buttons and the single station MAIN POWER lever.
LOAD A/B indicators show steady green only when the side-selected memory is
assigned to that receiver and station power is on. Unassigned lenses stay dark;
button presses and signal strength cannot make them flash green. These
assignment indicators are independent of transmit selection and live RX activity.
There are no grid digit drums, heading wheels or confirm/repeat/clear/abort
buttons. Reference cards can still be freely placed on the cabinet.

The types remain VHF AM, UHF AM, FM and HF with USB/LSB/AM choices. Current AIR
contacts use distinct randomised VHF AM channels on 25 kHz steps. Other types
remain configurable machinery. Main power has an eight-second warm-up; channel
memories do not each contain a separate power supply or warm-up timer.

**E** is held push-to-talk and **X** switches A/B, both rebindable in settings.
A one-time saved-settings migration changes the old default T to E while keeping
other custom keys. Choosing T again after migration remains supported.
PTT also works by holding the physical talk key, microphone or earpiece. Use requires being near
the cabinet on its floor; it does not teleport or change the observer's camera.
Press starts capture and freezes the recipient/net context. Release commits the
recording. Switching after release cannot redirect an asynchronous result.
Focus loss, pause, device loss and leaving reach during capture cancel reliably.
The microphone is never locally monitored into the speakers.

Instructor guidance and lesson progress appear on incoming orders. The radio
log retains operator/pilot conversation, radio notices and actual strike progress.
The wall log records the operator's final recognized words and pilot replies,
including refusals and voice-service errors. Radio text never appears as a HUD
subtitle or red popup. Brief screen notices remain for non-radio equipment errors.
Pilot replies print about 400 ms after their voice first becomes audible, never
while synthesis is merely preparing. Unavailable speech or global mute uses one
canonical paper fallback. Cancellation or an obsolete receiver/call suppresses
pending ink. Operator speech prints after final recognition as before.

The procedure is:

1. Power the station; select a channel memory and set type/mode/frequency.
2. Assign channels to receivers A and B; choose the transmit receiver.
3. Hold PTT and speak the callsign, target grid and attack heading; release.
4. Listen and check the same pilot message on the wall log. Coordinates and
   leading zeroes are spoken digit by digit.
5. Explicitly confirm a matching readback. Ask for repetition if unclear, or give
   an explicit correction when numbers are wrong. Acknowledging a wrong readback
   still authorises the pilot to use that grid: AI does not solve the player's plot.
   Readback/read back/read-back and normal punctuation are equivalent. A direct
   'Anvil, correct, over' acknowledges a delivered readback; a question, quotation,
   negation or correction with new figures does not.
6. On approach, transmit the callsign and 'cleared hot' to authorise release.
   'Abort' cancels before release, including after clearance was accepted.
7. Observe and assess the actual strike.

Both receivers monitor independently, including B while A is used for transmission.
A's own receive path is suppressed during PTT. Two monitored aliases of the same
net play one pilot utterance. Simultaneous different nets may overlap; each has
ordered messages, its own volume and a consistent pilot voice. Conversation text
and countdowns remain on the wall printer, never the cabinet's main readouts.

## Speech and local settings

The atlas and pause menu expose VOICE SETTINGS. OpenAI handles recognition,
interpretation and pilot speech through one instruction schema and deterministic
aircraft rules. APPLY & SAVE applies the edited settings; previews and connection
tests require saving pending edits first. Errors identify the failing OpenAI step.
The AI extracts an action, recipient, grid/heading and need for clarification.
It is not given enemy/friendly positions or hidden target answers, cannot pull
numbers from the handboard/cards and cannot directly mutate game state.
Incomplete, ambiguous, negated, stale or duplicated instructions do not execute.
Only final transcripts enter the command path. The interpreter receives the
public callsign and conversation phase captured on PTT down so a short readback
acknowledgement has context. It cannot repair an explicitly wrong recipient.

OpenAI recognition uploads a bounded in-memory WAV after PTT release using
`gpt-transcribe`. No partial recognition can act, microphone audio is never
written to disk, and the recipient captured when PTT began does not change.
Known provider error codes and
request fields identify rejections without printing raw provider messages.

The player supplies an OpenAI API key. Save uses an automatically generated local
encryption key with no passphrase or unlock prompt. Browser encryption uses a
non-exportable Web Crypto AES-GCM key and IndexedDB, named consistently across
versioned Pages URLs. Desktop uses encrypted app-data outside the project.
Forget keys/clearing site data removes saved browser credentials. The running
client can decrypt and use the saved key; this is not a trusted-server vault.
Credentials never belong in Git, exported packs, diagnostic logs or evaluation
files. There is no shared game key, hosted key broker or local helper service.

Settings offer microphone selection, a local three-second record/playback test,
provider connection checks, pilot preview and bindings. Pilot voices are visibly
disclosed as AI generated. Provider/network errors appear as connection problems,
not invented pilot acknowledgements. Fully buffered pilot audio is bounded and
prepared from the same canonical text printed on the wall. Numbers are expanded
explicitly for speech. OpenAI speech transcripts are checked against that prepared
text before playback. Failed synthesis leaves the printed message available.
One request owns one correlated response, message and audio part; duplicate
session updates cannot launch or mix another pilot line. Harmless readback
spacing and unambiguous contractions are equivalent, while different figures,
callsigns, added words or missing negation remain failures.

Pilot audio uses a 330–3000 Hz speech band, gentle amplifier colour and short
boundary fades, with no added clip hiss or increased gain. Receiver squelch owns
the background noise gate; volume changes both speech and hiss, including zero
without losing the active transmission. Native and browser use the same PCM.

Local evaluation reports include model configuration,
transcripts, interpreted fields, stage latency, failures and available usage data.
Keys and raw audio are excluded from exports. These measurements establish
performance from actual game turns without replaying commands.

## Concurrent flights and timing

A call belongs to an aircraft/net, not a preset or A/B slot. The existing registry
supports independent sending, readback, inbound, approach and run-in states.
Each PTT has an immutable issued identity, session generation, recipient net,
call identity/pass and sequence. Applying a result revalidates it and consumes it
once. A different pilot's callsign cannot silently move the message to another net.
An initial spoken order can accumulate missing fields per contact; corrections
are explicit. No legacy global manual target-order draft remains.

| State | Implemented behavior |
| --- | --- |
| Readback | Correctly monitored channels receive the pilot; unanswered acknowledgement expires after 90 seconds |
| Inbound | Independent aircraft ETA while other channels remain usable |
| Approach cue | At most 8 seconds for the identified clearance request to be delivered |
| Run-in | 30-second clearance window with matching aircraft animation and release deadline |
| No clearance | One go-around, then return under the existing policy |
| Late or stale result | Reject; never backdate a clearance or abort to recording time |
| Completion/abandon/restart | Retire calls, capture, requests, queued speech and transient effects |

A successful on-air cue can start the run earlier; the capped cue allowance means
a pass resolves no later than 38 seconds after its scheduled approach cue.
Mute, off-channel reception, failed synthesis, repeats, retuning and provider
retries cannot hold a flight forever or extend its deadline. The battlefield
continues during network processing. Normal explicit game pause remains separate.
A validated abort acts immediately without waiting for its spoken acknowledgement.
A previous clearance stays effective until an abort is actually accepted.

The protocol is simplified fictional game procedure, not an operational JTAC
nine-line or a complete DCS aircraft simulation.

## Aircraft, effects and consequences

The four aircraft roles are data-driven:

| Callsign | Role | Arrival / effect |
| --- | --- | --- |
| Magpie | Strafing fighter | 40 s ETA; a 200 m narrow line of fire, effective against infantry/trucks |
| Hornet | Rocket attacker | 60 s ETA; four rockets, useful against vehicles and infantry |
| Anvil | Dive bomber | 75 s ETA; one concentrated bomb, effective against heavier targets |
| Drover | Level bomber | 120 s ETA; six spaced bombs, larger error and wind drift |

Available flights vary by assignment. Weapon spread, vulnerable target types,
blast radius and dispersion come from `data/aircraft.json`. The operator's attack
heading matters for line weapons and nearby friendlies. All current targets and
friendly groups are stationary formations; there is no running ground-battle AI.

Independent imported aircraft can appear together. Temporary airborne bomb/smoke
visuals fade and are freed; they do not leave black triangles suspended in the
sky. Ground impact marks and wreckage remain through tutorial lessons, then clear
on a fresh assignment. The player observes consequences through the same optics.

Operational assignments end on objective completion, time expiry, exhausted
sorties or tower loss. Confirming a sortie consumes it in operations; practice
sorties are unlimited. A complete target order or correction adds 12 exposure; clearance and abort
add 4. Repetition, status and readback acknowledgement currently add none. At 50/75 exposure, nearby mortar impacts shake and detune the
radio; 100 exposure knocks out the tower. Tutorial exposure cannot cause failure.

Current scoring is target percentage minus 40 points per friendly loss and 5 per
full transmission beyond four; tower loss subtracts 50. Operational success needs
at least half the targets destroyed, no friendly losses and no tower-loss result.
A/B/C/D thresholds are 95/75/50/25. These are prototype tuning values, not a final
campaign economy. Tutorial reports OK after its complete lesson sequence.

## Training sequence

**Lesson 1 — Observe and plot:** identify trucks east of the barn, keep bearing /
range observations, plot a fix and perform a complete controlled strike.

**Lesson 2 — Tripod and preset radios:** tanks at a crossroads introduce retained
tripod aim, fine adjustments and separately programmed AIR memories.

**Lesson 3 — Wind and attack heading:** infantry near friendlies introduce wind,
a safe approach, narrow effects and the value of checking/aborting a run.

There is no tutorial mission deadline or exposure punishment. New teaching orders
appear after a destroyed target group and outstanding calls resolve. The observer,
equipment settings, notebook, physical references and plot remain in place.
Incoming orders replace the current tactical brief, teaching and handoff notice
for each lesson. Preparing the next target and finishing the tutorial update this
paper without adding instructor or teleprinter lines to the conversation log.
Hints follow the current work and tuned conversation, including unresolved
other-flight calls. Training never fills the radio's target order automatically.

## Art, sound and presentation

All instrument/prop changes use finished original Blender geometry and retained
source: housings, profiles, joinery, shafts, fasteners, bezels, glass, wear and
readable instrument markings. Moving mechanisms are independent nodes. Paper
content is rendered as ink on the model. The country atlas is an editable
engraved-style SVG with coastlines, contours, waterways, roads and selectable
post pins. Mission cards and completion marks use the existing field-station
palette and typography.

Pilot speech is generated by OpenAI; there is no prerecorded voice acting or music.
The audio bed contains wind, generator and low radio noise, with paper,
teleprinter, switch/squelch, aircraft, whistle and impact sounds. Aircraft and
impacts are spatial, attenuated and capped. Concurrent runs share an aggregate
gain budget. One-shots and aircraft have explicit stop deadlines; pause,
abandonment, restart and completion cannot leave a sustained effect running.
MUTE/UNMUTE is always available during play. Pilot communication is spoken and printed; generated speech has explicit cancellation and playback deadlines.

## Implemented scope and extension direction

The current playable scope is one reusable authored post interior/roof, three
fixed regional profiles, nine selectable assignments, the full three-lesson
introduction and seeded procedural assignments. It includes simultaneous
four-role flight control, physical plotting/notes/references, portable optics,
watch/clock/wind readings, local progression and Windows/Linux/Web exports.

This is not yet the originally envisioned long narrative campaign. Bespoke
interiors per post, moving ground fronts, authored narrative dialogue, a campaign resource
economy, multiplayer, achievements, cloud saves and Steam publishing are not
implemented. Future work should deepen the existing physical workflow and add
content through the campaign/assignment system, rather than create parallel
station screens or special-case launch paths.

`tools/ci_check.sh` covers the real gameplay, persistence, menu, coordinate,
radio, paper, model-interaction and audio contracts. Repeatable actual-scene
captures check the visuals. See [Architecture](ARCHITECTURE.md) for implementation
boundaries and [art source notes](../art_source/README.md) for authored anchors.
