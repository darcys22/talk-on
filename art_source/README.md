# Editable TALK-ON art

The runtime uses the committed GLB scenes in `assets/models/`. The compressed
[`talk_on_workshop.blend`](talk_on_workshop.blend) contains the room, equipment,
landmarks and vehicles. Separate galleries hold the streets, trees and lane
furniture. Rebuild the art from the project root.

```sh
uv run tools/build_assets.py
uv run tools/build_town.py
uv run tools/build_woodland.py
uv run tools/build_fieldwork.py
```

Each script's inline dependency metadata installs
the Blender authoring runtime and image tools through uv. Playing, importing
the committed GLBs and exporting the game require no Blender installation.
`.gdignore` keeps this source gallery outside Godot's import pipeline.

The generator authors edited mesh profiles, hollow vessels, curved handwheel
spokes, bevels, UVs and material batches before glTF export. Shared external
PNG maps live in `assets/textures/`; keep their relative paths when moving a
GLB. Images are packed into the editable Blender source as well. Small props
are arranged as a spaced gallery; the kilometre-scale valley ridge sits far
to one side so it does not cover the equipment.

## Valley models

Run `uv run tools/build_assets.py --refresh-vehicles` to rebuild the truck
and tank, their shared maps and both entries in the workshop. The shapes
live in `tools/field_truck.py` and `tools/field_tank.py`. Their ground
origins sit between the wheels, with the front facing Godot −Z. Select
named vertex groups in the gallery to edit individual pieces.

`tools/vehicle_art.py` packs paint and surface finishes into the two
`vehicle_paint` and `vehicle_orm` atlases. Keep the Patina vertex colours
when exporting. The terrain uses `vehicle_ground.png`, with 16 directions
per vehicle projected from its finished mesh at the 25° sun elevation.
The first two rows belong to the truck and the last two to the tank.

The barn, church and farm roots sit at survey level. Their timber boards,
stone courses, roof details and windows use `rural_masonry.png`. To update
just these three models and their workshop entries, run
`uv run tools/build_assets.py --refresh-rural`.

- [Town](town.blend) holds eight `town_*` modules. Street frontages face
  Godot +Z and fit 24 × 14 m plots on 26 m centres. The market, weavers,
  inn and gables alternate along the streets. The hall, mill, cottage and
  cart shed have their own footprints. They share `town_masonry.png`.
- [Woodland](woodland.blend) holds the oak, fir, poplar, copse and hedge.
  Retain their ground origins, opaque surfaces, vertex pigment and
  `woodland_leaves.png` when editing the crowns.
- [Fieldwork](fieldwork.blend) includes a 10 m fence repeat along +X, a
  hayrick group, a telephone pole and a 40 m wire span. The wires start at
  the first pole and end on the next pole's insulators. This generator also
  bakes the seamless `valley_noise.png` shared by ground, ridges and sky.

Each repeated GLB has one mesh. Keep its local transform intact so the
instanced mesh, bounds and optical surface coincide. The scene review uses
the same imported models as the game.

## Current room and equipment

`tower_room.glb` has an 11×8m interior, 3.4m ceiling underside and an accessible
roof at Y3.60. The narrower downstairs windows have a clear band from Y1.30
to Y2.30. Steel/wood joinery, weather seals, caged lamps and pipework are
authored geometry. A wall shelf holds an enamel mug, thermos, bound manuals
and padded headphones; a separate rack carries tools and spare wire. These
details sit above the walking paths. The tool rack is offset along the west
wall to Z1.20, clear of the high ventilation grille. Room concrete uses a separate subtle
plaster map with world-scale planar UVs; machinery retains its shared paint,
wood and metal atlas.

`ObservationRoofStairs` contains edited open-channel stringers, twenty open
grating treads, folded nosings, bolts and continuous inclined handrails. The
clear stair width is Z−3.80–−2.60. The flight climbs west along the front
wall from X3.85 to X−0.15, with twenty 0.18m rises and 0.20m treads.
`StairBaseAnchor` is `(3.85, 0, -3.20)`; `StairTopAnchor` is
`(-0.15, 3.60, -3.20)`. The east approach is clear of the radio cabinet and
the upper landing exits west. The inclined handrail is clear of signage,
saddle clamps and mounting brackets along the full walking lane.

