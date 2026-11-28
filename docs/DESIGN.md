# TALK-ON: design summary

Short version of the design doc, kept next to the code.

## Pillars

1. **The procedure is the game.** One strike takes eight to ten manual
   steps. Nothing is automated, and skipping a step has a visible cost.
2. **Everything has a physical source.** Measurements live on instruments,
   handwritten notes, printed cards and radio displays. Small tool buttons
   and station overlays currently make those objects usable with a mouse.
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
2. Find the target (binoculars, then the tripod scope).
3. Copy the compass bearing and rangefinder distance to the handboard.
4. Read the air (wind vane, anemometer, light).
5. Choose aircraft and weapon (tasking board).
6. Plot the grid, print a strike card, take it and clip it to the radio.
7. Select the AIR set and mode, manually tune it, raise the pilot and read the card.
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
| Tower room | Imported textured Blender room/equipment, practical lighting, live wall papers | Mechanical control animations and more environmental detail |
| Binoculars | Hold right mouse | Sway, focus |
| Scope and rangefinder | Mouse traversal/range drum, split-line indicator, distance notes | True split-image optics and animated physical cranks |
| Compass and handboard | Imported compass/needle, separately copied readings, editable field notes | Pencil animation and richer handwritten presentation |
| Map table | Mouse pin/protractor/range, draft grid, physical printer output | Grease pencil marks, ruler, wipe |
| Wind | Wall dials with needle wobble | Gusts, cloud base, daylight |
| Radio | Five independent AM/FM/HF sets, manual tuning, generator/warm-up, volume/squelch, readback, clearance/abort | Ground-net conversations, antenna crank, valve/fuse faults, jamming |
| Strike card | Immutable printed grid/measurements/frequency, take/clip flow; flight, heading and mark controls | Target description, friendly positions, danger-close line |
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

- Animate the imported controls to follow their mouse-operated station panels.
- Add a guided first strike and test the workflow with new players.
- Add pilot voice fragments over the existing radio/static soundscape.
- Let the player give corrections from the smoke mark.
- Add the field telephone, signal lamp and tasking board as stations.
- Move key bindings into the Input Map so they can be rebound.
