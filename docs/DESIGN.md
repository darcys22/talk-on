# TALK-ON — game design

Implemented design, updated 29 November 2026. This document describes the playable
build, rather than a promise of a six-to-ten-hour finished campaign. See the
[README](../README.md) to play and [Architecture](ARCHITECTURE.md) to change it.

## Experience and setting

The player is a lone forward air controller in an elevated observation post,
watching a contested valley through narrow windows or from an open roof.
The fictional setting combines mid-century field radios with heavy industrial
construction: painted steel, brass, bakelite, timber, leather, paper and cloth.
Machinery is tactile and deliberate. Information has a physical source.

The work is the game: observe, measure, plot, tune, enter an order, check the
pilot and control release. The player is responsible for the numbers. A printed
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

## Continuous observation post

The imported room is 11×8 metres. Its floor is 30 metres above valley datum; the
roof is 3.6 metres higher. Downstairs windows have a narrower clear observation
band, so going upstairs has a practical advantage. Shelves, manuals, headphones,
a thermos, mug, tool rack and service details add working character above the
walking routes. Props should not become arbitrary floor obstructions.

The steel open-grating stairs climb west along the local front wall. A clear
foot approach and aisle separate them from the plotting table. A ROOF ACCESS
sign is saddle-clamped to the handrail. Walking continuously changes body and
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
- **R** carries or stows the proper stereo rangefinder. **P** places its tripod
  and immediately enters the sight. The instrument can be used optically only
  when placed. R leaves or re-enters a nearby placed unit; P picks it up again.
- **Tab** raises the handboard. Lowered, it sits low at the bottom-right; raised,
  it remains readable beside the plotting board or radio.
- **M** raises a handheld read-only map. Measuring and drawing belong to the table.
- **Q** raises a worn mechanical watch with a wrist, strap, hand and coat cuff.
  Its independent hour/minute/second hands share the wall clock's time of day.
  Clicking the dial records a time snapshot. Q puts the arm down again.

The rangefinder retains its world bearing/elevation when the player walks away.
It has separate authored coarse/fine pan and elevation wheels, an adjustable
range drum, a built-in magnetic compass and lowered numeric windows. The player
aligns the stereo view, leaves the eyepiece and records bearing and distance.
Tripod placement needs clear, flat support on the operator's floor. It is
rejected over the shaft, stairs or furniture. Use/pickup requires arm's reach
and the same floor. These actions never teleport the operator or rotate the body
to a distant deployed instrument.

## Plotting, notebook and references

The rebuilt drafting deck is 4.2×2.94 metres with a 3.8-metre-wide plotting sheet.
Its base has proper joinery, shaft, quadrants and independent side clamp wheels.
Either clamp drags the deck through 15–55°. The paper, ink and mounted cards move
with the hinge; the base and observer remain in place. Walking clearance and
ceiling clearance are checked over the full angle range.

The chart is north-up and uses the assignment's actual geographic bounds,
landmarks, river and roads. The same EN coordinates drive the landscape and
strike calculations. Each chart has an origin keeping its three-digit radio grid
valid, including southern and western rotated sectors. Grid increments are 10 m.
There is no automatic target marker revealing an enemy's exact location.

Small near-edge pencil choices leave most of the sheet for work:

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

The printer is its own small table beside the orders typewriter. Its physical
FIELD/RADIOS selector chooses between two kinds of reference:

- **FIELD:** recorded bearing, range, grid and any noted AIR frequency, with large
  distinct figures rather than a dense paragraph.
- **RADIOS:** the preset/callsign/type/mode/frequency records the player explicitly
  noted by clicking an R-number. It can print without a completed target plot.

Cards are authored 13×9 cm objects with readable condensed typography. Up to 16
can coexist, each retaining an immutable snapshot and independent placement.
Drag a card freely around the clipboard, chart or radio front. Right-click that
card to discard it; a right-drag still looks around. Printing another card does
not replace the previous one. Notes changing do not update old printed ink.
Cards never gate, fill, validate or choose a target order.

## Radio machinery and procedure

Five independently programmable receiver memories, R1–R5, share the cabinet's
main power supply. Each retains type, frequency, mode, power, volume and squelch.
The memory selector, type/tuning wheels, signal meter and secondary controls sit
on the right receiver face. Matching numbered lights on the front and side show
the active memory. Clicking an R-label records its saved channel/callsign without
selecting, tuning or powering it.