`RoofDeckAnchor` is `(0, 3.60, 0)`. The real roof opening covers
X−0.10–2.15/Z−3.95–−2.40; roof slabs, ceiling ribs and deck plates stop around
that opening. The continuous traction-plate surface avoids overlapping seam
planes. Perimeter guards reach Y4.65, below the observer's roof eye height.
Keep the `RoofWindsockMast` support separate from the lower roof rails at
export. Combining their bounds would hide the empty space above the railing
from the optical camera's near-plane check. Rebuild just the room with
`uv run tools/build_assets.py --refresh-room`.

`RoofWeatherInstrumentMast` has twin bolted posts, braces, mounting brackets
and a rain hood outside the western walking edge. Its `WindInstrumentMount`
is `(-5.20, 5.45, -1.60)`, with +Z facing inward along world +X.
An extended galvanised bridge carries the finished fabric windsock above the
instrument hood. `WindsockPivot` is `(-5.31, 7.65, -1.60)` and rotates around
Y; the open sock points along native +Z, so `rotation.y = -wind_from` in
radians points downwind. Its child `WindsockPitch`, at local `(0, 0, 0.65)`,
rotates around X: positive angles lower the tail in calm air. A braced
overhead cantilever holds the mouth downwind of its mast, and the raised
mount keeps even the fully drooping cloth above the rain hood for every wind
heading. `WindsockCloth1`–`WindsockCloth6` form a
serial chain of six 0.258333m fabric sections. Each pivot is at its inlet;
small local rotations provide flutter without moving the metal fork. The
1.55m sock has a 0.22m inlet radius, 0.065m outlet radius, real inner/outer
cloth walls, hem piping, lock stitches, lacing eyelets and a trunnion hoop.
Exported cloth and hoop vertices stay above Y6.137974 through 0–1.30rad
droop, at least 0.249974m above the hood, and remain at least 0.430309m
downwind of the mast axis. Heading rotation preserves those clearances.

The rear wall groups orders and the card printer in one corner, an analog
time-of-day clock and conversation printer in the centre, and the unified
radio in the other corner. Its operator's drill hangs from the ceiling above
the cabinet's front, clear of the body. The portable rangefinder is carried,
placed with P and used through its optical sight;
its built-in magnetic compass retains the deployed instrument's bearing.
The independent handheld compass has a real open sight and reading prism.

The rangefinder's rear measurement repeater is one sealed olive casting with
three independently glazed, genuinely recessed brass apertures. Protected
enamel legends read AZT / RNG / ELE, matching the sight. The runtime supplies
red bearing (0.1°), live ground range (whole metres) and signed elevation
(0.01°); the body and sight share those measurements. The range face shows
`----` when the optical ray has no visible-surface return.
`BearingReadout`, `RangeReadout` and `ElevationReadout` are at
`(-0.19, 0.155, 0.264)`, `(0, 0.155, 0.264)` and `(0.19, 0.155, 0.264)`.
Each has a matching `<Name>Hit`, an unrotated +Z face and a 0.145×0.046m clear
aperture. Glass is recessed under the protective bezel; screws stay outside
the numerical faces and legends. The physical magnetic capsule remains on
top, now forward of the bank: `RangeCompassCard` is at `(0.225, 0.212, -0.10)`.
`OpticalOrigin` at `(0, 0.015, -0.208)` is the objective midpoint, with −Z
forward. Both the optical camera and live visible-geometry range ray use it.
`ZoomCoarseWheel` / `ZoomFineWheel` retain their independent spindles and
`<Name>Hit` anchors, with inlaid Z hub marks. `RecordRangeButton` and its
`Hit` retain the NOTE face for recording the displayed return. The obsolete
range-drum wheel names and unused readout anchors have been removed.
The carrying handle, eyepieces, coarse/fine zoom wheels and tripod
mechanisms retain their independent nodes and actions. The three top windows
are the only measurement labels and numerical displays. The tripod retains
its four mechanical pan and elevation wheels with no lower plaques,
duplicate angle windows or leftover display mounts. Rebuild this instrument and its tripod
without exporting or changing any other equipment:

```sh
uv run tools/build_assets.py --refresh-rangefinder
```

Use `--refresh-tripod` to rebuild the support alone while preserving the
portable instrument's GLB byte-for-byte.
Use `--refresh-room-and-tripod` to rebuild the cleared stair handrail and
unlabelled support together, preserving every other exported prop.

