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
   time to arrive, the scope traverses slowly. Good players use the wait.

## Setting

Tower 9, a concrete observation post above a contested river valley in an
invented war, alternate 1950s. Valve radios, brass and bakelite. You are the
lone air controller. The stairwell is sealed; supplies come up by dumbwaiter.

## The strike loop

1. Take the request (teleprinter or ground unit).
2. Find the target with handheld binoculars or the portable stereo rangefinder.
3. Copy the compass bearing and rangefinder distance to the handboard.
4. Read the air (wind vane, anemometer, light).
5. Read the available flight channels on the wall orders.
6. Measure a start-to-end line on the map and record its readings. Optionally
   print a reference card at the separate card table and pin it to equipment.
7. Turn the radio type cog and tune the desired flight's working channel.
   Enter the grid, heading and mark directly on the radio; a card is optional.
8. Check the readback.
9. Mark and clear, or abort.
10. Assess and correct.

## Three clocks

- **Ground clock**: the unit that asked for help is losing ground.
- **Fuel clock**: a flight can only hold for so long.
- **Exposure clock**: every transmission helps the enemy find the tower.

## What the prototype covers

| Design element | In the prototype | Still to build |
| --- | --- | --- |
| Tower room | 9×8m imported room, tall windows, larger wall typewriters/text, live world controls | Further mechanical animation and environmental detail |
| Binoculars | Hold B; right mouse remains look/erase | Sway, focus |
| Portable optics | Authored binocular/rangefinder props, engraved optical reticles, handheld or deploy/pickup tripod, separate coarse/fine mechanisms | More optical distortion and weather effects |
| Compass and handboard | Handheld compass only; visible notes beside equipment, click-to-record history, right-click erase, pencil text | Hands/pencil animation and richer handwriting |
| Map table | Arbitrary two-point lines with bearing/metres, endpoint grid copied to notes, optional pinned reference | Multiple sheets, grease-pencil colors, wipe |
| Wind | Large high-mounted dials, correct scales and click-to-record | Gusts, cloud base, daylight |
| Radio | Authored moving wheels/levers, coarse/fine tuning and heading, six manual digit drums, five sets, live mechanical readouts, tuned channel selects flight | Ground-net conversations, antenna/fuse faults, jamming |
| Reference card | Separate card-printing table, immutable notes snapshot, carry/pin to map or radio; never gates operation | Multiple-card inventory |
| Aircraft | Four types with different blast, accuracy, arrival | Fuel windows, multiple passes, corrections from the mark |
| Smoke | Red smoke that drifts with wind | Colours, flares at dusk |
| Exposure | Mortar near-misses, tower knocked out | Cracked glass, cut phone line, antenna knocked off line |
| Missions | Three, data-driven | Twelve-mission campaign, tool unlocks, endless mode |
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
- Let the player give corrections from the smoke mark.
- Add the field telephone, signal lamp and tasking board as stations.
- Move key bindings into the Input Map so they can be rebound.
