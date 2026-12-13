# /// script
# requires-python = ">=3.13"
# dependencies = ["bpy==5.3.0", "numpy>=2.3", "pillow>=12"]
# ///
"""Author the town and roadside modules in Blender. Run with uv run tools/build_town.py.

Dimensions are in metres, in the game's X / height / Z coordinates. Origin is
at ground level in the centre of a 24 × 14 m parcel. The shop fronts face +Z.
"""
from math import cos, sin, tau

import bpy
import numpy as np
from PIL import Image, ImageDraw, ImageOps

from build_assets import MODELS, SOURCE, TEXTURES, share_glb_textures

LIME, OCHRE, BLUSH, BRICK, SLATE, CLAY, COPPER, STONE = range(8)
OAK, SHUTTER, ZINC, CASEMENT, FACTORY, DOOR, CANVAS, OCULUS = range(8, 16)
TILE = 256
GUTTER = 14


def make_atlas():
    """Paint the shared workshop finishes with mortar, weathering and rain marks."""
    rng = np.random.default_rng(1220)
    atlas = Image.new("RGB", (TILE * 4, TILE * 4))
    palette = ["e0cfab", "c29155", "bc8269", "94543b", "47545a", "a34d32", "607e73", "b5ab93",
               "553c2e", "3b584f", "363e40", "eee1bd", "695e50", "5b4333", "964130", "383732"]

    def noise(w, h):
        field = Image.fromarray(rng.standard_normal((h, w)).astype("float32"))
        return np.asarray(field.resize((TILE, TILE), Image.Resampling.BICUBIC))

    for index, color in enumerate(palette):
        tile = Image.new("RGB", (TILE, TILE), "#" + color)
        draw = ImageDraw.Draw(tile)
        base = np.array(tile.getpixel((0, 0)))

        def tint(delta):
            return tuple(np.clip(base + delta, 0, 255).astype(int))

        if index in (BRICK, STONE, SLATE, CLAY):
            w, h = {BRICK: (7, 4), STONE: (35, 16), SLATE: (9, 9), CLAY: (7, 8)}[index]
            masonry = index in (BRICK, STONE)
            draw.rectangle((0, 0, 255, 255), tint(35 if masonry else -48))
            for y in range(-h, TILE, h):
                for x in range(-w + (y // h % 2) * (w // 2), TILE, w):
                    bounds = (x, y, x + w - 2, y + h - (2 if masonry else 1))
                    draw.rounded_rectangle(bounds, radius=0 if masonry else 2, fill=tint(rng.integers(-19, 20)))
                    draw.line((x + 2, y + h - 2, x + w - 3, y + h - 2), tint(-20))
        if index in (LIME, BLUSH, OCHRE):
            # Flaking limewash, especially around the base of the wall.
            for _ in range(54):
                x = rng.integers(0, TILE)
                y = int(rng.choice([16, 219, 232]) + rng.integers(-14, 16))
                for _ in range(7):
                    x += rng.integers(-2, 3)
                    y += rng.integers(-2, 3)
                    draw.ellipse((x, y, x + 3, y + 2), tint(rng.integers(-42, -11)))
        if index in (OAK, SHUTTER, COPPER):
            for x in range(0, TILE, 32):
                draw.line((x, 0, x, 255), tint(-28), width=2)
                draw.line((x + 2, 0, x + 2, 255), tint(22))
        if index == SHUTTER:
            for y in (32, 220):
                draw.rectangle((0, y, 255, y + 11), "#212627")
                for x in range(17, TILE, 55):
                    draw.ellipse((x, y + 2, x + 6, y + 8), "#9b8766")
        if index in (CASEMENT, FACTORY):
            step = 112 if index == CASEMENT else 56
            draw.rectangle((0, 0, 255, 255), "#827b6d" if index == CASEMENT else "#423d36")
            draw.rectangle((10, 10, 246, 246), tint(-5))
            for x in range(16, 240, step):
                for y in range(16, 240, 56):
                    pane = int(rng.integers(-15, 18)) + (240 - y) // 6
                    draw.rectangle((x + 3, y + 3, x + step - 3, y + 53), "#181a1c")
                    draw.rectangle((x + 6, y + 10, x + step - 4, y + 52),
                                   (31 + pane, 40 + pane, 43 + pane))
        if index == DOOR:
            for x in (0, 128):
                for a, b in ((8, 61), (71, 172), (182, 246)):
                    draw.rectangle((x + 14, a, x + 114, b), tint(-26))
                    draw.rectangle((x + 23, a + 9, x + 105, b - 4), tint(9) if a > 8 else "#273034")
                draw.ellipse((118 - x // 4, 149, 137 - x // 4, 157), "#b99057")
        if index == CANVAS:
            for x in range(8, TILE, 32):
                draw.rectangle((x, 0, x + 15, 255), "#d4bd92")
        if index == OCULUS:
            draw.ellipse((2, 2, 254, 254), "#e3d7b5", "#a48044", width=9)
            draw.ellipse((23, 23, 233, 233), "#2d4347", "#574936", width=7)
            for i in range(12):
                a = tau * i / 12
                petal = [(128 + r * sin(a + da), 128 - r * cos(a + da))
                         for r, da in [(31, 0), (73, -.22), (104, 0), (73, .22), (31, 0)]]
                draw.polygon(petal, "#6b8579" if i % 2 else "#486263")
                draw.line(petal, "#d9bb84", width=6)
            draw.ellipse((96, 96, 160, 160), "#a48044", "#e3d7b5", width=8)

        wear = noise(8, 8) * 4 + noise(50, 50) * 3 + noise(TILE, TILE) * 4
        if index in (OAK, SHUTTER, COPPER, ZINC):
            wear += noise(128, 5) * 7
        if index in (LIME, BLUSH, OCHRE, BRICK):
            height = np.linspace(0, 1, TILE)[:, None]
            wear -= height ** 6 * (37 + noise(56, 4) * 8)
            wear -= (1 - height) ** 9 * (35 + noise(84, 3) * 11)
            wear += noise(40, 3) * 4
        paint = np.clip(np.asarray(tile) + wear[..., None], 0, 255).astype(np.uint8)
        # Dilate each swatch to keep the neighbouring colours out of distant mip levels.
        tile = ImageOps.fit(Image.fromarray(paint), (TILE - GUTTER * 2,) * 2)
        swatch = Image.fromarray(np.pad(np.asarray(tile), ((GUTTER, GUTTER), (GUTTER, GUTTER), (0, 0)), "edge"))
        atlas.paste(swatch, (index % 4 * TILE, index // 4 * TILE))

    path = TEXTURES / "town_masonry.png"
    atlas.save(path, optimize=True)
    material = bpy.data.materials.new("Town • aged render, tile, brick and joinery")
    shader = material.node_tree.nodes.get("Principled BSDF")
    shader.inputs["Roughness"].default_value = 0.92
    texture = material.node_tree.nodes.new("ShaderNodeTexImage")
    texture.image = bpy.data.images.load(str(path))
    texture.image.name = path.stem
    material.node_tree.links.new(texture.outputs["Color"], shader.inputs["Base Color"])
    return material


FULL = [(0, 0), (1, 0), (1, 1), (0, 1)]


class Building:
    """Retain editable quads and per-corner UVs in one mesh, one draw surface."""
    def __init__(self):
        self.verts = {}
        self.faces = []
        self.uv = []

    def face(self, points, tile, coords):
        self.faces.append([self.verts.setdefault((x, -z, y), len(self.verts)) for x, y, z in points])
        pad = GUTTER / TILE
        for u, v in coords:
            self.uv.append(((tile % 4 + pad + u * (1 - 2 * pad)) / 4,
                            (3 - tile // 4 + pad + v * (1 - 2 * pad)) / 4))

    def object(self, name, material):
        mesh = bpy.data.meshes.new(name)
        mesh.from_pydata(list(self.verts), [], self.faces)
        assert not mesh.validate(), name
        assert all(poly.area > 1e-6 for poly in mesh.polygons), name
        uv = mesh.uv_layers.new(name="Town atlas")
        for loop, coord in zip(uv.data, self.uv, strict=True):
            loop.uv = coord
        mesh.materials.append(material)
        obj = bpy.data.objects.new(name, mesh)
        bpy.context.collection.objects.link(obj)
        return obj


class Frame:
    """A local facade with +Z facing out, rotatable in quarter turns."""
    def __init__(self, model, origin=(0, 0, 0), turn=0):
        self.model = model
        self.origin = origin
        self.turn = turn % 4

    def point(self, x, y, z):
        ox, oy, oz = self.origin
        u, v = [(x, z), (z, -x), (-x, -z), (-z, x)][self.turn]
        return ox + u, oy + y, oz + v

    def at(self, x=0, y=0, z=0, turn=0):
        return Frame(self.model, self.point(x, y, z), self.turn + turn)

    def face(self, tile, points, coords=FULL):
        self.model.face([self.point(*p) for p in points], tile, coords)

    def block(self, tile, width, height, depth):
        self.taper(tile, width, depth, height, width, depth)

    def taper(self, tile, w, d, h, top_w, top_d):
        rings = [[(i * x / 2, y, j * z / 2) for i, j in ((-1, 1), (1, 1), (1, -1), (-1, -1))]
                 for y, x, z in ((0, w, d), (h, top_w, top_d))]
        lower, upper = rings
        for i in range(4):
            self.face(tile, [lower[i - 1], lower[i], upper[i], upper[i - 1]])
        self.face(tile, upper)
        self.face(tile, lower[::-1])

    def window(self, tile, width, height, recess=0.18):
        """Reveal faces meet a genuine opening in the facade, avoiding decals at long range."""
        a = width / 2
        rim = [(-a, 0, 0), (a, 0, 0), (a, height, 0), (-a, height, 0)]
        pane = [(x, y, -recess) for x, y, _ in rim]
        self.face(tile, pane)
        for i in range(4):
            self.face(STONE if i == 1 else OAK, [rim[i - 1], rim[i], pane[i], pane[i - 1]])

    def facade(self, tile, width, height, floors, bays, glazing=CASEMENT,
               doors=(), shutters=False, shop=False):
        pitch = width / bays
        level = height / floors

        def panel(x0, x1, y0, y1):
            points = [(x0, y0, 0), (x1, y0, 0), (x1, y1, 0), (x0, y1, 0)]
            self.face(tile, points, [(x / width + .5, y / height) for x, y, _ in points])

        for floor in range(floors):
            bottom = floor * level
            for i in range(bays):
                x = (i + .5) * pitch - width / 2
                door = floor == 0 and i in doors
                wide = floor == 0 and shop and not door
                w = pitch * (.8 if wide else .51 if door or glazing == FACTORY else .39)
                sill = bottom + level * (.045 if door else .16 if wide else .25)
                lintel = bottom + level * .83
                panel(x - pitch / 2, x + pitch / 2, bottom, sill)
                panel(x - pitch / 2, x + pitch / 2, lintel, bottom + level)
                panel(x - pitch / 2, x - w / 2, sill, lintel)
                panel(x + w / 2, x + pitch / 2, sill, lintel)
                self.at(x, sill).window(DOOR if door else FACTORY if wide else glazing, w, lintel - sill)
                if shutters and not door:
                    for side in (-1, 1):
                        self.at(x + side * w * .76, sill, .065).block(SHUTTER, w * .44, lintel - sill, .15)
                if door or wide or glazing == FACTORY:
                    self.at(x, lintel, .09).block(STONE, w + .35, .22, .25)

    def house(self, tile, w, d, h, floors, bays, doors, *, glazing=CASEMENT,
              shop=False, shutters=False, sides=True, fascia_drop=0):
        self.at(z=d / 2).facade(tile, w, h, floors, bays, glazing, doors, shutters, shop)
        self.at(z=-d / 2, turn=2).facade(tile, w, h, floors, bays, glazing, (0,))
        for side in (-1, 1):
            end = self.at(side * w / 2, turn=side)
            if sides:
                end.facade(tile, d, h, floors, 3, glazing)
            else:
                end.face(tile, [(-d/2, 0, 0), (d/2, 0, 0), (d/2, h, 0), (-d/2, h, 0)])
        self.block(STONE, w + .24, .40, d + .24)
        self.at(y=h - .32 - fascia_drop).block(OAK, w + .38, .29, d + .38)
        self.at(y=h - .08 - fascia_drop).block(ZINC, w + .58, .16, d + .58)

    def gable(self, wall, roof, w, d, rise, lip=.36):
        """Ridge runs along local Z. The folded eaves project beyond the end walls."""
        for side in (0, 2):
            end = self.at(turn=side)
            end.face(wall, [(-w/2, 0, d/2), (w/2, 0, d/2), (0, rise, d/2)],
                     [(0, 0), (1, 0), (.5, 1)])
            run = w / 2 + lip
            reach = d / 2 + lip
            slope = end.at(turn=1)
            edge = .16 - lip * rise / (w/2)
            outer = [(-reach, edge, run), (reach, edge, run), (reach, rise+.16, 0), (-reach, rise+.16, 0)]
            inner = [(x, y - .2, z) for x, y, z in outer]
            slope.face(roof, outer)
            slope.face(OAK, inner[::-1])
            for i in (0, 1, 2):
                slope.face(OAK, [inner[i-1], inner[i], outer[i], outer[i-1]])
        self.at(y=rise + .02).block(roof, .36, .25, d + 2 * lip + .12)

    def chimney(self, height):
        self.block(BRICK, 1.25, height, .85)
        self.at(y=height - .19).block(STONE, 1.49, .25, 1.14)
        for x in (-.33, .33):
            self.at(x, height + .04).taper(CLAY, .40, .40, .54, .29, .29)

    def dormer(self, tile=SLATE):
        self.block(STONE, 1.7, 1.8, 2.9)
        self.at(y=.14, z=1.54).block(CASEMENT, 1.25, 1.50, .22)
        self.at(y=.06, z=1.59).block(ZINC, 1.53, .16, .31)
        self.at(y=1.78).gable(STONE, tile, 1.72, 2.92, .73, .2)

    def brace(self, span, rise):
        """Cut a sloping timber with level ends against the adjacent rails."""
        near = [(-.15, 0, .24), (.15, 0, .24), (span+.15, rise, .24), (span-.15, rise, .24)]
        far = [(x, y, 0) for x, y, z in near]
        self.face(OAK, near)
        for i in (0, 2):
            self.face(OAK, [far[i-1], far[i], near[i], near[i-1]])

    def awning(self, width):
        a = width / 2
        self.face(CANVAS, [(-a, -.62, 1.44), (a, -.62, 1.44), (a, 0, 0), (-a, 0, 0)])
        self.face(CANVAS, [(-a, -.94, 1.44), (a, -.94, 1.44), (a, -.62, 1.44), (-a, -.62, 1.44)])
        for side in (-1, 1):
            self.at(side * (a - .13), -.68, .73).block(ZINC, .10, .10, 1.46)

    def canopy(self, width, depth, rise, roof):
        """Folded edge over a single roof plane, falling towards the yard."""
        a = width / 2
        top = [(-a, 0, depth), (a, 0, depth), (a, rise, 0), (-a, rise, 0)]
        bottom = [(x, y - .14, z) for x, y, z in top]
        self.face(roof, top)
        self.face(OAK, bottom[::-1])
        for i in range(4):
            self.face(OAK, [bottom[i-1], bottom[i], top[i], top[i-1]])

    def post(self, height):
        self.block(STONE, .39, .29, .39)
        self.at(y=.24).block(OAK, .24, height - .24, .24)
        for y in (.31, height - .37):
            self.at(y=y).block(ZINC, .27, .1, .27)
            self.at(0, y + .019, .14).block(STONE, .052, .052, .025)

    def barrel(self):
        """Faceted oak staves and three iron hoops around the rain butt."""
        profile = [(0, .39), (.08, .4), (.17, .413), (.58, .45), (.67, .45),
                   (1.01, .413), (1.1, .40), (1.14, .39), (1.14, .35), (.98, .35)]
        for k in range(12):
            for i, (lo, hi) in enumerate(zip(profile, profile[1:])):
                tile = ZINC if i in (1, 3, 5) else OAK
                self.face(tile, [(r * sin(tau*j/12), h, r * cos(tau*j/12))
                                 for j, (h, r) in ((k, lo), (k+1, lo), (k+1, hi), (k, hi))])

    def logpile(self):
        """End-grain on individual split logs retained by a pair of upright stakes."""
        for x in (-1.31, 1.31):
            self.at(x, 0, .11).block(OAK, .13, 1.52, 1.12)
        self.block(OAK, 2.58, .12, 1.08)
        for row in range(6):
            for i in range(10 - row % 2 - max(0, row - 3)):
                x = (i - 4.5 + (row % 2 + max(0, row - 3)) / 2) * .24
                y = .24 + row * .205
                end = .55 + .08 * sin(i * 1.72 + row * 5)
                section = [(x + .118 * cos(tau*j/6), y + .118 * sin(tau*j/6)) for j in range(6)]
                front = [(u, v, end) for u, v in section]
                back = [(u, v, -.5) for u, v in section]
                grain = [(.5 + (u-x)*2, .5 + (v-y)*2) for u, v in section]
                self.face(OCHRE if i % 4 else BLUSH, front, grain)
                for j in range(6):
                    self.face(OAK, [back[j-1], back[j], front[j], front[j-1]])


def cottage(site):
    house = site.at(-3.64, 0, -1.54)
    house.house(OCHRE, 12.12, 8.0, 5.91, 2, 3, (1,), fascia_drop=.19)
    house.at(y=5.91, turn=1).gable(OCHRE, CLAY, 8, 12.12, 2.92, .45)
    house.at(-2.05, 6.74, 1.82).dormer(SLATE)
    house.at(4.75, 7.1, .86).chimney(2.3)
    house.at(4.75, 8.82, .86).block(ZINC, 1.31, .16, .94)
    for orientation in (0, 2):
        wall = house.at(z=4 if orientation == 0 else -4, turn=orientation)
        for x in (-5.77, 5.77):
            wall.at(x, 0, .16).block(ZINC, .13, 5.68, .15)
            for y in (.72, 2.84, 5.17):
                wall.at(x, y, .14).block(COPPER, .21, .085, .23)
        wall.at(y=5.59, z=.39).block(ZINC, 12.86, .14, .25)
        for x in (-4.04, 0, 4.04):
            for level in (.74, 3.69):
                if level < 1 and x == (0 if orientation == 0 else -4.04):
                    continue
                wall.at(x, level-.12, .11).block(STONE, 1.89, .14, .36)
                for sign in (-1, 1):
                    shutter = wall.at(x + sign*1.18, level, .071)
                    if x == 4.04 and level > 3 and sign == 1:
                        for j, length in enumerate((1.21, .92, 1.54)):
                            shutter.at((j-1)*.21, 1.72-length).block(SHUTTER, .198, length, .15)
                        shutter.at(y=1.49, z=.10).block(ZINC, .69, .08, .085)
                    else:
                        shutter.block(SHUTTER, .65, 1.71, .15)
    for side in (-1, 1):
        gable = house.at(side * 6.06, 5.91, 0, turn=side)
        gable.at(y=.41, z=.09).block(SHUTTER, 1.15, 1.26, .22)
        gable.at(y=.21, z=.11).block(STONE, 1.47, .20, .38)
        for x in (-2.77, 2.77):
            gable.at(x).brace(-x*.71, 1.23)
    # An oak-framed stoop, worn steps and a rain barrel at the downpipe.
    porch = house.at(z=4)
    for i in range(3):
        porch.at(y=.13*i, z=.62 - .09*i).block(STONE, 2.45-.12*i, .14, 1.24-.18*i)
    porch.at(y=2.47, z=-.06).canopy(3.52, 2.05, .76, SLATE)
    porch.at(y=2.14, z=1.66).block(OAK, 3.34, .31, .23)
    for direction in (-1, 1):
        porch.at(direction*1.38, 0, 1.66).post(2.28)
        porch.at(direction*1.38, 1.57, 1.54).brace(-direction*.6, .62)
    porch.at(-5.75, 0, .67).barrel()
    # The wood store roof fits under the eaves of the separate shuttered dairy.
    store = site.at(4.055, 0, -.14)
    store.at(y=2.4).canopy(3.27, 3.58, .57, SLATE)
    store.at(0, 0, .08).block(OAK, 3.21, 2.85, .17)
    store.at(z=.67).logpile()
    store.at(0, 2.04, 3.24).block(OAK, 3.26, .28, .29)
    for x in (-1.4, 1.4):
        store.at(x, 0, 3.24).post(2.12)
        store.at(x, 1.37, 3.12).brace(-x*.39, .71)
    dairy = site.at(8.06, 0, -1.13)
    dairy.house(BLUSH, 4.74, 7.11, 3.27, 1, 2, (0,), shutters=True, sides=False, fascia_drop=.18)
    dairy.at(y=3.27).gable(BLUSH, SLATE, 4.74, 7.11, 1.79)
    dairy.at(y=3.45, z=3.64).block(OAK, .87, .74, .25)
    for y in (3.52, 3.72, 3.92, 4.12):
        dairy.at(y=y, z=3.79).block(ZINC, .78, .093, .12)
    # Low garden wall either side of an entrance gap.
    for x, length in ((-8.03, 5.37), (4.46, 12.05)):
        wall = site.at(x, 0, 6.33)
        wall.block(STONE, length, .64, .39)
        wall.at(y=.64).block(SLATE, length, .12, .51)
        for side in (-1, 1):
            pier = wall.at(side * (length / 2 - .25))
            pier.block(BRICK, .55, 1.11, .56)
            pier.at(y=1.11).taper(STONE, .72, .72, .18, .45, .45)


def cart_wheel(hub):
    """Dished timber spokes and an iron tyre around a through axle."""
    hub.block(OAK, .25, .22, .37)
    hub.at(0, .02, .21).block(ZINC, .17, .17, .13)
    for k in range(16):
        a, b = tau*k/16, tau*(k+1)/16
        def rim(angle, radius, z):
            return (radius * cos(angle), .1 + radius * sin(angle), z)
        for z0, z1, r0, r1, tile in [(.095, .095, .52, .61, OAK),
                                     (.095, .095, .61, .65, ZINC),
                                     (.095, -.095, .65, .65, ZINC),
                                     (-.095, .095, .52, .52, OAK),
                                     (-.095, -.095, .65, .52, OAK)]:
            hub.face(tile, [rim(a, r0, z0), rim(a, r1, z1), rim(b, r1, z1), rim(b, r0, z0)])
        if k % 2 == 0:
            for z in (.05, -.05):
                points = [rim(a - .28, .09, z), rim(a - .067, .54, z),
                          rim(a + .067, .54, z), rim(a + .28, .09, z)]
                hub.face(OAK, points if z > 0 else points[::-1])


def shed(site):
    # Two unequal bays, open at the front, with gaps between the shiplap boards.
    site.at(y=3.27, turn=1).gable(OAK, SLATE, 6.42, 8.98, 1.94, .41)
    for side in (-1, 1):
        end = site.at(4.35*side, turn=side)
        for i in range(22):
            h = 3.14 + .06 * sin(i * 5.1)
            end.at((i-10.5)*.29, 3.21-h, -.08).block(OAK, .274, h, .13)
        for y in (.53, 2.69, 3.14):
            end.at(y=y, z=.07).block(OAK, 6.54, .20, .20)
        end.at(-3.06, .53, .04).brace(6.12, 2.2)
        end.at(0, 3.28, .18).block(OAK, .23, 1.84, .23)
        for x in (-2.52, 2.52):
            end.at(x, 3.27, .15).brace(-x, 1.21)
    for i in range(30):
        if i not in (4, 17):
            site.at((i - 14.5)*.29, .05, -3.12).block(OAK, .275, 3.12, .17)
    for z in (-3.08, 3.08):
        site.at(0, 3.01, z).block(OAK, 9.12, .32, .31)
        for x in (-4.27, -.48, 4.27):
            site.at(x, 0, z).post(3.15)
            for side in (-1, 1):
                if abs(x + side) < 4.27:
                    site.at(x, 2.14, z-.12).brace(side*.95, .94)
    site.at(-2.46, 0, 1.71).logpile()
    site.at(-2.5, 0, -.55).barrel()
    # Old delivery cart parked across the wide bay.
    cart = site.at(1.63, 0, 1.26)
    cart.at(0, .59).block(ZINC, .24, .15, 2.16)
    cart.at(y=.79).block(OAK, 2.3, .23, 1.49)
    for side in (-1, 1):
        cart_wheel(cart.at(0, .55, .91*side, turn=0 if side == 1 else 2))
        cart.at(1.30, .84, side*.47).block(OAK, 2.49, .13, .15)
        for y in (1, 1.29, 1.58):
            cart.at(0, y, .66*side).block(OAK, 2.26, .25, .13)
            cart.at(side*1.05, y, 0).block(OAK, .13, .25, 1.17)
        for x in (-1.02, 1.02):
            cart.at(x, .86, .74*side).block(ZINC, .13, 1.07, .11)


def market(site):
    for i, (x, wall, height) in enumerate(((-5.67, BLUSH, 10.0), (5.67, LIME, 9.35))):
        unit = site.at(x, z=-i * .25)
        unit.house(wall, 11.34, 10.6, height, 3, 3, (1,), shop=True)
        unit.at(y=height / 3).block(STONE, 11.42, .26, 10.94)
        for side in (-1, 1):
            unit.at(side * 3.78, height / 3 - .14, 5.30).awning(3.48)
        unit.at(y=height, turn=1).gable(wall, CLAY, 10.6, 11.34, 3.94)
        unit.at(-3.6, height + 1.02, 2.95).dormer(CLAY)
        unit.at(3.5, height + 1.02, 2.95).dormer(CLAY)
        unit.at(-3.7, height + 2.4, -.88).chimney(2.6)


def gables(site):
    for i, (wall, roof, floors, height, rise) in enumerate((
            (OCHRE, SLATE, 2, 7.0, 4.3), (LIME, CLAY, 3, 9.6, 4.9), (BLUSH, SLATE, 2, 7.5, 4.5))):
        unit = site.at((i - 1) * 7.58, z=(.28, -.28, .72)[i])
        unit.house(wall, 7.58, 10.9, height, floors, 2, (i % 2,), shutters=True, sides=i != 1)
        unit.at(y=height).gable(wall, roof, 7.58, 10.9, rise, .25)
        unit.at(.65, height + 1.8, -3.4 + i * 1.25).chimney(rise - .8)
        for side in (-1, 1):
            face = unit.at(z=side * 5.45, turn=0 if side == 1 else 2)
            face.at(0, height + .55, .18).block(SHUTTER, 1.18, 1.64, .39)
            face.at(0, height + 2.46, .075).block(OAK, 3.04, .18, .18)
            for direction in (-1, 1):
                face.at(2.74 * direction, height).brace(-direction * 1.68, 2.46)
            face.at(0, height + 2.60, .09).block(OAK, .21, rise - 2.6, .18)
            for x in (-3.65, 0, 3.65):
                face.at(x, 0, .10).block(OAK, .21, height, .22)
            for n in range(1, floors):
                face.at(0, height * n / floors, .14).block(OAK, 7.57, .24, .19)


def inn(site):
    site.house(LIME, 22.6, 11.0, 10.6, 3, 6, (2, 3), shutters=True)
    for y in (3.52, 7.05):
        site.at(y=y).block(STONE, 22.92, .24, 11.35)
    site.at(y=10.6).taper(SLATE, 23.4, 11.78, 3.58, 20.8, 9.2)
    site.at(y=14.18).taper(ZINC, 20.94, 9.34, 1.18, 13.5, .36)
    for side in (0, 2):
        face = site.at(turn=side)
        for x in (-7.65, -2.55, 2.55, 7.65):
            face.at(x, 11.09, 4.46).dormer()
        face.at(0, 3.7, 5.52).awning(7.65)
        face.at(7.4, 13.68, -2.5).chimney(2.58)


def weavers(site):
    for side, wall in ((-1, OCHRE), (1, LIME)):
        cottage = site.at(side * 6.2, z=side * .45)
        cottage.house(wall, 10.5, 9.25, 6.5, 2, 3, (1,), shutters=True)
        cottage.at(y=6.5, turn=1).gable(wall, CLAY if side == 1 else SLATE, 9.25, 10.5, 3.72)
        cottage.at(3.8, 8.0, -.87).chimney(3.05)
        for orientation in (0, 2):
            front = cottage.at(turn=orientation)
            front.at(0, 3.24, 4.75).block(OAK, 10.57, .29, .29)
            for x in (-5.11, -1.75, 1.75, 5.11):
                front.at(x, 0, 4.69).block(OAK, .18, 6.37, .21)
            for direction in (-1, 1):
                for x in (-3.46, 0, 3.46):
                    front.at(x, 3.49, 4.625).brace(direction * 1.56, .56)
    # Covered cart passage with a shuttered storage loft bridging the two homes.
    site.at(0, 3.65).block(OAK, 2.1, 1.74, 6.42)
    site.at(0, 3.82, 3.27).block(SHUTTER, 1.26, 1.37, .19)
    site.at(y=5.39).gable(OAK, CLAY, 2.1, 6.42, 1.14)


def mill(site):
    site.house(BRICK, 22.8, 11.4, 15.8, 4, 6, (0, 1), glazing=FACTORY)
    for orientation in (0, 2):
        front = site.at(turn=orientation)
        for i in range(7):
            front.at((i - 3) * 3.74, 0, 5.8).block(BRICK, .48, 15.75, .42)
        for y in (.68, 15.18):
            front.at(0, y, 5.87).block(STONE, 23, .32, .56)
    site.at(y=15.8, turn=1).gable(BRICK, ZINC, 11.4, 22.8, 2.47)
    for x in (-7.18, -3.1, .98):
        site.at(x, 17.18).block(FACTORY, 4.0, 2.06, 4.37)
    for x in (-5.14, -1.06):
        site.at(x, 17.18).block(ZINC, .21, 2.06, 4.5)
    site.at(-3.1, 19.24, turn=1).gable(ZINC, COPPER, 4.37, 12.29, 1.02)
    hoist = site.at(7.6, 15.8)
    hoist.house(BRICK, 6.4, 6.5, 6.3, 1, 2, (), glazing=FACTORY)
    hoist.at(y=6.3).taper(COPPER, 7.2, 7.2, 1.9, 4.5, 2.9)


def hall(site):
    site.house(LIME, 22.7, 11.4, 11.4, 3, 7, (3,))
    for orientation in (0, 2):
        front = site.at(z=5.7 if orientation == 0 else -5.7, turn=orientation)
        for x in (-11.07, -5.05, -1.58, 1.58, 5.05, 11.07):
            front.at(x, 0, .12).block(STONE, .52, 11.22, .33)
            front.at(x, 10.64, .24).block(LIME, .82, .44, .54)
        for i in range(3):
            front.at(0, .14 * i, .64 - .10 * i).block(STONE, 4.4 - .3 * i, .16, 1.27 - .2 * i)
        for x in (-9, -5.97, 5.97, 9):
            front.at(x, 12.36, -2.12).dormer()
    site.at(y=11.4).taper(SLATE, 23.5, 12.1, 4.88, 15.9, .45)
    tower = site.at(y=12.0, z=1.48)
    tower.block(OCHRE, 5.78, 8.6, 5.78)
    for y in (15.99, 20.41):
        site.at(y=y, z=1.48).block(STONE, 6.49, .48, 6.49)
    for orientation in range(4):
        face = tower.at(turn=orientation)
        face.at(0, 4.69, 2.97).block(OCULUS, 3.48, 3.48, .28)
        for x in (-2.64, 2.64):
            face.at(x, 0, 3.02).block(LIME, .42, 8.68, .3)
    tower.at(y=8.7).taper(COPPER, 6.91, 6.91, 1.63, 3.74, 3.74)
    tower.at(y=10.33).block(ZINC, 3.46, 2.04, 3.46)
    for x in (-1.74, 1.74):
        for z in (-1.74, 1.74):
            tower.at(x, 10.2, z).block(COPPER, .33, 2.31, .33)
    # Lathed copper lantern and finial.
    profile = [(12.37, 2.96), (12.72, 2.56), (13.50, 2.38), (14.20, 1.93),
               (14.85, .69), (15.53, .20), (16.56, .09)]
    for i in range(12):
        for lower, upper in zip(profile, profile[1:]):
            tower.face(COPPER, [(r * sin(tau*k/12), y, r * cos(tau*k/12))
                                for k, (y, r) in ((i, lower), (i+1, lower), (i+1, upper), (i, upper))])


def main():
    bpy.ops.wm.read_factory_settings(use_empty=True)
    material = make_atlas()
    for i, build in enumerate((market, gables, inn, weavers, mill, hall, cottage, shed)):
        building = Building()
        build(Frame(building))
        obj = building.object("town_" + build.__name__, material)
        bpy.ops.object.select_all(action="DESELECT")
        obj.select_set(True)
        bpy.context.view_layer.objects.active = obj
        bpy.context.view_layer.update()
        assert obj.dimensions.x <= 24 and obj.dimensions.y <= 14
        path = MODELS / (obj.name + ".glb")
        bpy.ops.export_scene.gltf(filepath=str(path), export_format="GLB", use_selection=True,
                                  export_yup=True, export_animations=False)
        share_glb_textures(path)
        print(obj.name, tuple(round(n, 2) for n in obj.dimensions), len(obj.data.loop_triangles), "triangles")
        obj.location = ((i % 3 - 1) * 33, (i // 3 - .5) * 28, 0)
    bpy.ops.file.pack_all()
    bpy.context.preferences.filepaths.save_version = 0
    bpy.ops.wm.save_as_mainfile(filepath=str(SOURCE / "town.blend"), compress=True, relative_remap=True)


if __name__ == "__main__":
    main()