`map_table.glb` is a rebuilt wall-side drafting table with upright mortised
legs, crossed stays, a full-width hinge, genuine open quadrant slots and
independent clamp wheels. The deck is 5.60×2.50m; the plotting sheet is
5.20×2.25m. Rebuilt base rails, stays, hinge, quadrants and deck bearers support
the larger sheet. Fasteners, edge binding, paper clips,
pencil tray and worn oak retain their real construction and dimensions.

The room places the table at post-local `(-4.10, FLOOR_Y, -0.70)` with +90°
yaw: the long edge follows the west wall and the operator faces west from
the central aisle. `Tower.TABLE_FOOTPRINT` conservatively encloses the full
15–55° travel, including the side mechanisms. Actual imported geometry is
checked clear of the wall, ceiling and stair aisle at both angle stops. The
highest geometry is 2.7501m above the floor, leaving 0.6499m to the ceiling
underside. The full tilt sweep retains 17.76cm west-wall clearance and an
11cm gap to the rotated card printer; the central walking aisle stays clear.

`DeckPivot` is at `(0, 0.68, 0.90)` with default X rotation +38°.
`HingedDraftingDeck` is its child at `(0, 0.052, -1.25)`.
`MapPaperAnchor` is deck-local `(0, 0.011, 0)`, rotated −90° around X;
its default model-local position is approximately `(0, 1.4992, -0.0462)`
with rotation −52°. The live paper sits 3mm above the authored sheet.
The sheet's +Y points to its top, +Z toward the operator. Its 1872×810
viewport matches the physical paper aspect, keeping printed circles and
bearings undistorted. The plotter grid fills over 80% of the paper beside a
compact left tool strip; context is added within valid grid coordinates
without cropping the native mission sector. The held map retains its
original 1240×900 layout and native bounds.

Fixed quadrants carry the open slots. Clamp followers and wheels move with
the deck pivot; `SideClampWheelL` / `SideClampWheelR` sit pivot-local at
`(±2.90, 0, -1.70)`. Their corresponding `<Name>Hit` markers are a further
0.12m outward. The wheels turn independently around local X. Paper, ink,
reference cards and hit targets follow the hinge while the base stays upright.

[`map_table.blend`](map_table.blend) is a dedicated editable scene at the
origin with packed materials. The same table also remains in the packed
workshop gallery. Rebuild both source files and this GLB, preserving all
other equipment exports:

```sh
uv run tools/build_assets.py --refresh-table
```

## Raised wristwatch

`wristwatch.glb` has a semantic `Wristwatch` root. Its 48mm turned steel case,
brass bezel, swept lugs, fluted winding crown, enamel dial and mineral crystal
sit on a complete curved canvas strap with individual stitches, a hollow
buckle and spring bars. A shaped operator's wrist and relaxed hand extend
from a tailored twill coat cuff; the case is proportionate to the roughly
65mm wrist. The watch face points along local +Z and is centred at X/Y0.
`WatchFaceAnchor` is `(0, 0, 0.0123)`. Independent `WatchHourHand`,
`WatchMinuteHand` and `WatchSecondHand` pivot about local Z at depths
0.0135/0.0143/0.0151m. Negative rotation is clockwise when viewed from the
front. Runtime uses the same time of day as the wall clock and chooses the
raised-view camera placement; there is no baked time or countdown.

## Dual-watch voice radio contract

`radio.glb` is one finished continuous cabinet. Its front is local +Z;
`ReceiverSidePanel` faces local +X, with a +90° Y rotation. The front carries
two inset A/B receiver strips, centre microphone meter, a separate hooked
bell earpiece and articulated carbon transmitter, porcelain-faced PTT key, transmit
selector and cloth-backed pressed speaker grille. Grid drums, heading wheels,
readback/repeat buttons, clearance and abort levers have been removed from
both geometry and runtime bindings. Those instructions are spoken.

