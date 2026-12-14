# TALK-ON

A first-person air-control game about observing a battlefield, plotting a target
and operating a room full of physical instruments. You work from an observation
post and its roof. The compass, map, notes, radios and printed references are
part of the job; aircraft act only on the instructions you give them.

**[Play in your browser](https://darcys22.github.io/talk-on/)** ·
[Windows/Linux builds](https://github.com/darcys22/talk-on/actions) ·
[Game design](docs/DESIGN.md) · [Architecture](docs/ARCHITECTURE.md)

![The river valley seen from the roof at Post 09](docs/images/valley-roof.png)

## Start at Post 09

Select **Post 09 / River Sector**, then click **First light** to enter the tutorial.
This untimed introduction teaches three target groups without resetting your
notes or equipment between lessons. Finish it to open the other posts and
procedural assignments. The **OPERATOR'S GUIDE** on the atlas gives a short
workflow. Follow the typewriter for next steps and use the manual for radio
phrases; the drill sheet above the radio covers that machine's operating order.
Lesson teaching, new targets and handoff notices print on **INCOMING ORDERS**.
The radio log records your transmissions, pilot replies and radio/strike progress.

The atlas has three posts, each with three assignments:

| Post | Setting | Assignments |
| --- | --- | --- |
| 09 — River Sector | Farms, crossroads and a river bridge | First light; Armour at the crossroads; Danger close |
| 14 — Quarry Ridge | Slate ground, quarry roads and a narrow watercourse | Quarry supply road; Ridge armour; Chapel counterattack |
| 22 — Estuary Watch | Tidal water, a causeway and a coastal approach | Estuary supply run; Causeway armour; Coastal danger close |

Success opens the next assignment at that post. Posts have different physical
orientations, geography, wind and mission conditions. The map, compass and
printed grid use the actual world's north throughout.

From the roof at Post 09, look left across the orchard to the
[market town](docs/images/valley-town.png). The
[stone church](docs/images/valley-church.png) stands above a row of houses.
Across the river approach, the [red barn](docs/images/valley-barn.png)
marks the edge of the fields. The same streets, [woods](docs/images/valley-woodland.png)
and hedges stay in place
as you progress through a post's assignments.

**RANDOM FIELD ASSIGNMENT** creates a seeded post with a new facing direction,
landmark layout, target formation, wind and flight channels. Restarting repeats
the same assignment seed. Leaving a post returns to the atlas without awarding
completion. Progress is stored locally in `user://campaign.cfg`; browser progress
belongs to that browser's site storage.

## Set up voice

![The dual-watch voice radio](docs/images/voice-radio.png)

Open **VOICE SETTINGS** on the atlas or pause menu. Enter your own OpenAI API key
and choose **APPLY & SAVE**. OpenAI handles speech recognition, command
interpretation and pilot voices. API usage is billed to your account; no shared
developer key is included. Settings distinguish saved controls from unsaved
edits, and tests require applying changes first. Errors name the failing step in
the wall radio log and Voice Settings.

The game generates its local encryption key automatically. There is no password
or unlock prompt. Browser credentials live encrypted in IndexedDB and survive
commit-versioned game updates. **FORGET KEY** or clearing the site's data removes
them. Desktop credentials live in the game's local app-data folder, outside the
project. Encryption protects the saved copy; the running game can use/decrypt it.
No key is sent to GitHub or included in downloads, diagnostics or evaluation data.

Enable a microphone, check its input with the local three-second test, test the
provider connection and preview a pilot voice. Pilot voices are AI generated.
Only a held push-to-talk recording is sent for a game transmission. Settings
also provide rebindable talk/A-B keys and a local evaluation report. Push-to-talk defaults
to **E**. Existing saved default T bindings migrate once to E; other custom keys
stay unchanged, and T remains available to select again in settings.

OpenAI recognition sends one in-memory WAV recording when you release PTT,
using `gpt-transcribe`. Only a final transcript can trigger an instruction. The earlier
OpenAI streaming-model default updates automatically with your saved settings.

![Voice settings](docs/images/voice-settings.png)

## Work a strike

**N** opens the held radio manual. It contains worked calls, readback/correction
examples, A/B setup and a quick reference. Keep it open with **Tab** notes while
you transmit. Its wording follows public Army/Marine radio references; this
post uses the short brief described in the book.


1. **Read and observe.** Note AIR frequencies and the clock. Use **B** binoculars,
   **C** compass and the roof for a clear view. Click readings to write them down.
2. **Range and plot.** **R** carries the rangefinder; **P** places it. Record its
   bearing/range through its eyepiece, then use the drafting table to plot a grid on your handboard.
3. **Program the radio.** Pull MAIN POWER and let it warm. On the right side,
   select R1–R5, set type/mode and tune coarse/fine. Load that memory into **A** or
   **B**. Both receivers monitor their assigned channels independently.
4. **Speak the order.** Stand near the radio. Select transmit A/B with **X** or
   the front selector. Hold **E** or **PUSH TO TALK**, say the callsign, target grid
   and attack heading, then release. Keep numbers explicit: “Anvil, target grid
   zero eight three, two six seven, attack heading one eight zero.”
5. **Check the readback.** Listen and read the wall log. Hold PTT and say
   “readback correct” if it matches, “say again” if unclear, or an explicit
   “correction, grid …” when wrong. You remain
   responsible for the plot and readback; AI does not know the correct target.
   “Read back correct” and “read-back correct” work too, as does “Anvil, correct,
   over” while Anvil is waiting for its readback acknowledgement.
6. **Clear or abort.** On that aircraft's approach, transmit its callsign and
   “cleared hot” to authorise release. “Abort” cancels before release. Speak early
   enough for the instruction to be processed before the release deadline.
7. **Assess.** Watch the strike and correct your next order. The wall printer
   remains the conversation record; clicking printed lines copies them to notes.

Separate aircraft have separate calls and runs. Work Anvil on A and Magpie on B,
listen to both, and switch the transmit selector when replying. A recording stays
attached to the net selected when PTT began. Programming another memory or
switching while a completed recording is processed cannot redirect it. Two
presets on one aircraft's net are aliases of one call.

The voice run-in is 30 seconds, with a bounded cue-delivery allowance. An
uncleared aircraft goes around once, then returns home. Network delays never
pause the whole battlefield, and late clearances/aborts cannot act retrospectively.

![Radio manual and handboard together](docs/images/radio-manual.png)

## Controls and equipment

The pointer remains visible. **Hold right mouse and drag to look**; interact
with controls directly on the 3D objects. No station shortcut moves your body.

| Control | Action |
| --- | --- |
| WASD | Walk, including continuously up and down the internal stairs |
| Right-drag | Look around; in an optic, aim the instrument |
| Left-drag a wheel | Operate the mechanism; use its separate coarse/fine wheels |
| Mouse wheel over a mechanism | Step that mechanism |
| Mouse wheel in rangefinder sight | Zoom in/out |
| B / V | Raise or fully stow binoculars / lower binoculars |
| C | Raise or lower the sighting compass |
| R | Carry/stow the rangefinder, or enter/leave a nearby placed instrument |
| P | Place the rangefinder without entering its sight, or pick it up again |
| Tab | Raise/lower your handboard |
| M | Raise a read-only handheld reference map |
| Q | Raise/lower your worn watch; click its face to record a time snapshot |
| N | Open/stow the radio manual; turn its pages while the handboard stays visible |
| E / X | Hold push-to-talk / switch transmit receiver A–B near the radio; rebind in settings |
| Escape | Pause; return, retry the same assignment or leave for the atlas |

The rangefinder works optically only when placed. Walk within arm's reach to
use it; after placement, click its eyepiece or press R. A distant R/P cannot move
you to it. Its retained aim, zoom and magnetic bearing stay with the tripod when you leave. Binoculars follow your
current gaze instead.

The rangefinder's sight and rear windows share three readings: **AZT** magnetic
bearing, **RNG** live ground distance in metres, and **ELE** elevation in degrees
(positive upwards). Aim at the visible ground, vehicle or structure; distance
updates under the crosshair. Click a reading to copy it to notes. Sky or an
out-of-range aim shows no return. The mouse wheel and physical coarse/fine zoom
wheels change magnification, which stays with the instrument until a new assignment. The sight has
a broad optical aperture, etched circular reticle and a magnification indicator.

![Rangefinder sight](docs/images/rangefinder-sight.png)

At full zoom you can see the tie-downs and timber sides of the
[canvas trucks](docs/images/truck-sight.png) and the individual wheels and
stowed gear on the [tracked vehicles](docs/images/tank-sight.png).

[Exterior readout bank](docs/images/rangefinder-exterior.png)

The lower 5.6 × 2.5-metre drafting deck sits along the front-left wall and holds
a wide 5.2 × 2.25-metre map sheet. Drag either side clamp
up/down to tilt it from 15° to 55°; the paper, marks and attached cards follow.
The grid fills the plotting paper, with larger grid figures, landmarks and
measurements and compact tool choices down the left edge.
Drag reference cards anywhere on it. Right-click erases a plotted construction.
The held map cannot plot.

![Larger plotting board and mounted references](docs/images/plotting-board.png)

Readings, clock snapshots and clicked radio-log rows flow through the full
handboard page, alongside free writing. Scroll for more space. Right-click an
individual recorded note to erase it. Clicking a printed log row copies exactly
that visible row; it does not enter anything into the radio.

**Reference cards are optional.** The separate printer beside the orders has a
physical **FIELD / RADIOS** selector. FIELD prints recorded bearing/range/grid;
RADIOS prints the saved presets you noted by clicking R1–R5. Multiple small cards
coexist. Drag each freely around the handboard, chart or radio face; right-click
only that card to discard it. Printed snapshots never change when notes or tuning
change, and never fill or gate the spoken target order. Cards are 18.2 × 12.6 cm
on the printer and clipboard, 78 × 54 cm on the chart and 52 × 36 cm on the radio.
The larger mounted print and prominent frequency columns keep the important
figures readable from the normal working view.

![Printed cards carried on the clipboard](docs/images/reference-cards.png)

The roof wind bank has direction/velocity dials and a stitched windsock above it.
The sock points downwind and droops in calm air. Click the dials to record them.
The watch and wall clock share a time-of-day clock, not a countdown.

The five channel memories retain type/mode/frequency. Receiver A/B assignments,
volume and squelch are separate from the memory being programmed. The front
frequency windows identify A and B; receive lamps show actual pilot playback and
the TX lamp identifies your selected transmission. Volume changes the live voice
and noise level; turning it to zero silences the speaker without disconnecting
the channel. Squelch OPEN admits idle hiss; CLOSED quietens it between replies.
Pilot speech has a narrowband radio tone while keeping spoken figures clear. There
are no target digit drums, heading wheels or confirm/clear/abort command buttons.
Say those instructions through PTT. Pilot text/countdowns stay off the cabinet.

Your final recognized words and the pilot's replies print on the wall radio log.
Pilot audio leads its paper entry by about 0.4 seconds. If speech is unavailable
or the game is muted, the reply remains available as printed text.
Radio refusals and voice-service failures stay there too, without on-screen
subtitles or red popups.

The separate earpiece, transmitter microphone and **PUSH TO TALK** key are held
talk targets. LOAD A/B is steady green only when that receiver holds the selected
memory and station power is on. Unassigned lights stay dark, independent of radio
signal or button presses. Normal instructions and lesson progress stay on the
wall paper; screen popups report non-radio equipment errors.

The [gated transmit selector](docs/images/radio-levers.png), squelch paddles and
main-power switch have separate cast housings, pivot bearings and physical stops.

**Voice evaluation:** settings show recognition, interpretation and pilot-speech
timings and failures. Export includes recognized words, interpreted fields,
model configuration and available usage data, without keys or raw audio.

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

Run the same regression checks used by GitHub (Node.js 20+ also runs the browser voice primitive checks):

```sh
bash tools/ci_check.sh /path/to/godot
```

The checks cover campaign locks/persistence, seeded content and grids, rotated
posts/stairs/roof/optics, native menu and paper input, simultaneous radio calls,
physical mechanisms/cards, training progression, effect cleanup and actual audio
mixer levels and silent tails. Voice checks cover receiver volume/squelch,
radio filtering, provider event handling and audio-before-paper timing. Fixtures
use isolated progress profiles and the same assignment entry point as the game.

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
materials live in the workshop, town, woodland and fieldwork Blender files
under `art_source/`. The runtime imports GLBs.
The country atlas is an editable SVG. [Art source notes](art_source/README.md)
record the model anchors and authoring contracts.

```sh
uv run tools/build_assets.py
uv run tools/build_town.py
uv run tools/build_woodland.py
uv run tools/build_fieldwork.py
uv run tools/build_audio.py
```

These rebuild the original art and ten sound clips. Render repeatable actual
scene views with:

```sh
godot --path . --rendering-method gl_compatibility res://tools/capture_world.tscn -- \
  --output-dir=/tmp/talk-on-review
godot --path . res://tools/capture_valley.tscn -- --output-dir=/tmp/talk-on-valley
```

The project uses fictional analog radio machinery. Its five-radio complement
was informed by the [official DCS AH-64D manual](https://www.digitalcombatsimulator.com/upload/iblock/c22/hyhtbs5kqjyjauapanut3az7bbs3p3b1/DCS_AH-64D_Quick_Start_Manual_EN.pdf),
and its manual plotting/reference workflow by [Iron Nest's in-game equipment](https://steamcommunity.com/sharedfiles/filedetails/?id=3673768517).
It is a game procedure, not an operational JTAC trainer.

No licence has been chosen for the original code, models, textures and sounds,
so their rights are reserved. Bundled [Cousine](assets/ui/fonts/OFL.txt) and
[Barlow Condensed](assets/ui/fonts/BarlowCondensed-OFL.txt) fonts retain their SIL
Open Font Licenses. No third-party game assets are bundled.
