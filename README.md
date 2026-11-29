# TALK-ON

A first-person forward air controller (JTAC) simulator in the style of
*Iron Nest: Heavy Turret Simulator*. You are alone in an observation tower.
You find the target, fix its position, and talk an aircraft onto it over a
heavy analog radio. Every strike is a manual procedure and the game never
does a step for you.

This is a playable **prototype**: one tower with a walkable observation roof, one valley, three missions and
the full strike loop. It now includes original textured Blender models,
ambient wind, generator and radio noise, aircraft, bomb and machinery sounds.
Pilot conversations are still text; there are no recorded voices yet.

Built with **Godot 4.7** (GDScript, Compatibility renderer). All shipped art
and sound are original; Blender is only needed to rebuild the model sources.

## Play it

Play in your browser at **<https://darcys22.github.io/talk-on/>**.
Use a desktop keyboard and mouse: click **START TRAINING**. The pointer stays
visible. Hold **right mouse and drag** to look; click the controls directly on
the equipment. **Esc** pauses. There are no separate station screens.
The **MUTE / UNMUTE** button controls sound and confirms when it is enabled.

To run it in the Godot editor:

1. Install [Godot 4.7](https://godotengine.org/download) (standard build).
2. Open `project.godot` in the editor and press **F5**.

Or download a ready-made build from the **Actions** tab of this repository
(each run attaches Windows, Linux and HTML builds), or from **Releases**.

## How a strike works

| Step | Where | What you do |
| --- | --- | --- |
| 1 | Orders and clock | Read the wall orders. Click an AIR line to record its callsign's type and frequency. Click the wall clock to write its **HH:MM:SS** reading on your handboard. |
| 2 | Rangefinder | **R** equips the stereo rangefinder in carry mode. **P** places its tripod and immediately opens the sight; it can only be used when placed. Align the split reticle with the coarse/fine range wheels. **R** leaves the eyepiece so you can see the range drum and built-in compass together. Click the range and bearing windows to record their readings separately; bearing is shown to 0.1°. |
| 3 | Quick observations | **B** looks directly through the binoculars; press it again to stow them. **V** also fully stows them. Their mil scale and manual range estimate help with a quick look. **C** presents a handheld sighting compass at eye level: align its sight with the target, then click the bearing reading to note it. |
| 4 | Handboard | Start with blank paper. Instrument readings and clicked radio-log lines flow through the full sheet; scroll for more space and click the remaining paper to write your own notes. Right-click a recorded reading to erase it. **Q** raises your wristwatch; click its face to note the same time of day shown by the wall clock. The board stays beside you while plotting and using the radio. |
| 5 | Plotting table | **M** raises a reference map without moving you. Walk to the larger sloped drafting table. Choose a small pencil label along its near edge: **BEARING** drags from an origin toward your bearing; **CIRCLE** drags from a centre out to your range. Read the changing figures beside your stroke. Drag a line or circle to adjust it, or its small square grip to move its origin. **POINT** marks their crossing and writes the fix on the handboard. **MEASURE** draws a measured line with one drag. Plotting never fills radio digits. |
| 6 | Card printer, optional | Choose **FIELD** or **RADIOS** with the physical selector, then press **PRINT DATA CARD**. FIELD snapshots bearing/range/grid; RADIOS prints the preset labels you recorded, without requiring a plot. Multiple cards coexist. Drag each onto your handboard, plotting paper or radio; right-click discards only that card. Printed snapshots do not change when you edit notes or tune radios. |
| 7 | Radio right side | Pull **MAIN POWER** and let the valves warm. The right receiver face holds the **R1–R5** selector, type and tuning wheels. Program separate flight channels and switch between them. Matching lights on the front and side show the active radio. Click an **R-number** on either face to note that slot's saved channel and assigned callsign; recording never selects or tunes it. |
| 8 | Radio front | On the integrated radio front, turn the six grid digit wheels to enter your target. The heading wheels provide 10° / 1° adjustment. Key the handset or press **TRANSMIT**. Neither plotting nor attaching a reference card fills the controls. |
| 9 | Wall radio log | Read the pilot’s replies on the typewriter under the clock. Click any printed line to copy it verbatim to your notes. Check the readback against your entered grid and notes. Press **READBACK CORRECT** if it matches, or **REPEAT** if it is wrong. Readback acceptance does not release weapons. When the flight reports its run-in, **CLEARED HOT** authorizes release. **ABORT** cancels the attack before weapons release, including after clearance. Return to that flight's channel if you switched nets. |
| 10 | Optics | Watch the strike and assess the result. The wall typewriter under the clock is the only conversation and strike-progress display; the cabinet has no countdown or pilot readout. |

With the rangefinder carried, **P** places its tripod on clear floor and enters
the sight. **R** leaves the sight while the tripod stays in place; press **R**
nearby or click its eyepiece to use it again. Its pan and elevation mounts have
separate coarse and fine handwheels, and its aim stays fixed when you walk away.
Approach within arm's reach to use it. Leaving its sight preserves your body's
position and facing. Binoculars always open along your current view.
Press **P** while viewing or nearby to pick it up; it returns to carry mode.
**R** then stows it. Furniture blocks placement; use a clear aisle.

Walk up the internal stairs to reach the roof's clear observation deck. The
stairs climb across the front wall, with a clear east-side approach and a
wide aisle between the flight and plotting table. The
lower room has narrower windows; neither floors nor tools have a teleport
shortcut. The rangefinder can be set up on either flat deck and retains its
deployed height and aim. The resting notepad sits low in the bottom-right;
Tab raises it for reading and writing.

Hold either side clamp on the plotting table and drag up or down to tilt its
deck between 15° and 55°. Scroll trims one degree; Shift makes fine adjustments.
The paper, plotted constructions and pinned cards follow the hinged deck;
the base and your viewing position stay in place. Its rebuilt 4.2-metre deck
holds a 3.8-metre map sheet, almost twice the previous plotting area. The large
working surface follows the proportions of the [Iron Nest map-table reference](https://steamcommunity.com/sharedfiles/filedetails/?id=3673768517).

Different aircraft have independent radio conversations and attack runs. You
can send one flight, switch to a separately programmed channel and call another.
Return to the correct frequency, radio type and mode for its readback, clearance
or abort. Selecting a different preset does not stop an aircraft already inbound.
Two presets tuned to one aircraft still share that aircraft's single call.
Unanswered readbacks expire; aircraft without clearance go around once, then
return home, releasing their channel. Printed notes remain references only.

The large wind instruments are on a mast at the roof's west edge, with a stitched
windsock above them. It blows away from the wind's source and hangs in calm air.
Click a dial to record it. Keep the receiver volume audible to hear the flight.
Opening squelch lets background radio hiss through; it does not tune a channel.

The opening assignment is an **untimed three-lesson tutorial**. Destroy the trucks,
then new orders introduce tanks, tripod ranging and radio presets, followed by infantry,
wind and attack heading. You stay at your equipment with notes and tuning intact.
Practice sorties are unlimited, and radio use cannot trigger mortar punishment.
Hints follow your current observations and the pilot conversation.

After training, operational assignments have finite sorties and time limits.
Every transmission then helps the enemy locate the tower. Friendly troops show
yellow ground panels. The physical wall clock always shows time of day.

## Controls

| Key | Action |
| --- | --- |
| W A S D | Walk (while not typing in a field) |
| Right drag | Look around; never captures the pointer |
| Left click | Operate the pointed control or record a reading |
| Hold left + pull | Turn the grabbed wheel from any point on its face; release to stop |
| Right click | Erase a handboard observation or map line |
| B / BINOCULARS | Look through binoculars; B or V fully stows them |
| R / RANGEFINDER | Equip or stow a carried RF; enter or leave a nearby placed RF |
| V | Fully stow binoculars |
| P / PLACE / PICK UP | Place RF and immediately view; pick up a placed RF, including from its sight |
| Esc | Pause; when typing, first release the text field |
| C / COMPASS | Look through or lower the handheld sighting compass; click its bearing to note |
| Tab / HANDBOARD | Raise or lower the readable handboard |
| M / MAP | Raise or lower the handheld reference map; it has no plotting controls |
| Rangefinder: hold left + pull / scroll | Turn the physical coarse or fine range wheel |
| Rangefinder: lowered numeric windows | Click range or built-in compass bearing to record that reading |
| Tripod: separate pan/elevation wheels | Coarse and fine angular adjustment |
| Optics: right drag / wheel / click | Aim, adjust range drum (Shift for fine), record reading |
| Plotting table: BEARING / CIRCLE | Drag to draw or adjust; drag the small square to move the origin |
| Plotting table: MEASURE / POINT | Drag a measured line; click a crossing to record its grid |
| Plotting table: right click | Erase a construction or point; existing handwritten notes remain |
| Radio: right-side selector | Select an independent programmed radio R1–R5; both faces' lamps follow |
| Radio: click R-number | Record that slot's saved channel and callsign on the handboard |
| Radio log: click a printed line | Copy that exact line onto your handboard |
| Q / WATCH | Raise or lower the worn watch; click its dial to note the time |
| Printer: FIELD / RADIOS | Select a field-data card or a radio-preset card before printing |
| Plotting table: side clamps | Drag up/down to change board angle; scroll for trim |
| Radio: right-side type wheel | Configure the selected radio as VHF, UHF, FM or HF |
| Radio: coarse / fine wheels | Change 1 MHz / one channel per detent (HF fine: 1 kHz) |
| Radio: six digit wheels | Enter the operating grid independently of map notes |

There are five independent programmable radios, inspired by the radio complement documented
in the [official DCS AH-64D manual](https://www.digitalcombatsimulator.com/upload/iblock/c22/hyhtbs5kqjyjauapanut3az7bbs3p3b1/DCS_AH-64D_Quick_Start_Manual_EN.pdf).
They are fictional analog counterparts, with simplified operation:

| Set | Type | Band (MHz) |
| --- | --- | --- |
| VHF | ARC-186 / AM | 108.000–151.975 (transmission from 116.000) |
| UHF | ARC-164 / AM | 225.000–399.975 |
| FM | ARC-201 / FM | 30.000–87.975 |
| HF | ARC-220 / USB, LSB, AM | 2.000–29.999 |

Each numbered radio keeps its own type, frequency, mode, volume and squelch.
R1 and R2 initially use VHF, so you can preset two flight channels together.
Flight channels are distinct randomized VHF/AM frequencies on valid 25 kHz
steps, assigned once when new orders arrive and stable for that assignment.
**MAIN POWER**
starts the station and powers the receivers; there is no second power switch
to operate during the normal procedure. The printed
AIR orders identify the assigned channels for each available flight; other bands are available
to tune, but this prototype does not simulate a complete traffic network.

Assigning a separate working channel to each flight is a game simplification.
Real JTACs communicate directly with assigned aircrew on agreed control nets;
callsigns identify flights and a net can carry several participants. Frequencies
are not permanent aircraft identifiers. See the [US Marine Corps handbook](https://www.trngcmd.marines.mil/Portals/207/Docs/TBS/MCWP%203-11.1A%20Commanders%20Tactical%20Notebook.pdf).

## Project layout

```
project.godot            Godot project file
export_presets.cfg       Windows, Linux and Web export presets (used by CI)
scenes/main.tscn         The only scene; everything else is built in code
scripts/game.gd          Autoload "Game": missions, strike card, scoring
scripts/radio.gd         Radio state machine and the pilot conversation
scripts/strike.gd        Pure maths for where weapons land
scripts/main.gd          Builds the world, routes input between views
scripts/world_surface.gd Projects cursor rays into controls on physical objects
scripts/mechanical_radio.gd  Animates and operates authored radio mechanisms
scripts/workshop_controls.gd  Articulated drafting-table clamps and printer selector
scripts/ranging_tool.gd  Portable optics, tripod deployment and coarse/fine wheels
scripts/player.gd        First-person body and carried reference tools
scripts/tower.gd         The tower room and its stations
scripts/valley.gd        Ground, landmarks, units, strike effects
scripts/art/            Imported-model placement, materials and effects
assets/models/          Committed Godot-ready Blender/glTF models
assets/textures/        Original PBR atlas, instrument and paper textures
assets/audio/           Original generated WAV effects and loops
art_source/             Editable Blender gallery (excluded from game exports)
scripts/audio/          Soundscape and spatial effects
scripts/ui/              Paper maps, field notes, optical engravings and menus
data/missions.json       Missions: orders, targets, friendlies, wind, flights
data/aircraft.json       Flights: arrival time, weapon, blast, accuracy
data/valley.json         Landmarks, roads and the river
tests/                  Strike, procedure, mouse, machinery, tutorial and audio tests
tools/                   CI helper scripts
github-pages/           Pages deployment files and local web preview instructions
docs/DESIGN.md           Design summary and roadmap
```

New missions and aircraft are data only: edit the JSON files, no code needed.
AIR frequency templates are replaced by fresh assigned channels when orders arrive.
All tuning numbers are game placeholders, not real-world figures.

## Art and objects

The art uses an industrial field-station palette: chipped olive enamel,
bakelite, brass, timber, aged paper and concrete. The objects include beveled
casings, rivets, hand wheels, recessed instruments, cabling and mechanical
assemblies. The room, equipment, handheld tools, landmarks, vehicles and
aircraft are authored in Blender and imported as GLB scenes. Live paper,
radio displays and moving needles are connected to the game in Godot.
Machinery uses independently animated model parts: spoked handwheels with
crank handles, shafts, levers, digit drums and recessed readout housings. The
radio and optics have no flat station-control panels. The project asset
requirements are recorded in `AGENTS.md`.

Rebuild original art with `uv run tools/build_assets.py`; it writes the GLBs,
textures and editable `art_source/talk_on_workshop.blend` gallery. Rebuild the
ten sound files with `uv run tools/build_audio.py`. Neither tool is required
to play or export the committed project.
The bundled Cousine fonts use the [SIL Open Font License](assets/ui/fonts/OFL.txt).
Reference cards use Barlow Condensed under its [SIL Open Font License](assets/ui/fonts/BarlowCondensed-OFL.txt).

To render repeatable views of the real scene for art review:

```sh
godot --path . --rendering-method gl_compatibility --resolution 1440x900 \
  res://tools/capture_art.tscn -- --output-dir=/tmp/talk-on-art
```

This saves tower, equipment, landscape, landmark, and vehicle PNGs and prints
render statistics. Review tools and tests are excluded from exported games.
`res://tools/capture_world.tscn` reviews the live map, radio, notes and equipment
through the player's camera at two window sizes.

## Continuous integration

`.github/workflows/build.yml` runs on every push and pull request:

1. **Test**: downloads Godot, imports the project and runs the headless
   tests, which load the real scene, exercise compass/range/map/printer/card
   interactions, check independent radios, fly one complete strike, exercise all
   training lessons, check airborne-effect cleanup and measure actual mixer output.
   All fourteen suites must pass, including concurrent radio calls and strikes,
   stair clearances, radio-reference cards, full-page notes and log clicks,
   articulated plotting controls, the worn watch and rooftop equipment.
2. **Export**: builds Windows, Linux and Web releases and attaches them to the
   run as artifacts (`talk-on-windows`, `talk-on-linux`, `talk-on-html`). The Web
   preset generates `build/html/<commit>/index.html` and the supporting engine
   files. `build/html/index.html` redirects to that version so browser caches
   cannot mix game files from different deployments.
3. **Pages**: on `main`, deploys the HTML build to GitHub Pages. Pull requests
   and tags build the HTML artifact without replacing the live site.
4. **Release**: when you push a tag such as `v0.1.0`, zips all three builds and
   publishes them as a GitHub release.

See [`github-pages/README.md`](github-pages/README.md) for Pages setup and
local browser preview instructions. This repository and the Pages game are public.

To use a newer Godot, change `GODOT_VERSION` at the top of the workflow.

Run the same checks locally (Linux or macOS, Godot on your PATH):

```
bash tools/ci_check.sh
```

## Pushing this to GitHub

Create an empty repository on GitHub (no README, no licence), then:

```
git init -b main
git add .
git commit -m "TALK-ON grey-box prototype"
git remote add origin https://github.com/<you>/<repo>.git
git push -u origin main
```

The first build starts on its own. To cut a release:

```
git tag v0.1.0
git push origin v0.1.0
```

## Towards Steam

The exported Windows build is a normal standalone game folder, which is what
Steam's upload tool takes. Still to do before a store page: a Steamworks
account and app ID, the GodotSteam plugin for achievements and cloud saves,
and a CI step that uploads builds with `steamcmd`. See `docs/DESIGN.md`.

## Status

Prototype. No licence has been chosen for the original code, models and
sounds, so their rights are reserved. The bundled fonts retain their own licence.