`FrontControls` contains `VolumeWheelA/B`, `SquelchLeverA/B`,
`TxSelectorLever`, `Earpiece`, `TransmitterMicrophone` and `TransmitButton`. The fluted bakelite
volume knobs have independent spindles, skirts, engraved scales and cream
indices. Squelch and transmit A/B selection are genuine two-position levers,
with separate hinge axles, insulated grips, quadrants and readable stops.
The transmit selector has a genuine octagonal travel opening, paired curved
sector cheeks, broad shouldered forged arm, spring detent and replaceable
end stops. Its hollow, turned oxblood bakelite T grip has stepped brass
ferrules and a split cast clamp. The shorter squelch paddles have individual
sealed cast pods, polished slot lips, pivot collars and ivory indices.
A dedicated worn midtone paint/metal atlas keeps those assemblies distinct
from the dark fascia under ordinary room lighting. All moving controls keep separate named nodes with
`<Name>Hit` anchors on the visible faces. Wheels rotate around local Z;
the main-power, squelch and A/B levers rotate around local X; push-buttons
move along local −Z. The earpiece lifts 0.04m along +Y while held; its fixed
fork and leather-lined hook stay on the cabinet. PTT uses true press/release capture, including release
outside its geometry, and a separate cancellation signal.

The hollow turned bakelite receiver bell has a real inner acoustic cup,
soft cushion, brass retaining lip, pierced diaphragm and fluted handle.
`Earpiece` is at `(-0.06, 1.25, 1.10)`; its radius is 0.108m and the grip
ends at Y1.434. `EarpieceHit` is local `(0, 0.050, 0.143)` at the assembly
midpoint, with an additional `EarpieceGripHit` at `(0, 0.125, 0.048)`.
`TransmitterMicrophone` at `(0.05, 0.93, 1.13)` stays fixed on its cast
articulated fork. Its 0.13m protective rim encloses a genuinely drilled brass
grille and acoustic fabric; `TransmitterMicrophoneHit` is local
`(0, 0, 0.143)`. Both have modelled woven textile leads and threaded glands.
The key at `(0, 0.55, 1.085)` has twin return springs, a 0.280×0.180m
bakelite cap and inlaid PUSH TO TALK porcelain; its hit is local `(0, 0, 0.060)`.

`ReceiverAReadout` / `ReceiverBReadout` identify each receiver's assigned
memory and type. `ReceiverAFrequencyReadout` / `ReceiverBFrequencyReadout`
show those assigned frequencies, independently of the programming selector.
`TxSelectorReadout` identifies the outgoing channel. Squelch and main-power paddles travel
±0.55rad, and the transmit selector travels ±0.65rad, around local X. Their
authored arms point along +Z at centre, making the two stops true up/down
positions rather than two tilts of an upright pole. `ARxLamp` and `BRxLamp`
are separate lens-only meshes and can illuminate together; `TxLamp` is the
outgoing-voice indicator. `MicrophoneNeedle` pivots around local Z to show
actual microphone level. Labels show only instrument settings, never pilot
conversation or countdowns.

The side retains `RadioSelectWheel`, plus
`TypeWheel`, `CoarseTuneWheel`, `FineTuneWheel`, `ModeWheel`,
`GeneratorLever` (the single MAIN POWER action) and `SignalNeedle`.
`AssignAButton` and `AssignBButton` load the memory being programmed into
receiver A or B. `AssignALamp` / `AssignBLamp` are green lens-only meshes
beside those buttons, at side-local `(-0.085, 0.36, 0.549)` and
`(0.275, 0.36, 0.549)`, radius 0.020m. They show whether that receiver holds
the programmed memory and brighten briefly on an accepted load.
`SideRadio1Lamp`–`SideRadio5Lamp` indicate which memory
is being edited; `SideRadio1NoteHit`–`SideRadio5NoteHit` sit on the actual
R1–R5 plaques for reference notes. They do not indicate reception or TX.
The side signal needle measures the programmed memory without changing TX.
MAIN POWER uses the same sealed cast-pod family with a larger oxblood
isolation paddle, ON/OFF stop plates and independent pivot collars. Its
GeneratorLever pivot is inside GeneratorLeverSealedMount at 1.22 scale;
GeneratorLeverHit is lever-local `(0, 0, 0.139)`. The transmit window sits
above its gate at `(-0.60, 0.77, 1.029)`, clear of the handle at both stops.
Turned grip and paddle side surfaces use smooth normals; the cast edges,
forged webs, bore rims and end-cap boundaries remain crisp.
The MONITOR A + B, PROGRAM MEMORY and memory-count footer plaques
have been removed from the geometry.

Rebuild the radio and live-ranging control anchors without exporting any
other props:

```sh
uv run tools/build_assets.py --refresh-radio-and-rangefinder
```

Regenerate the radio alone while preserving every other GLB and its source
position in the packed gallery:

```sh
uv run tools/build_assets.py --refresh-radio
```


## Handheld operator manual

`radio_manual.glb` has a `RadioManual` root. It is a real open book in local
XY, printed faces toward +Z. Two rounded leather cover boards, canvas lining,
individual paper signatures, curved gutters, impressed fore-edges, saddle
stitching, raised sewn spine bands and folded brass corner guards remain visible
around the printed pages. A profiled supporting
left hand, curved fingers/thumb and folded coat cuff carry the lower corner.
The cover spans approximately X±0.2095/Y±0.148; the holding cuff extends to
Y−0.272. The book uses the established authored material family.

`ManualLeftPage` is `(-0.106, 0, 0.014)` and `ManualRightPage` is
`(0.106, 0, 0.014)`, both with +Y at the top and +Z toward the observer.
Each live print rectangle is 0.178×0.232m. `ManualLeftPaper` and
`ManualRightPaper` are independent named meshes with full 0–1 page UVs,
3mm below their anchors. The runtime can replace only their paper materials
with readable page SubViewports; the actual book remains imported geometry.
`ManualGripAnchor` is `(-0.177, -0.157, -0.012)`. Book pages never capture
plotting or camera movement, and the other hand can retain the notes board.

Regenerate the manual without exporting any other prop, retaining its
`RadioManual` root and position in the packed editable gallery:

```sh
uv run tools/build_assets.py --refresh-manual
```


## Small reference card

`reference_card.glb` is a 0.13×0.09m card in local XY: +Y is the top and +Z
is its printed face. `ReferenceCardPaper` is a separate mesh with full 0–1
UVs for the immutable designed print texture. `CardPrintAnchor` is centred
at `(0, 0, 0.002)`; `CardTextAnchor` sits near the top-left at
`(-0.058, 0.036, 0.002)`.
Runtime instances enlarge this finished source in local XY: ×1.4 on the printer
and clipboard, ×6 on the chart and ×4 on the radio. The printed face, physical
outline and pointer bounds share these dimensions. The five-memory form gives
frequency figures their own prominent column rather than squeezing two small
lines into every preset row.

The radio and printer provide attachment/tray anchors; the card controller
owns the physical printed card. `ReferenceCardMount` lies on the cabinet's
front plane at `(-0.96, 0.50, 1.004)`. Its broad usable rectangle in mount-local
XY is `Rect2(-0.27, -0.32, 2.46, 2.14)`, allowing free placement across the
front. Raised controls require the positioned card to clear their geometry.
The dedicated card printer stays at post-local `(-4.65, FLOOR_Y, 3.00)` and is
rotated +90° around Y (`PI * .5`), matching the wall-side plotter. Its front faces
post-local east into the central aisle; orders and radio-log typewriters retain
their wall orientations. `Tower.CARD_PRINTER_FOOTPRINT` encloses the rotated table, housing
and delivery tray for tripod exclusion. The print button, selector and tray
anchors inherit the same root transform.

The printer's `CardKindWheel` is a front-facing, two-position FIELD/RADIOS
selector beside the red print button, with `CardKindWheelHit` and a separate
`CardKindReadout` anchor. Its delivery tray's `OutputTrayAnchor` is
`(0.10, 0.998, 0.53)`; rotate
the card −90° around X and offset its centre upward 6mm to rest face-up on
the tray. The operator's drill uses authored folded-brass ceiling hangers;
at position Y2.85 and scale 1.25 its mounting plates meet the 3.4m ceiling.

## Review

After import, `tools/capture_art.tscn` renders room/equipment/landmark views;
`tools/capture_world.tscn` checks the actual player view and controls at two
window sizes. `tools/capture_valley.tscn` records the window, roof, binoculars
and eyepiece at 1440 × 900 and 960 × 600. It includes the three posts and a
repeatable generated assignment. Run it with both the desktop renderer and
`--rendering-method gl_compatibility` to check distant trim and foreground
occlusion. Add `--vehicles-only` after the argument separator to capture
the truck and tank groups at full optical zoom plus close-up art views
from a separate review camera. The [project README](../README.md#source-and-authored-assets)
gives the capture commands.
