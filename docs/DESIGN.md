# TALK-ON: design summary

Short version of the design doc, kept next to the code.

## Pillars

1. **The procedure is the game.** One strike takes eight to ten manual
   steps. Nothing is automated, and skipping a step has a visible cost.
2. **Everything has a physical source.** Measurements live on instruments,
   handwritten notes, printed cards, instrument readouts and the wall radio log. Controls live on the
   3D equipment. A persistent pointer operates them; right-drag looks around.
3. **You stay at the observation post.** The tower room and its open roof
   are the only set. The war is something you observe and hear over the radio.
4. **Slow machines create planning.** The radio warms up, aircraft take
   time to arrive, the rangefinder traverses slowly. Good players use the wait.

## Setting

Tower 9, a concrete observation post above a contested river valley in an
invented war, alternate 1950s. Valve radios, brass and bakelite. You are the
lone air controller. Access to the ground below is sealed; supplies come up
by dumbwaiter. An internal steel stairway leads to the observation roof.
The imported room is 11×8 metres, with narrow observation windows, a large
sloped drafting table and clear walking aisles. Orders and the small-card printer share one
rear corner; the clock and conversation printer occupy the centre of that
wall. One radio cabinet stands beneath a suspended operator's drill in the
other corner. Its transmission controls face the room; its tuning controls
face inward from the cabinet's right side. Wall shelves, manuals, a thermos, mug,
headphones and a tool rack add working detail above the walking paths.
The roof is 3.6 metres above the room floor. The open-grating stair flight climbs
west along the front wall, with an east approach and a wide aisle separating
it from the plotting table. Bolted handrails and a guarded landing give a clear route up; perimeter rails sit
below eye level for an unobstructed view of the valley. The wind bank is
mounted on a braced weather mast high on the roof.
A stitched fabric windsock hangs above the wind bank on its own rotating fork.
The roof sign is saddle-clamped to the inclined stair rail. The drafting deck
is 4.2×2.94 metres, with a 3.8-metre-wide map sheet and physical tilt clamps.

## The strike loop

1. Take the request (teleprinter or ground unit).
2. Climb to the roof for a clear view and find the target with handheld
   binoculars or the portable stereo rangefinder.
   R equips the rangefinder; P places it and enters its sight. R leaves or
   returns to a nearby placed instrument; P picks it up again.
3. Leave the rangefinder sight with R and copy its built-in compass bearing
   and range.
   The handheld sighting compass is an independent alternative.
4. Read the air at the roof-mounted wind bank and note the light.
5. Read the available flight channels on the wall orders.
6. Read the held reference map without moving. Walk to the sloped drafting table,
   drag a bearing line and range circle, then mark their crossing to
   record the fix on the handboard. Free dragged measurements remain
   available. Optionally print a small reference card beside the orders
   typewriter. Its large readings are an immutable snapshot; drag it to a
   useful position on the clipboard or across the radio's front face.
7. Switch on MAIN POWER. On the cabinet's right face, choose one of the five
   numbered radio memories, turn the type cog and tune the desired
   flight's working channel. Each memory retains its own tuning and audio
   settings. Return to the front to enter grid and heading and transmit.
   Either face's R-number can be clicked to record that preset's current
   channel and flight without selecting or changing it. The printer's
   FIELD/RADIOS selector produces separate immutable cards; several references
   can coexist on the clipboard, chart or radio face.
8. Read the pilot's response on the wall radio-log printer. Use READBACK CORRECT for matching target instructions,
   or REPEAT for a wrong readback. Neither authorizes weapon release.
9. During the run-in, CLEARED HOT authorizes release. ABORT remains available
   until weapons are released. There is no second confirmation after clearance.
10. Assess and correct.

Each aircraft owns its conversation, frozen target packet, clearance window
and run. Calling another flight on another channel works while one is sending,
waiting for confirmation or inbound. The operator must tune the correct
aircraft's channel to respond. Equivalent presets are aliases, never extra
copies of an aircraft. Expiry, abort, no-clearance return and mission end all
release that call. Separate imported planes and quiet, bounded sound voices
allow overlapping runs. Objective completion waits for every live call.

Click any printed radio-log row to copy exactly that text into the handboard.
Recorded observations and free writing flow through the full sheet and scroll
together. The wall drill teaches the radio's machine controls in sequence;
the opening brief teaches the overall mission.

