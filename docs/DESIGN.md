# TALK-ON: design summary

Short version of the design doc, kept next to the code.

## Pillars

1. **The procedure is the game.** One strike takes eight to ten manual
   steps. Nothing is automated, and skipping a step has a visible cost.
2. **Everything has a physical source.** Measurements live on instruments,
   handwritten notes, printed cards and radio displays. Controls live on the
   3D equipment. A persistent pointer operates them; right-drag looks around.
3. **You never leave the room.** The tower is the only set. The war is
   something you see through glass and hear through a headset.
4. **Slow machines create planning.** The radio warms up, aircraft take
   time to arrive, the rangefinder traverses slowly. Good players use the wait.

## Setting

Tower 9, a concrete observation post above a contested river valley in an
invented war, alternate 1950s. Valve radios, brass and bakelite. You are the
lone air controller. The stairwell is sealed; supplies come up by dumbwaiter.

## The strike loop

1. Take the request (teleprinter or ground unit).
2. Find the target with handheld binoculars or the portable stereo rangefinder.
3. Lower the rangefinder and copy its built-in compass bearing and range.
   The handheld sighting compass is an independent alternative.
4. Read the air (wind vane, anemometer, light).
5. Read the available flight channels on the wall orders.
6. Read the held reference map without moving. Walk to the sloped drafting table,
   drag a bearing line and range circle, then mark their crossing to
   record the fix on the handboard. Free dragged measurements remain
   available. Optionally print a reference card at the separate card table and pin it to equipment.
7. Switch on MAIN POWER, turn the receiver type cog and tune the desired
   flight's working channel. Enter grid and heading at the separate
   transmission desk; walk between equipment and keep a card only if useful.
8. Check the readback. Use READBACK CORRECT for matching target instructions,
   or REPEAT for a wrong readback. Neither authorizes weapon release.
9. During the run-in, CLEARED HOT authorizes release. ABORT remains available
   until weapons are released. There is no second confirmation after clearance.
10. Assess and correct.

## Three clocks

The physical wall clock shows time of day. Missions retain their configured
time limits alongside the pressures below. The opening tutorial has no deadline,
unlimited practice sorties and no exposure failures; after each cleared target
group it prints new teaching orders without resetting equipment or notes. Clicking the clock records the
current HH:MM:SS as an observation.

- **Ground clock**: the unit that asked for help is losing ground.
- **Fuel clock**: a flight can only hold for so long.
- **Exposure clock**: every transmission helps the enemy find the tower.

## What the prototype covers

| Design element | In the prototype | Still to build |
| --- | --- | --- |
| Tower room | 9×8m imported room, tall windows, larger wall typewriters/text, live world controls | Further mechanical animation and environmental detail |
| Binoculars | B looks through the binoculars; B again stows them; right drag aims | Sway, focus |
| Portable optics | Authored props, built-in RF magnetic compass and 0.1° readout, retained deployed aim, optical reticles and separate coarse/fine mechanisms | More optical distortion and weather effects |
| Compass and handboard | Eye-level handheld sighting compass; nearly blank notes with one heading, flowing readings, right-click erase and free writing | Hands/pencil animation and richer handwriting |
| Maps | M raises a held geographic reference; a larger sloped drafting table uses direct dragging for lines/circles, live readings and snapped fixes; compact edge pencils leave the chart dominant | Multiple sheets, grease-pencil colors, wipe |
| Wind | Large high-mounted dials, correct scales and click-to-record | Gusts, cloud base, daylight |
| Radio | Walk to separate receiver cabinet and transmission desk; MAIN POWER starts receivers, authored coarse/fine wheels, six manual grid drums, tuned channel selects flight, separate readback and release controls | Ground-net conversations, antenna/fuse faults, jamming |
| Reference card | Separate card-printing table, immutable notes snapshot, carry/pin to map or radio; never gates operation | Multiple-card inventory |
| Aircraft | Four types with different blast, accuracy, arrival | Fuel windows, multiple passes, corrections from the mark |
| Target marking | Grid-based strikes; no smoke projector in the room | Ground-laid smoke, colours and flares |
| Exposure | Mortar near-misses, tower knocked out | Cracked glass, cut phone line, antenna knocked off line |
| Missions | Untimed three-lesson tutorial followed by two operational assignments; data-driven targets and teaching orders | Twelve-mission campaign, tool unlocks, endless mode |
| Feedback | Wind/generator/static loops, spatial aircraft and bombs, printer/switch effects, live wall radio log | Recorded pilot voice fragments |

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