The model supports VHF AM, UHF AM, FM and HF with USB/LSB/AM choices. Current
mission AIR flights use distinct randomized VHF AM channels on 25 kHz steps.
Other radio types remain configurable machinery, not additional ground-dialogue
mission systems. VHF receive coverage starts at 108 MHz; transmit starts at 116 MHz.
Main power has an 8-second warm-up. Volume must be audible for contact; opening
squelch admits background hiss and does not tune the receiver.

The front prioritizes the work performed most often: six grid digit drums,
coarse/fine attack-heading wheels and a vertical action column with the handset /
TRANSMIT at the top, CLEARED HOT in the middle and ABORT below. Confirm and REPEAT
sit nearby. Settings are readable physical displays; there is no pilot text,
countdown or strike-status display on the cabinet.

The operational sequence is:

1. Power and warm the machine.
2. Select a radio memory, type/mode and flight frequency.
3. Manually enter the target grid and attack bearing.
4. Key the handset or press TRANSMIT. The sent packet is frozen.
5. Read the pilot's grid/heading on the wall printer. A readback can be garbled.
6. Confirm a matching readback, or request REPEAT. Confirmation dispatches the
   aircraft; it does not authorize weapons.
7. Return to that aircraft's channel for the approach. During its run-in,
   CLEARED HOT authorizes release. ABORT works until release, including after clearance.
8. Observe the strike and assess the ground result.

The protocol is deliberately simplified game procedure. It is not a complete
real-world JTAC nine-line, voice-radio or DCS aircraft simulation.

## Concurrent flights and timing

A conversation belongs to an aircraft, not to a receiver preset. Other channels
remain usable while it is sending, awaiting a readback check, inbound or running
in. Two presets on the same net reach the same call. They cannot spawn a duplicate
flight. Tuning another channel does not overwrite the original packet or stop
that aircraft's clock.

| State | Implemented behavior |
| --- | --- |
| Sending | 3 seconds, then a readback on that flight's channel |
| Readback | Correct contact is required to receive/confirm; an unanswered call expires after 90 seconds without consuming the sortie |
| Inbound | Independent aircraft ETA; another channel can be worked meanwhile |
| Run-in | 12-second clearance window; only the correct channel can clear/abort |
| No clearance | One go-around, with 30 seconds before another run-in; then return to base |
| Release/abort/return | Retire that call independently; identified visuals/sounds have bounded lifetimes |

An aircraft already cleared can release even if the operator switches channels.
A different flight's clearance or abort cannot affect it. Power loss does not
freeze inbound aircraft; return to a working correctly tuned receiver to answer.
Completion waits for every live call. Once targets are destroyed, fresh calls are
refused while remaining calls resolve and the report is prepared. Leaving,
restarting or a forced assignment end clears calls, planes and transient voices.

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
sorties are unlimited. Sending/repeating a full order adds 12 exposure; short
instructions add 4. At 50/75 exposure, nearby mortar impacts shake and detune the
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

The audio bed contains wind, generator and low radio noise, with paper,
teleprinter, switch/squelch, aircraft, whistle and impact sounds. Aircraft and
impacts are spatial, attenuated and capped. Concurrent runs share an aggregate
gain budget. One-shots and aircraft have explicit stop deadlines; pause,
abandonment, restart and completion cannot leave a sustained effect running.
MUTE/UNMUTE is always available during play. Pilot communication is text, not
recorded speech; there is no music or voice acting in this build.

## Implemented scope and extension direction

The current playable scope is one reusable authored post interior/roof, three
fixed regional profiles, nine selectable assignments, the full three-lesson
introduction and seeded procedural assignments. It includes simultaneous
four-role flight control, physical plotting/notes/references, portable optics,
watch/clock/wind readings, local progression and Windows/Linux/Web exports.

This is not yet the originally envisioned long narrative campaign. Bespoke
interiors per post, moving ground fronts, voiced dialogue, a campaign resource
economy, multiplayer, achievements, cloud saves and Steam publishing are not
implemented. Future work should deepen the existing physical workflow and add
content through the campaign/assignment system, rather than create parallel
station screens or special-case launch paths.

`tools/ci_check.sh` covers the real gameplay, persistence, menu, coordinate,
radio, paper, model-interaction and audio contracts. Repeatable actual-scene
captures check the visuals. See [Architecture](ARCHITECTURE.md) for implementation
boundaries and [art source notes](../art_source/README.md) for authored anchors.
