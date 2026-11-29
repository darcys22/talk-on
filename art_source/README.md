# Editable TALK-ON art

The runtime uses the committed GLB scenes in `assets/models/`. The compressed
[`talk_on_workshop.blend`](talk_on_workshop.blend) contains their editable
geometry and packed materials. Rebuild the original art with:

```sh
uv run tools/build_assets.py
```

Run this from the project root. The script's inline dependency metadata installs
the Blender authoring runtime and image tools through uv. Playing, importing
the committed GLBs and exporting the game require no Blender installation.
`.gdignore` keeps this source gallery outside Godot's import pipeline.

The generator authors edited mesh profiles, hollow vessels, curved handwheel
spokes, bevels, UVs and material batches before glTF export. Shared external
PNG maps live in `assets/textures/`; keep their relative paths when moving a
GLB. Images are packed into the editable Blender source as well. Small props
are arranged as a spaced gallery; the kilometre-scale valley ridge sits far
to one side so it does not cover the equipment.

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
the upper landing exits west. A physical ROOF ACCESS sign marks the route.

`RoofDeckAnchor` is `(0, 3.60, 0)`. The real roof opening covers
X−0.10–2.15/Z−3.95–−2.40; roof slabs, ceiling ribs and deck plates stop around
that opening. The continuous traction-plate surface avoids overlapping seam
planes. Perimeter guards reach Y4.65, below the observer's roof eye height.
`RoofWeatherInstrumentMast` has twin bolted posts, braces, mounting brackets
and a rain hood outside the western walking edge. Its `WindInstrumentMount`
is `(-5.20, 5.45, -1.60)`, with +Z facing inward along world +X.

The rear wall groups orders and the card printer in one corner, an analog
time-of-day clock and conversation printer in the centre, and the unified
radio in the other corner. Its operator's drill hangs from the ceiling above
the cabinet's front, clear of the body. The portable rangefinder is carried,
placed with P and used through its optical sight;
its built-in magnetic compass retains the deployed instrument's bearing.
The independent handheld compass has a real open sight and reading prism.

`map_table.glb` is a full-size drafting table with upright tapered legs, a
front hinge, genuinely open quadrant slots and side clamp wheels. Its
3.04×2.18m deck holds a 2.72×1.974194m plotting sheet at 38°. Runtime paper
attaches to `MapPaperAnchor`: model-local position
`(0, 1.468668, 0.006772)`, rotation X −52°. The anchor's +Y points toward the
top of the sheet; +Z points above the paper toward the operator. The live
paper sits 3mm above the authored sheet.

`DeckPivot` lies at the actual full-width hinge `(0, 0.748, 0.827)` and has a
default X rotation of +38°. `HingedDraftingDeck` is its child, at local offset
`(0, 0.051911616, -1.090035864)`, preserving the original default paper pose.
Runtime tilt is 15–55° around that hinge. Fixed base quadrants retain the
slots; the clamp followers, spindles and `SideClampWheelL` / `SideClampWheelR`
travel with the pivot. Each wheel turns around local X and has a corresponding
`SideClampWheelLHit` / `SideClampWheelRHit` marker facing outward along ±X.

## Unified radio contract

`radio.glb` is one cabinet. Its front is local +Z. `FrontControls` contains
the six grid drums, heading wheels, numbered memory selector and primary
actions. `ReceiverSidePanel` faces local +X, with a +90° Y rotation, and
contains the type, coarse/fine tuning, power, mode, volume and signal controls.
Use each control's actual basis when testing pointer facing or dragging.

Moving controls retain separate named nodes, with `<Name>Hit` anchors on
their visible faces. Wheels rotate around local Z; levers rotate around
local X; push-buttons move along local −Z. `RadioSelectWheel` is on `ReceiverSidePanel`, beside its selected-bank
readout, and selects one of five memories. `TypeWheel` changes that memory's
radio type.
`Radio1Lamp` through `Radio5Lamp` are separate lens-only meshes, so changing
selected-lamp emission leaves the brass bezels and number plates unchanged.
`SideRadio1Lamp` through `SideRadio5Lamp` repeat those indications on the
receiver face. Front `Radio1NoteHit`–`Radio5NoteHit` and side
`SideRadio1NoteHit`–`SideRadio5NoteHit` sit on the R1–R5 labels, so clicking an
actual label can record that memory without selecting or retuning it.

The front-right action column places handset/transmit above clearance and
abort. Confirm/repeat accompany a static CHECK WALL LOG plaque. Runtime
instrument inscriptions show settings and manual data; pilot conversation
and flight progress are printed on the wall log.

## Small reference card

`reference_card.glb` is a 0.13×0.09m card in local XY: +Y is the top and +Z
is its printed face. `ReferenceCardPaper` is a separate mesh with full 0–1
UVs for the immutable designed print texture. `CardPrintAnchor` is centred
at `(0, 0, 0.002)`; `CardTextAnchor` sits near the top-left at
`(-0.058, 0.036, 0.002)`.

The radio and printer provide attachment/tray anchors; the card controller
owns the physical printed card. `ReferenceCardMount` lies on the cabinet's
front plane at `(-0.96, 0.50, 1.004)`. Its broad usable rectangle in mount-local
XY is `Rect2(-0.27, -0.32, 2.46, 2.14)`, allowing free placement across the
front. Raised controls require the positioned card to clear their geometry.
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
window sizes. Review the final rendered geometry and readable paper in-game
before accepting a source-only change.