The cabinet's front-right action column groups the keyed handset and TRANSMIT
at the top, CLEARED HOT in the middle and ABORT below. Confirm/repeat sit beside
an engraved reminder to check the wall log. Frequency, radio type, mode,
volume, signal, memory selection, grid and heading remain physical instrument
readouts. Conversation and flight progress are printed on the wall.

## Three clocks

The physical wall clock shows time of day. Missions retain their configured
time limits alongside the pressures below. The opening tutorial has no deadline,
unlimited practice sorties and no exposure failures; after each cleared target
group it prints new teaching orders without resetting equipment or notes. Clicking the clock records the
current HH:MM:SS as an observation.
Q raises a worn mechanical wristwatch with three moving hands on the same
clock. Clicking its dial records a time snapshot; the observer stays in place.

- **Ground clock**: the unit that asked for help is losing ground.
- **Fuel clock**: a flight can only hold for so long.
- **Exposure clock**: every transmission helps the enemy find the tower.

## What the prototype covers

| Design element | In the prototype | Still to build |
| --- | --- | --- |
| Tower room and roof | 11×8m imported room with narrow windows, a real internal stairway, guarded open roof, large wall typewriters/text, clear aisles and authored shelf/tool details | Further mechanical animation and environmental detail |
| Binoculars | B looks through the binoculars; B again stows them; right drag aims | Sway, focus |
| Portable optics | Authored props, built-in RF magnetic compass and 0.1° readout, retained deployed aim, optical reticles and separate coarse/fine mechanisms | More optical distortion and weather effects |
| Compass and handboard | Eye-level handheld sighting compass; nearly blank notes with one heading, flowing readings, right-click erase and free writing | Hands/pencil animation and richer handwriting |
| Maps | M raises a held geographic reference; a 2.72×1.97m sheet on a 38° drafting deck uses direct dragging for lines/circles, live readings and snapped fixes; compact edge pencils leave the chart dominant | Multiple sheets, grease-pencil colors, wipe |
| Wind | Large dials on an authored roof weather mast, correct scales and click-to-record | Gusts, cloud base, daylight |
| Radio | One authored cabinet: front grid/heading/transmission controls, perpendicular right-side receiver controls, five numbered memories, independent tuning, type cog, separate coarse/fine wheels and a clear transmit/clearance/abort column; wall printer carries the conversation | Ground-net conversations, antenna/fuse faults, jamming |
| Reference card | Small-format printer beside orders, immutable designed readings, free placement on clipboard and radio front; optional reference | Multiple-card inventory |
| Aircraft | Four types with different blast, accuracy, arrival | Fuel windows, multiple passes, corrections from the mark |
| Target marking | Grid-based strikes; no smoke projector in the room | Ground-laid smoke, colours and flares |
| Exposure | Mortar near-misses, tower knocked out | Cracked glass, cut phone line, antenna knocked off line |
| Missions | Untimed three-lesson tutorial followed by two operational assignments; data-driven targets and teaching orders | Twelve-mission campaign, tool unlocks, endless mode |
| Feedback | Soft wind/mechanical/static loops, broadband propeller/airflow, falling-air rush, muffled distant impacts, printer/switch effects and live wall radio log; airborne effects dissipate while crater/wreck scars persist | Recorded pilot voice fragments |

## Build order

1. **Playable prototype** (this repository). The full loop now includes a
   textured art pass and procedural sound. Gate: can new players complete
   the manual workflow without outside help?
2. **Vertical slice.** One finished mission with final art, sound and
   voice. Gate: do testers finish it and ask for more?
3. **Store page and demo.** Gate: are wishlists and demo playtime growing?
4. **Content.** Remaining missions, tool unlocks, faults, endless mode.
   Gate: a full playthrough in 6 to 10 hours.
5. **Polish and release.** Tutorial, settings, controller and Steam Deck
   checks, localisation. Gate: Valve's build review passes.

## Suggested next steps in code

- Add operator hand animations around the existing moving prop controls.
- Add a guided first strike and test the workflow with new players.
- Add pilot voice fragments over the existing radio/static soundscape.
- Add ground marking and corrections after the basic grid procedure.
- Add the field telephone, signal lamp and tasking board as stations.
- Move key bindings into the Input Map so they can be rebound.
