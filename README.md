# TALK-ON

A first-person air-control game about observing a battlefield, plotting a target
and operating a room full of physical instruments. You work from an observation
post and its roof. The compass, map, notes, radios and printed references are
part of the job; aircraft act only on the instructions you give them.

**[Play in your browser](https://darcys22.github.io/talk-on/)** ·
[Windows/Linux builds](https://github.com/darcys22/talk-on/actions) ·
[Game design](docs/DESIGN.md) · [Architecture](docs/ARCHITECTURE.md)

![The country atlas and assignment dossier](docs/images/campaign-atlas.png)

## Start at Post 09

Select **Post 09 / River Sector**, choose **First light**, then **START TRAINING**.
This untimed introduction teaches three target groups without resetting your
notes or equipment between lessons. Finish it to open the other posts and
procedural assignments. The **OPERATOR'S GUIDE** on the atlas explains the
controls; the drill sheet above the radio explains that machine's operating order.

The atlas has three posts, each with three assignments:

| Post | Setting | Assignments |
| --- | --- | --- |
| 09 — River Sector | Farms, crossroads and a river bridge | First light; Armour at the crossroads; Danger close |
| 14 — Quarry Ridge | Slate ground, quarry roads and a narrow watercourse | Quarry supply road; Ridge armour; Chapel counterattack |
| 22 — Estuary Watch | Tidal water, a causeway and a coastal approach | Estuary supply run; Causeway armour; Coastal danger close |

Success opens the next assignment at that post. Posts have different physical
orientations, geography, wind and mission conditions. The map, compass and
printed grid use the actual world's north throughout.

**RANDOM FIELD ASSIGNMENT** creates a seeded post with a new facing direction,
landmark layout, target formation, wind and flight channels. Restarting repeats
the same assignment seed. Leaving a post returns to the atlas without awarding
completion. Progress is stored locally in `user://campaign.cfg`; browser progress
belongs to that browser's site storage.

## Work a strike

1. **Read the orders.** Click an AIR frequency to note it. Click the wall clock,
   or raise your watch with **Q** and click its dial, to note the time of day.
2. **Observe.** Walk upstairs for a clear view. **B** opens binoculars immediately;
   **C** raises the sighting compass. Click a compass reading to write it down.
3. **Range precisely.** **R** carries the rangefinder. **P** places it and opens
   its sight. Use its actual coarse/fine wheels; **R** leaves it standing where
   you put it. Click its range and compass windows to record their readings.
4. **Plot.** Walk to the large drafting table. Drag a **BEARING** ray and a
   **CIRCLE** from known origins, then mark their crossing with **POINT**.
   **MEASURE** draws a line showing bearing and distance. Notes stay available.
5. **Tune a flight.** Pull **MAIN POWER**, wait for warmth, select a numbered
   radio on the cabinet's right side, choose its type/mode and tune the frequency.
6. **Enter the order yourself.** Turn the six grid drums and the heading wheels
   on the front. Key the handset or press **TRANSMIT**.
7. **Check the wall log.** Confirm a matching pilot readback; use **REPEAT** if it
   is wrong. Readback confirmation dispatches the aircraft. It does not clear weapons.
8. **Clear the approach.** Return to that aircraft's channel. During its run-in,
   use **CLEARED HOT** to authorize release. **ABORT** remains available before release.
9. **Observe the result.** Watch through your optics, assess the strike and correct
   your next order. Conversation and strike progress appear on the wall printer.

Separate aircraft have separate conversations and attack runs. You can work
Anvil on one programmed radio and Magpie on another at the same time. Responses,
clearance and abort require the right type, mode and frequency. Two presets tuned
to one aircraft are aliases of that aircraft's single call. Unanswered readbacks
expire; aircraft without clearance go around once, then return home. Other
channels remain usable. Completion waits for outstanding calls to resolve.

## Controls and equipment

The pointer remains visible. **Hold right mouse and drag to look**; interact
with controls directly on the 3D objects. No station shortcut moves your body.

| Control | Action |
| --- | --- |
| WASD | Walk, including continuously up and down the internal stairs |
| Right-drag | Look around; in an optic, aim the instrument |
| Left-drag a wheel | Operate the mechanism; use its separate coarse/fine wheels |
| Mouse wheel over a mechanism | Step that mechanism |
| B / V | Raise or fully stow binoculars / lower binoculars |
| C | Raise or lower the sighting compass |
| R | Carry/stow the rangefinder, or enter/leave a nearby placed instrument |
| P | Place and immediately view the rangefinder, or pick it up again |
| Tab | Raise/lower your handboard |
| M | Raise a read-only handheld reference map |
| Q | Raise/lower your worn watch; click its face to record a time snapshot |
| Escape | Pause; return, retry the same assignment or leave for the atlas |

The rangefinder works optically only when placed. Walk within arm's reach to
use it; a distant R/P cannot move you to it. Its retained aim, range drum and
magnetic bearing stay with the tripod when you leave. Binoculars follow your
current gaze instead.

The 4.2-metre drafting deck holds a 3.8-metre map sheet. Drag either side clamp
up/down to tilt it from 15° to 55°; the paper, marks and attached cards follow.
The near-edge pencil choices stay small so most of the sheet is available for
plotting. Right-click erases a plotted construction. The held map cannot plot.

Readings, clock snapshots and clicked radio-log rows flow through the full
handboard page, alongside free writing. Scroll for more space. Right-click an
individual recorded note to erase it. Clicking a printed log row copies exactly
that visible row; it does not enter anything into the radio.

**Reference cards are optional.** The separate printer beside the orders has a
physical **FIELD / RADIOS** selector. FIELD prints recorded bearing/range/grid;
RADIOS prints the saved presets you noted by clicking R1–R5. Multiple small cards
coexist. Drag each freely around the handboard, chart or radio face; right-click
only that card to discard it. Printed snapshots never change when notes or tuning
change, and never fill or gate the manual target order.

The roof wind bank has direction/velocity dials and a stitched windsock above it.
The sock points downwind and droops in calm air. Click the dials to record them.
The watch and wall clock share a time-of-day clock, not a countdown.

The five independent radio memories can each retain VHF, UHF, FM or HF tuning,
mode, power, volume and squelch. The selector is on the right receiver face;
matching lamps on both faces show the active memory. Click an R-number to note
its saved channel and callsign. Squelch controls background hiss, not tuning.
The front groups the target-grid drums, attack heading, handset, confirm/repeat,
clearance and abort. Pilot messages and countdowns do not appear on the cabinet.

Aircraft, distant bombs, wind, machinery, paper and controls have quiet original
sounds. The HUD has **MUTE / UNMUTE**. Identified flybys and finite effects have
explicit stop deadlines; multiple aircraft share a fixed sound budget.

## Run or build locally

Use **Godot 4.7.2**. Open `project.godot` and run the main scene, or:

```sh
godot --path .
```

The committed models and sound files are ready to import. Blender, Python and
asset-generation tools are not needed to play or export the game.

Run the same regression checks used by GitHub:

```sh
bash tools/ci_check.sh /path/to/godot
```

The checks cover campaign locks/persistence, seeded content and grids, rotated
posts/stairs/roof/optics, native menu and paper input, simultaneous radio calls,
physical mechanisms/cards, training progression, effect cleanup and actual audio
mixer peaks, RMS and silent tails. Fixtures use isolated progress profiles and
the same assignment entry point as the game.

Export presets are **Windows Desktop**, **Linux** and **Web**. Every push to main
runs the checks, exports all three builds and deploys the Web build to GitHub
Pages. Browser files live together under a commit-specific directory; the root
page redirects there to prevent old and new game files mixing in browser caches.
Tagging `v*` additionally publishes the downloadable builds as a release.

## Source and authored assets

See [Architecture](docs/ARCHITECTURE.md) for runtime ownership, coordinates,
lifecycle and extension points, and [AGENTS.md](AGENTS.md) before changing code.
The [design document](docs/DESIGN.md) describes implemented rules, progression,
visual direction and the remaining scope.

Equipment is original Blender-authored geometry with independently moving
parts, housings, fasteners, wear and readable details. Editable models and packed
materials live in `art_source/talk_on_workshop.blend`; the runtime imports GLBs.
The country atlas is an editable SVG. [Art source notes](art_source/README.md)
record the model anchors and authoring contracts.

```sh
uv run tools/build_assets.py
uv run tools/build_audio.py
```

These rebuild the original art and ten sound clips. Render repeatable actual
scene views with:

```sh
godot --path . --rendering-method gl_compatibility res://tools/capture_world.tscn -- \
  --output-dir=/tmp/talk-on-review
```

The project uses fictional analog radio machinery. Its five-radio complement
was informed by the [official DCS AH-64D manual](https://www.digitalcombatsimulator.com/upload/iblock/c22/hyhtbs5kqjyjauapanut3az7bbs3p3b1/DCS_AH-64D_Quick_Start_Manual_EN.pdf),
and its manual plotting/reference workflow by [Iron Nest's in-game equipment](https://steamcommunity.com/sharedfiles/filedetails/?id=3673768517).
It is a game procedure, not an operational JTAC trainer.

No licence has been chosen for the original code, models, textures and sounds,
so their rights are reserved. Bundled [Cousine](assets/ui/fonts/OFL.txt) and
[Barlow Condensed](assets/ui/fonts/BarlowCondensed-OFL.txt) fonts retain their SIL
Open Font Licenses. No third-party game assets are bundled.
