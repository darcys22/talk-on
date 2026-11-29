# /// script
# requires-python = ">=3.13"
# dependencies = ["bpy==5.3.0", "numpy>=2.3", "pillow>=12"]
# ///
"""Author TALK-ON's original textured equipment and export Godot-ready GLBs.

Run `uv run tools/build_assets.py`. Blender is the authoring runtime: bevels,
curves, profile lofts, UV atlases and normals are applied before glTF export.
The editable collection gallery is saved in art_source/talk_on_workshop.blend.
Godot does not need Blender or Python to play the committed game assets.
"""

from __future__ import annotations

import json
import math
import random
import re
import struct
import sys
from pathlib import Path

import bpy
import bmesh
import numpy as np
from mathutils import Vector
from PIL import Image, ImageDraw, ImageFilter, ImageFont

ROOT = Path(__file__).resolve().parents[1]
MODELS = ROOT / "assets/models"
TEXTURES = ROOT / "assets/textures"
SOURCE = ROOT / "art_source"
RNG = random.Random(1929)
SIZE = 1024
TILE = SIZE // 4
OLIVE, IRON, BRASS, RED, WOOD, PAPER, CONCRETE, BAKELITE = range(8)
LEATHER, STEEL, BLUE, RUBBER, CREAM, RUST, FLOOR, CANVAS = range(8, 16)
PALETTE = [
    (59, 75, 62), (29, 34, 33), (151, 112, 52), (123, 39, 24),
    (91, 53, 29), (220, 211, 181), (112, 112, 99), (24, 23, 20),
    (84, 39, 24), (132, 138, 129), (53, 88, 91), (22, 25, 22),
    (204, 195, 158), (105, 58, 33), (65, 70, 62), (108, 107, 74),
]
ROOTS: list[bpy.types.Object] = []
SHARED_IMAGES: dict[str, bytes] = {}


def font(size: int, bold: bool = False):
    base = Path("/System/Library/Fonts/Supplemental")
    candidates = [base / ("Courier New Bold.ttf" if bold else "Courier New.ttf"),
                  Path("/usr/share/fonts/truetype/dejavu/DejaVuSansMono.ttf")]
    for candidate in candidates:
        if candidate.exists():
            return ImageFont.truetype(str(candidate), size)
    return ImageFont.load_default(size=size)


def make_textures() -> None:
    """Original paint/wood/concrete maps, with aligned roughness and grain."""
    rng = np.random.default_rng(29)
    albedo = np.zeros((SIZE, SIZE, 3), dtype=np.uint8)
    rough = np.zeros((SIZE, SIZE, 3), dtype=np.uint8)
    height = np.zeros((SIZE, SIZE), dtype=np.float32)
    for index, color in enumerate(PALETTE):
        y, x = (index // 4) * TILE, (index % 4) * TILE
        cloud = Image.fromarray(rng.integers(0, 255, (TILE, TILE), dtype=np.uint8)).filter(ImageFilter.GaussianBlur(9))
        coarse = (np.asarray(cloud).astype(float) - 127) / 32
        fine = rng.normal(0, 1.8, (TILE, TILE))
        yy, xx = np.mgrid[0:TILE, 0:TILE]
        grain = np.sin(xx * 0.11 + np.sin(yy * 0.027) * 3) * 5 if index == WOOD else 0
        noise = coarse * 7 + fine + grain
        tile = np.clip(np.asarray(color)[None, None, :] + noise[..., None], 0, 255).astype(np.uint8)
        image = Image.fromarray(tile)
        draw = ImageDraw.Draw(image)
        # Fine scuffs and chipped paint are baked, rather than arbitrary shiny color.
        for _ in range(130 if index in (OLIVE, IRON, RED, FLOOR) else 35):
            sx, sy = RNG.randrange(TILE), RNG.randrange(TILE)
            length = RNG.randrange(1, 16)
            tone = tuple(max(0, int(c * RNG.uniform(0.55, 0.9))) for c in color)
            draw.line((sx, sy, sx + length, sy + RNG.randrange(-2, 3)), fill=tone, width=1)
        if index == FLOOR:
            for row in range(0, TILE, 24):
                for col in range(0, TILE, 24):
                    draw.line((col, row, col + 7, row + 7), fill=(86, 90, 78), width=2)
        albedo[y:y + TILE, x:x + TILE] = np.asarray(image)
        metal = 215 if index in (BRASS, STEEL) else 50 if index in (OLIVE, IRON, RED, FLOOR) else 0
        roughness = 100 if index in (BRASS, STEEL, BAKELITE) else 175
        rough[y:y + TILE, x:x + TILE, 0] = 255
        rough[y:y + TILE, x:x + TILE, 1] = np.clip(roughness + noise * 2, 50, 240)
        rough[y:y + TILE, x:x + TILE, 2] = metal
        height[y:y + TILE, x:x + TILE] = noise * (0.6 if index in (PAPER, CREAM) else 1.2)
    dx = np.gradient(height, axis=1)
    dy = np.gradient(height, axis=0)
    normal = np.stack((-dx * 0.008, dy * 0.008, np.ones_like(dx)), axis=-1)
    normal /= np.linalg.norm(normal, axis=-1, keepdims=True)
    Image.fromarray(albedo).save(TEXTURES / "workshop_albedo.png", optimize=True)
    Image.fromarray(rough).save(TEXTURES / "workshop_orm.png", optimize=True)
    Image.fromarray(np.clip((normal * 0.5 + 0.5) * 255, 0, 255).astype(np.uint8)).save(TEXTURES / "workshop_normal.png", optimize=True)

    instrument_face_image().save(TEXTURES / "instrument_faces.png", optimize=True)

    card = Image.new("RGB", (512, 512), (24, 33, 27))
    card_ink = ImageDraw.Draw(card)
    for degree in range(0, 360, 2):
        angle = math.radians(degree - 90)
        inner = 222 if degree % 10 == 0 else 234
        card_ink.line((256 + math.cos(angle) * inner, 256 + math.sin(angle) * inner,
                       256 + math.cos(angle) * 246, 256 + math.sin(angle) * 246),
                      fill=(221, 212, 174), width=3 if degree % 10 == 0 else 1)
    for degree in range(0, 360, 10):
        major = degree % 30 == 0
        radius = 183 if major else 211
        angle = math.radians(degree - 90)
        lettering = Image.new("RGBA", (112, 52), (0, 0, 0, 0))
        ink = ImageDraw.Draw(lettering)
        ink.text((56, 26), f"{degree:03d}" if major else str(degree),
                 font=font(30 if major else 15, major), anchor="mm",
                 fill=(224, 215, 178) if degree else (223, 91, 51))
        lettering = lettering.rotate(-degree, expand=True, resample=Image.Resampling.BICUBIC)
        x, y = 256 + math.cos(angle) * radius, 256 + math.sin(angle) * radius
        card.paste(lettering, (round(x - lettering.width / 2), round(y - lettering.height / 2)), lettering)
    for letter, degree in (("N", 0), ("E", 90), ("S", 180), ("W", 270)):
        angle = math.radians(degree - 90)
        card_ink.text((256 + math.cos(angle) * 132, 256 + math.sin(angle) * 132), letter,
                      font=font(44, True), anchor="mm",
                      fill=(223, 91, 51) if degree == 0 else (224, 215, 178))
    card.save(TEXTURES / "compass_card.png", optimize=True)

    chart = Image.new("RGB", (1536, 1024), (188, 178, 140))
    d = ImageDraw.Draw(chart)
    for y in range(1024):
        tone = 182 + int(5 * math.sin(y * 0.019))
        d.line((0, y, 1536, y), fill=(tone + 6, tone, tone - 36))
    for contour in range(17):
        points = [(x, int(70 + contour * 55 + 28 * math.sin(x / 120 + contour * 0.7) + 15 * math.sin(x / 37))) for x in range(0, 1537, 8)]
        d.line(points, fill=(159, 151, 111), width=2)
    for x in range(55, 1536, 92):
        d.line((x, 70, x, 960), fill=(129, 119, 88), width=1)
    for y in range(70, 961, 85):
        d.line((55, y, 1480, y), fill=(129, 119, 88), width=1)
    d.line((55, 475, 1480, 475), fill=(79, 112, 112), width=14)
    d.line((765, 930, 765, 85), fill=(114, 95, 65), width=6)
    d.line((55, 620, 1480, 620), fill=(114, 95, 65), width=6)
    for label, x, y in [("ST. AGNES", 475, 340), ("EAST FARM", 1240, 470), ("MILL WOOD", 1080, 690), ("RED BARN", 910, 530), ("TOWER 09", 765, 930)]:
        d.rectangle((x - 5, y - 5, x + 5, y + 5), fill=(70, 65, 44))
        d.text((x + 14, y - 7), label, font=font(18, True), fill=(68, 64, 43))
    d.text((65, 25), "TOWER 09 / RIVER SECTOR / SHEET 4-B", font=font(24, True), fill=(70, 62, 43))
    d.text((1450, 40), "N", font=font(28, True), fill=(88, 48, 35), anchor="mm")
    d.line((1450, 66, 1450, 120), fill=(88, 48, 35), width=3)
    chart.save(TEXTURES / "sector_chart.png", optimize=True)


def draw_weather_face(draw, ox: int, oy: int, direction: bool) -> None:
    """The engraved scales match Tower's exact needle angle functions."""
    ink = (34, 38, 30)
    if direction:
        for degree in range(0, 360, 5):
            angle = math.radians(degree - 90)
            inner = 91 if degree % 30 == 0 else 99
            draw.line((ox + 128 + math.cos(angle) * inner, oy + 128 + math.sin(angle) * inner,
                       ox + 128 + math.cos(angle) * 108, oy + 128 + math.sin(angle) * 108),
                      fill=ink, width=3 if degree % 30 == 0 else 1)
        for degree in range(0, 360, 30):
            angle = math.radians(degree - 90)
            draw.text((ox + 128 + math.cos(angle) * 80, oy + 128 + math.sin(angle) * 80), str(degree),
                      font=font(13, True), fill=ink, anchor="mm")
        for letter, dx, dy in (("N", 0, -51), ("E", 51, 0), ("S", 0, 51), ("W", -51, 0)):
            draw.text((ox + 128 + dx, oy + 128 + dy), letter, font=font(21, True), fill=ink, anchor="mm")
        draw.text((ox + 128, oy + 127), "WIND", font=font(13, True), fill=ink, anchor="mm")
        draw.text((ox + 128, oy + 147), "FROM", font=font(11), fill=ink, anchor="mm")
    else:
        # Needle is115-speed*11.5 degrees about+Z, hence155+speed*11.5 on the image.
        for step in range(41):
            speed = step * 0.5
            angle = math.radians(155 + speed * 11.5)
            inner = 83 if step % 10 == 0 else 91 if step % 2 == 0 else 99
            draw.line((ox + 128 + math.cos(angle) * inner, oy + 128 + math.sin(angle) * inner,
                       ox + 128 + math.cos(angle) * 108, oy + 128 + math.sin(angle) * 108),
                      fill=ink, width=3 if step % 10 == 0 else 1)
        for speed in (0, 5, 10, 15, 20):
            angle = math.radians(155 + speed * 11.5)
            draw.text((ox + 128 + math.cos(angle) * 68, oy + 128 + math.sin(angle) * 68), str(speed),
                      font=font(18, True), fill=ink, anchor="mm")
        draw.text((ox + 128, oy + 185), "WIND SPEED", font=font(16, True), fill=ink, anchor="mm")
        draw.text((ox + 128, oy + 208), "m/s", font=font(16), fill=ink, anchor="mm")


def instrument_face_image() -> Image.Image:
    faces = Image.new("RGB", (1024, 1024), (182, 173, 135))
    face = ImageDraw.Draw(faces)
    names = ["SIGNAL", "VALVES", "DIRECTION", "WIND", "PRESSURE", "VOLTAGE", "TUNING", "RESERVE"]
    for i, title in enumerate(names):
        ox, oy = (i % 4) * 256, (i // 4) * 256
        face.ellipse((ox + 7, oy + 7, ox + 249, oy + 249), fill=(197, 187, 145), outline=(75, 66, 46), width=4)
        if i in (2, 3):
            draw_weather_face(face, ox, oy, i == 2)
            continue
        for tick in range(61):
            a = math.radians(140 + tick * 4.7)
            r0 = 91 if tick % 5 else 84
            face.line((ox + 128 + math.cos(a) * r0, oy + 128 + math.sin(a) * r0,
                       ox + 128 + math.cos(a) * 105, oy + 128 + math.sin(a) * 105), fill=(34, 38, 30), width=2 if tick % 5 else 3)
        for tick in range(0, 61, 10):
            a = math.radians(140 + tick * 4.7)
            face.text((ox + 128 + math.cos(a) * 70, oy + 128 + math.sin(a) * 70), str(tick * 2), font=font(16), fill=(42, 43, 34), anchor="mm")
        face.text((ox + 128, oy + 166), title, font=font(19, True), fill=(45, 43, 33), anchor="mm")
        face.text((ox + 128, oy + 188), "TOWER NINE", font=font(11), fill=(80, 73, 51), anchor="mm")
    # Compass card: no digital degree readout. Read the engraved rose and needle.
    ox, oy = 0, 512
    face.rectangle((ox, oy, ox + 255, oy + 255), fill=(26, 34, 28))
    for tick in range(72):
        a = math.radians(tick * 5 - 90)
        r0 = 106 if tick % 2 else 99
        face.line((128 + math.cos(a) * r0, oy + 128 + math.sin(a) * r0,
                   128 + math.cos(a) * 116, oy + 128 + math.sin(a) * 116), fill=(204, 194, 147), width=1 if tick % 2 else 2)
    for letter, px, py in [("N", 128, 551), ("E", 218, 640), ("S", 128, 729), ("W", 38, 640)]:
        face.text((px, py), letter, font=font(29, True), anchor="mm", fill=(210, 81, 47) if letter == "N" else (213, 202, 160))
    return faces


def refresh_instrument_art() -> None:
    """Update the shared dial PNG and editable packed source without mesh export."""
    path = TEXTURES / "instrument_faces.png"
    temporary = TEXTURES / ".instrument_faces.updated.png"
    instrument_face_image().save(temporary, optimize=True)
    temporary.replace(path)
    source = SOURCE / "talk_on_workshop.blend"
    if source.exists():
        bpy.ops.wm.open_mainfile(filepath=str(source))
        previous = [image for image in bpy.data.images if Path(image.filepath).name == path.name]
        replacement = bpy.data.images.load(str(path), check_existing=False)
        for image in previous:
            image.user_remap(replacement)
            bpy.data.images.remove(image)
        replacement.name = "instrument_faces"
        replacement.pack()
        bpy.context.preferences.filepaths.save_version = 0
        bpy.ops.wm.save_as_mainfile(filepath=str(source), compress=True)
    print("WIND INSTRUMENT ART UPDATED / GLBs unchanged")


def image_material(name: str, filename: str, roughness: float = 0.65, emission: float = 0) -> bpy.types.Material:
    mat = bpy.data.materials.new(name)
    mat.use_nodes = True
    nodes = mat.node_tree.nodes
    bsdf = nodes.get("Principled BSDF")
    tex = nodes.new("ShaderNodeTexImage")
    tex.image = bpy.data.images.load(str(TEXTURES / filename), check_existing=True)
    mat.node_tree.links.new(tex.outputs["Color"], bsdf.inputs["Base Color"])
    bsdf.inputs["Roughness"].default_value = roughness
    if emission:
        mat.node_tree.links.new(tex.outputs["Color"], bsdf.inputs["Emission Color"])
        bsdf.inputs["Emission Strength"].default_value = emission
    return mat


def make_materials() -> None:
    global ATLAS, FACES, CHART, COMPASS, GLASS, GLOW, TEMP
    ATLAS = image_material("Aged workshop / enamel, brass, timber", "workshop_albedo.png")
    nodes, links = ATLAS.node_tree.nodes, ATLAS.node_tree.links
    bsdf = nodes.get("Principled BSDF")
    orm = nodes.new("ShaderNodeTexImage")
    orm.image = bpy.data.images.load(str(TEXTURES / "workshop_orm.png"), check_existing=True)
    orm.image.colorspace_settings.name = "Non-Color"
    separate = nodes.new("ShaderNodeSeparateColor")
    links.new(orm.outputs["Color"], separate.inputs["Color"])
    links.new(separate.outputs["Green"], bsdf.inputs["Roughness"])
    links.new(separate.outputs["Blue"], bsdf.inputs["Metallic"])
    tex = nodes.new("ShaderNodeTexImage")
    tex.image = bpy.data.images.load(str(TEXTURES / "workshop_normal.png"), check_existing=True)
    tex.image.colorspace_settings.name = "Non-Color"
    normal = nodes.new("ShaderNodeNormalMap")
    normal.inputs["Strength"].default_value = 0.32
    links.new(tex.outputs["Color"], normal.inputs["Color"])
    links.new(normal.outputs["Normal"], bsdf.inputs["Normal"])
    FACES = image_material("Printed instrument vellum", "instrument_faces.png", 0.55, 0.1)
    COMPASS = image_material("Engraved floating compass card", "compass_card.png", 0.55, 0.1)
    CHART = image_material("Printed linen-backed sector chart", "sector_chart.png", 0.92)
    GLASS = bpy.data.materials.new("Old polished glass")
    GLASS.use_nodes = True
    glass = GLASS.node_tree.nodes.get("Principled BSDF")
    glass.inputs["Base Color"].default_value = (0.13, 0.24, 0.22, 0.12)
    glass.inputs["Alpha"].default_value = 0.12
    glass.inputs["Roughness"].default_value = 0.12
    GLASS.surface_render_method = "DITHERED"
    GLOW = bpy.data.materials.new("Amber lamp glass")
    GLOW.use_nodes = True
    glow = GLOW.node_tree.nodes.get("Principled BSDF")
    glow.inputs["Base Color"].default_value = (0.93, 0.55, 0.12, 1)
    glow.inputs["Emission Color"].default_value = (0.93, 0.55, 0.12, 1)
    glow.inputs["Emission Strength"].default_value = 2
    TEMP = [bpy.data.materials.new("palette%d" % i) for i in range(16)]


def p(v) -> Vector:
    return Vector((v[0], -v[2], v[1]))


def group(name: str, parent=None, at=(0, 0, 0), dynamic=False):
    obj = bpy.data.objects.new(name, None)
    bpy.context.collection.objects.link(obj)
    obj.location = p(at)
    obj.parent = parent
    obj["dynamic_part"] = dynamic
    return obj


def finish(obj, parent, palette: int, bevel=0.0, smooth=False):
    obj.parent = parent
    obj["atlas_palette"] = palette
    for material in TEMP:
        obj.data.materials.append(material)
    for poly in obj.data.polygons:
        poly.material_index = palette
        poly.use_smooth = smooth
    if bevel:
        mod = obj.modifiers.new("Machined radiused edges", "BEVEL")
        mod.width = bevel
        mod.segments = 3
        mod.material = STEEL if palette in (OLIVE, RED, IRON) else palette
    return obj


def box(parent, name, size, at, palette=OLIVE, bevel=0.008, rotation=(0, 0, 0)):
    bpy.ops.mesh.primitive_cube_add(size=1, location=p(at))
    obj = bpy.context.object
    obj.name = name
    obj.dimensions = (size[0], size[2], size[1])
    bpy.ops.object.transform_apply(location=False, rotation=False, scale=True)
    # Authoring rotations are expressed around the Godot axes.
    obj.rotation_euler = (rotation[0], -rotation[2], rotation[1])
    return finish(obj, parent, palette, min(bevel, min(size) * 0.22))


def rod(parent, name, a, b, radius, palette=IRON, vertices=20, taper=None):
    aa, bb = p(a), p(b)
    bpy.ops.mesh.primitive_cone_add(vertices=vertices, radius1=radius, radius2=radius if taper is None else taper, depth=(bb - aa).length, location=(aa + bb) / 2)
    obj = bpy.context.object
    obj.name = name
    obj.rotation_mode = "QUATERNION"
    obj.rotation_quaternion = (bb - aa).to_track_quat("Z", "Y")
    return finish(obj, parent, palette, min(radius * 0.08, 0.015), True)


def ball(parent, name, at, scale, palette=IRON, segments=20):
    bpy.ops.mesh.primitive_uv_sphere_add(segments=segments, ring_count=12, radius=1, location=p(at))
    obj = bpy.context.object
    obj.name = name
    obj.scale = (scale[0], scale[2], scale[1])
    bpy.ops.object.transform_apply(location=False, rotation=False, scale=True)
    return finish(obj, parent, palette, 0, True)


def torus(parent, name, at, radius, tube, palette=BRASS, axis="z"):
    bpy.ops.mesh.primitive_torus_add(major_segments=48, minor_segments=8, location=p(at), major_radius=radius, minor_radius=tube)
    obj = bpy.context.object
    obj.name = name
    if axis == "z":
        obj.rotation_euler.x = math.pi / 2
    elif axis == "x":
        obj.rotation_euler.y = math.pi / 2
    return finish(obj, parent, palette, 0, True)


def tube(parent, name, points, radius=0.01, palette=RUBBER):
    curve = bpy.data.curves.new(name, "CURVE")
    curve.dimensions = "3D"
    curve.resolution_u = 2
    curve.bevel_depth = radius
    curve.bevel_resolution = 2
    poly = curve.splines.new("POLY")
    poly.points.add(len(points) - 1)
    for point, position in zip(poly.points, points):
        q = p(position)
        point.co = (*q, 1)
    obj = bpy.data.objects.new(name, curve)
    bpy.context.collection.objects.link(obj)
    bpy.context.view_layer.objects.active = obj
    obj.select_set(True)
    bpy.ops.object.convert(target="MESH")
    obj = bpy.context.object
    return finish(obj, parent, palette, 0, True)


def mesh(parent, name, vertices, faces, palette=OLIVE, bevel=0.008):
    data = bpy.data.meshes.new(name)
    data.from_pydata([p(v) for v in vertices], [], faces)
    data.update()
    editable = bmesh.new()
    editable.from_mesh(data)
    # Mirrored profile shells need outward normals on both sides. Open paper
    # and instrument faces preserve their intentionally authored front side.
    if editable.edges and all(len(edge.link_faces) == 2 for edge in editable.edges):
        bmesh.ops.recalc_face_normals(editable, faces=list(editable.faces))
        editable.to_mesh(data)
    editable.free()
    obj = bpy.data.objects.new(name, data)
    bpy.context.collection.objects.link(obj)
    return finish(obj, parent, palette, bevel)


def label(parent, value, at, size=0.025, palette=CREAM, horizontal=False):
    curve = bpy.data.curves.new(value, "FONT")
    curve.body = value
    curve.align_x = "CENTER"
    curve.align_y = "CENTER"
    curve.size = size
    curve.extrude = size * 0.006
    curve.resolution_u = 3
    obj = bpy.data.objects.new("Engraved " + value, curve)
    bpy.context.collection.objects.link(obj)
    obj.location = p(at)
    if not horizontal:
        obj.rotation_euler.x = math.pi / 2
    bpy.ops.object.select_all(action="DESELECT")
    obj.select_set(True)
    bpy.context.view_layer.objects.active = obj
    bpy.ops.object.convert(target="MESH")
    return finish(bpy.context.object, parent, palette, 0)


def bolts(parent, center, width, height, z, radius=0.012):
    for x in (-width / 2, width / 2):
        for y in (-height / 2, height / 2):
            rod(parent, "Slotted brass fastener", (center[0] + x, center[1] + y, z - 0.007), (center[0] + x, center[1] + y, z + 0.007), radius, BRASS, 6)
            box(parent, "Fastener slot", (radius * 1.25, radius * 0.14, 0.002), (center[0] + x, center[1] + y, z + 0.008), IRON, 0)


def plaque(parent, value, at, width, height=0.06):
    box(parent, "Riveted enamel plaque", (width, height, 0.012), at, IRON, 0.005)
    label(parent, value, (at[0], at[1], at[2] + 0.008), min(height * 0.40, width / max(1, len(value)) * 1.25))
    bolts(parent, at, width - 0.025, height - 0.025, at[2] + 0.009, 0.005)


def face_disc(parent, name, at, radius, tile=0, horizontal=False, material=None):
    verts = [at]
    for i in range(65):
        a = i * math.tau / 64
        verts.append((at[0] + radius * math.cos(a), at[1] if horizontal else at[1] + radius * math.sin(a), at[2] - radius * math.sin(a) if horizontal else at[2]))
    faces = [(0, i + 1, i + 2) for i in range(64)]
    obj = mesh(parent, name, verts, faces, PAPER, 0)
    obj.data.materials.clear()
    obj.data.materials.append(material or FACES)
    del obj["atlas_palette"]
    uv = obj.data.uv_layers.new(name="Printed face UV")
    for poly in obj.data.polygons:
        for loop_index in poly.loop_indices:
            vi = obj.data.loops[loop_index].vertex_index
            a = (vi - 1) * math.tau / 64
            coord = (0.5, 0.5) if vi == 0 else (0.5 + 0.5 * math.cos(a), 0.5 + 0.5 * math.sin(a))
            uv.data[loop_index].uv = coord if tile is None else ((tile % 4 + coord[0]) / 4, (3 - tile // 4 + coord[1]) / 4)
    return obj


def gauge(parent, name, at, radius, tile=0, needle_name=None):
    rod(parent, "Cast instrument cup", (at[0], at[1], at[2] - 0.045), (at[0], at[1], at[2]), radius * 1.1, OLIVE, 48)
    torus(parent, "Machined gauge bezel", at, radius * 1.02, radius * 0.075)
    face_disc(parent, name + " printed face", (at[0], at[1], at[2] + 0.006), radius * 0.95, tile)
    needle = group(needle_name or name + " Needle", parent, (at[0], at[1], at[2] + 0.012), bool(needle_name))
    obj = mesh(needle, "Painted instrument pointer", [(-radius * 0.025, -radius * 0.15, 0), (0, radius * 0.79, 0), (radius * 0.025, -radius * 0.15, 0)], [(0, 2, 1)], RED, 0)
    needle.rotation_euler.y = 0.5
    ball(parent, "Needle spindle", (at[0], at[1], at[2] + 0.018), (radius * 0.08, radius * 0.08, radius * 0.03), BRASS)
    for i in range(4):
        a = i * math.tau / 4 + math.pi / 4
        rod(parent, "Gauge bezel bolt", (at[0] + math.cos(a) * radius * 1.16, at[1] + math.sin(a) * radius * 1.16, at[2] - 0.02), (at[0] + math.cos(a) * radius * 1.16, at[1] + math.sin(a) * radius * 1.16, at[2] + 0.01), radius * 0.055, STEEL, 6)
    return needle


def handwheel(parent, name, at, radius=0.12, palette=RED, axis="z"):
    wheel = group(name, parent, at)
    torus(wheel, "Cast handwheel rim", (0, 0, 0), radius, radius * 0.12, palette, axis)
    if axis == "z":
        rod(wheel, "Wheel spindle", (0, 0, -0.03), (0, 0, 0.035), radius * 0.2, BRASS)
        for i in range(4):
            a = i * math.tau / 4
            rod(wheel, "Handwheel spoke", (0, 0, 0), (math.cos(a) * radius, math.sin(a) * radius, 0), radius * 0.08, palette)
        rod(wheel, "Rotating bakelite grip", (radius, 0, 0), (radius, 0, 0.075), radius * 0.14, BAKELITE)
    else:
        rod(wheel, "Wheel spindle", (-0.035, 0, 0), (0.035, 0, 0), radius * 0.2, BRASS)
        for i in range(4):
            a = i * math.tau / 4
            rod(wheel, "Handwheel spoke", (0, 0, 0), (0, math.cos(a) * radius, math.sin(a) * radius), radius * 0.08, palette)
    return wheel


def knob(parent, name, at, radius=0.065):
    root = group(name, parent, at)
    rod(root, "Knob collar", (0, 0, -0.018), (0, 0, 0.015), radius * 1.12, STEEL, 32)
    rod(root, "Bakelite control", (0, 0, 0), (0, 0, 0.065), radius, BAKELITE, 32, radius * 0.91)
    for i in range(20):
        a = i * math.tau / 20
        rod(root, "Knurled edge", (math.cos(a) * radius, math.sin(a) * radius, 0.015), (math.cos(a) * radius * 0.94, math.sin(a) * radius * 0.94, 0.057), 0.003, IRON, 6)
    box(root, "Cream index", (radius * 0.12, radius * 0.72, 0.004), (0, radius * 0.20, 0.068), CREAM, 0)
    return root


def readout_pod(parent, name, at, width=0.45, height=0.09):
    x, y, z = at
    box(parent, "Bolted counting-drum housing", (width + 0.085, height + 0.065, 0.10), (x, y, z - 0.055), OLIVE, 0.020)
    box(parent, "Deep black counting-drum recess", (width, height, 0.016), (x, y, z - 0.003), BAKELITE, 0.008)
    for side in (-1, 1):
        rod(parent, "Counting-drum end bearing", (x + side * width * 0.47, y - height * 0.24, z - 0.018), (x + side * width * 0.47, y + height * 0.24, z - 0.018), height * 0.20, BRASS, 16)
    bolts(parent, (x, y, 0), width + 0.046, height + 0.027, z + 0.001, 0.009)
    group(name, parent, (x, y, z + 0.014))


def cast_control_wheel(parent, name, at, radius=0.15, palette=RED, readout=None):
    x, y, z = at
    # A fixed pillow-block bearing and shaft stand proud of the case.
    box(parent, "Cast pillow-block foot", (radius * 1.55, radius * 1.5, 0.09), (x, y, z - 0.17), OLIVE, 0.022)
    bolts(parent, (x, y, 0), radius * 1.25, radius * 1.20, z - 0.115, 0.009)
    rod(parent, "Machined worm-drive housing", (x, y, z - 0.15), (x, y, z - 0.05), radius * 0.48, IRON, 32)
    torus(parent, "Bearing oil-seal rim", (x, y, z - 0.048), radius * 0.39, radius * 0.045, BRASS)
    wheel = group(name, parent, at, True)
    rod(wheel, "Long polished control shaft", (0, 0, -0.15), (0, 0, 0.028), radius * 0.17, STEEL, 24)
    # Edited five-sided cast rim profile: painted crown and worn bevels.
    profile = [(radius * 0.86, -0.012), (radius * 0.97, -0.023), (radius * 1.045, -0.008), (radius * 1.045, 0.013), (radius * 0.91, 0.029)]
    vertices = [(math.cos(i * math.tau / 64) * r, math.sin(i * math.tau / 64) * r, depth) for i in range(64) for r, depth in profile]
    faces = [(i * 5 + k, ((i + 1) % 64) * 5 + k, ((i + 1) % 64) * 5 + (k + 1) % 5, i * 5 + (k + 1) % 5) for i in range(64) for k in range(5)]
    mesh(wheel, "Edited cast handwheel rim", vertices, faces, palette, 0.002)
    # Three broad curved spokes, with an actual extruded web and radiused edges.
    for i in range(3):
        angle = i * math.tau / 3
        outline = [(radius * 0.17, -radius * 0.10), (radius * 0.53, -radius * 0.02), (radius * 0.91, radius * 0.13), (radius * 0.89, radius * 0.26), (radius * 0.49, radius * 0.14), (radius * 0.17, radius * 0.11)]
        outline = [(math.cos(angle) * u - math.sin(angle) * v, math.sin(angle) * u + math.cos(angle) * v) for u, v in outline]
        vertices = [(u, v, depth) for depth in (-0.014, 0.014) for u, v in outline]
        faces = [tuple(range(5, -1, -1)), tuple(range(6, 12))] + [(j, (j + 1) % 6, (j + 1) % 6 + 6, j + 6) for j in range(6)]
        mesh(wheel, "Curved cast handwheel spoke", vertices, faces, IRON, 0.004)
    rod(wheel, "Bakelite hub cap", (0, 0, 0.010), (0, 0, 0.043), radius * 0.24, BAKELITE, 32)
    for i in range(3):
        angle = i * math.tau / 3
        rod(wheel, "Hub fastening bolt", (math.cos(angle) * radius * 0.32, math.sin(angle) * radius * 0.32, 0.014), (math.cos(angle) * radius * 0.32, math.sin(angle) * radius * 0.32, 0.029), 0.007, STEEL, 6)
    # Offset crank is visibly separate from the rim, like a machine-tool wheel.
    crank = (-radius * 0.68, radius * 0.58)
    rod(wheel, "Offset rotating crank spindle", (*crank, 0.006), (*crank, 0.105), radius * 0.085, STEEL, 20)
    rod(wheel, "Contoured bakelite crank grip", (*crank, 0.060), (*crank, 0.145), radius * 0.135, BAKELITE, 24, radius * 0.10)
    ball(wheel, "Red crank grip end", (*crank, 0.145), (radius * 0.14, radius * 0.14, radius * 0.09), palette, 20)
    # The hit marker sits on the wheel face, not on a decorative casing.
    group(name + "Hit", wheel, (0, 0, 0.055))
    if readout is not None:
        readout_pod(parent, name + "Readout", readout, radius * 2.05, 0.066)
    return wheel


def control_lever(parent, name, at, title, palette=RED, readout=None):
    x, y, z = at
    box(parent, "Lever quadrant mounting flange", (0.15, 0.20, 0.075), (x, y, z - 0.10), IRON, 0.018)
    bolts(parent, (x, y, 0), 0.12, 0.16, z - 0.055, 0.007)
    rod(parent, "Lever hinge axle", (x - 0.065, y, z), (x + 0.065, y, z), 0.025, BRASS, 24)
    lever = group(name, parent, at, True)
    rod(lever, "Forged control lever", (0, 0, 0), (0, 0.14, 0.10), 0.016, STEEL, 20)
    rod(lever, "Insulated lever grip", (0, 0.115, 0.083), (0, 0.185, 0.13), 0.031, palette, 24)
    group(name + "Hit", lever, (0, 0.155, 0.13))
    plaque(parent, title, (x, y - 0.13, z - 0.035), 0.27, 0.045)
    if readout is not None:
        readout_pod(parent, name + "Readout", readout, 0.29, 0.062)
    return lever


def control_button(parent, name, at, title, palette=CREAM, radius=0.045):
    x, y, z = at
    rod(parent, "Button threaded bezel", (x, y, z - 0.038), (x, y, z + 0.006), radius * 1.25, BRASS, 32)
    button = group(name, parent, at, True)
    rod(button, "Spring-loaded push-button", (0, 0, 0), (0, 0, 0.038), radius, palette, 32, radius * 0.88)
    group(name + "Hit", button, (0, 0, 0.045))
    plaque(parent, title, (x, y - radius - 0.055, z - 0.015), 0.23, 0.045)
    group(name + "Readout", parent, (x, y + radius + 0.065, z + 0.02))
    return button


def build_radio():
    root = group("MechanicalFieldTransmitter")
    box(root, "Heavy radiused cast transmitter cabinet", (2.65, 1.98, 0.70), (0, 1.13, 0), OLIVE, 0.060)
    box(root, "Recessed machine-tool face casting", (2.49, 1.83, 0.065), (0, 1.14, 0.37), IRON, 0.030)
    # Discrete bolted castings divide the mechanism, not a flat screen surface.
    for x, width in ((-0.96, 0.62), (-0.12, 1.02), (0.88, 0.73)):
        box(root, "Individually cast service module", (width, 1.68, 0.075), (x, 1.15, 0.407), OLIVE, 0.032)
        bolts(root, (x, 1.15, 0), width - 0.075, 1.57, 0.455, 0.012)
    for x in (-1.05, 1.05):
        box(root, "Isolated transmitter mounting foot", (0.21, 0.22, 0.53), (x, 0.12, 0), IRON, 0.025)
        tube(root, "Heavy lifting handle", [(x - 0.09, 2.13, -0.14), (x - 0.09, 2.21, -0.14), (x + 0.09, 2.21, -0.14), (x + 0.09, 2.13, -0.14)], 0.023, IRON)
    for x in (-1.335, 1.335):
        for y in range(18):
            box(root, "Recessed louvered case ventilation", (0.012, 0.026, 0.34), (x, 0.46 + y * 0.070, 0), IRON, 0.004)
    plaque(root, "TOWER NINE / FIELD TRANSMITTER No.09", (-0.10, 0.99, 0.473), 1.05, 0.057)
    readout_pod(root, "ContactReadoutAnchor", (-0.76, 1.96, 0.50), 0.75, 0.20)
    readout_pod(root, "StatusReadoutAnchor", (0.38, 1.98, 0.50), 0.90, 0.12)
    readout_pod(root, "TypeWheelReadout", (-0.90, 1.73, 0.50), 0.37, 0.085)
    readout_pod(root, "FrequencyReadoutAnchor", (-0.12, 1.73, 0.50), 0.65, 0.09)
    group("CoarseTuneWheelReadout", root, (-0.12, 1.73, 0.514))
    cast_control_wheel(root, "TypeWheel", (-0.90, 1.38, 0.55), 0.16, RED)
    cast_control_wheel(root, "CoarseTuneWheel", (-0.20, 1.32, 0.58), 0.23, RED)
    cast_control_wheel(root, "FineTuneWheel", (0.40, 1.27, 0.58), 0.115, BAKELITE, (0.40, 1.52, 0.50))
    plaque(root, "COARSE / Mc/s", (-0.20, 1.05, 0.47), 0.44, 0.046)
    plaque(root, "FINE", (0.40, 1.10, 0.47), 0.25, 0.046)
    gauge(root, "Signal", (0.85, 1.49, 0.485), 0.14, 0, "SignalNeedle")
    group("SignalNeedleReadout", root, (0.85, 1.69, 0.50))
    cast_control_wheel(root, "ModeWheel", (0.94, 1.05, 0.53), 0.098, IRON, (0.94, 1.24, 0.50))
    cast_control_wheel(root, "VolumeWheel", (0.66, 1.05, 0.53), 0.078, BAKELITE, (0.66, 1.23, 0.50))
    control_lever(root, "GeneratorLever", (-0.97, 0.81, 0.54), "GENERATOR", RED, (-0.97, 1.11, 0.50))
    control_lever(root, "SetPowerLever", (1.13, 1.81, 0.54), "SET POWER", RED, (1.08, 2.04, 0.50))
    control_lever(root, "SquelchLever", (0.69, 0.70, 0.54), "SQUELCH", BAKELITE)
    group("SquelchLeverReadout", root, (0.69, 0.92, 0.51))
    cast_control_wheel(root, "HeadingCoarseWheel", (-0.43, 0.64, 0.56), 0.14, RED)
    cast_control_wheel(root, "HeadingFineWheel", (-0.07, 0.64, 0.56), 0.085, BAKELITE)
    readout_pod(root, "HeadingReadoutAnchor", (-0.23, 0.91, 0.50), 0.56, 0.08)
    group("HeadingCoarseWheelReadout", root, (-0.23, 0.91, 0.514))
    group("HeadingFineWheelReadout", root, (-0.07, 0.80, 0.51))
    plaque(root, "HEADING / COARSE", (-0.43, 0.45, 0.47), 0.40, 0.043)
    plaque(root, "FINE", (-0.07, 0.50, 0.47), 0.21, 0.039)
    control_lever(root, "MarkLever", (0.34, 0.64, 0.54), "SMOKE MARK", RED, (0.34, 0.91, 0.50))
    control_button(root, "ConfirmButton", (1.10, 0.67, 0.54), "CONFIRM", OLIVE, 0.056)
    control_button(root, "RepeatButton", (0.88, 0.53, 0.54), "REPEAT", CREAM, 0.046)
    control_lever(root, "ClearLever", (1.08, 0.24, 0.56), "CLEAR HOT", RED, (1.08, 0.49, 0.51))
    control_lever(root, "AbortLever", (-1.06, 0.23, 0.56), "ABORT", RED)
    group("AbortLeverReadout", root, (-1.06, 0.46, 0.51))
    # Six independent thumbwheels with their own mechanical counter windows.
    for i, x in enumerate((-0.75, -0.48, -0.21, 0.16, 0.43, 0.70)):
        name = "GridDigitWheel%d" % (i + 1)
        cast_control_wheel(root, name, (x, 0.23, 0.55), 0.055, BAKELITE)
        readout_pod(root, name + "Readout", (x, 0.395, 0.50), 0.12, 0.075)
    group("GridReadoutAnchor", root, (0, 0.52, 0.51))
    plaque(root, "EASTING       NORTHING", (-0.02, 0.105, 0.47), 1.70, 0.041)
    # Handset is an independent shaped prop with a fully coiled cable.
    handset = group("Handset", root, (-1.20, 1.29, 0.57), True)
    tube(handset, "Curved bakelite handset", [(0, 0.22, 0.02), (-0.035, 0.13, 0.035), (-0.035, -0.14, 0.035), (0, -0.22, 0.02)], 0.032, BAKELITE)
    for y in (-0.24, 0.24):
        ball(handset, "Handset receiver shell", (0, y, 0.02), (0.065, 0.053, 0.050), BAKELITE, 24)
        torus(handset, "Soft receiver cushion", (0, y, 0.065), 0.045, 0.008, RUBBER)
    group("HandsetHit", handset, (0, 0, 0.08))
    group("HandsetReadout", root, (-1.20, 1.65, 0.51))
    cable = [(-1.20 + math.sin(i * 0.55) * 0.015, 1.02 - i * 0.003, 0.60 + math.cos(i * 0.55) * 0.015) for i in range(100)]
    cable += [(-1.15, 0.68, 0.50), (-1.04, 0.67, 0.47)]
    tube(root, "Spiral armoured handset cord", cable, 0.0055, RUBBER)
    socket = group("CardSocket", root, (-1.04, 0.50, 0.49))
    box(socket, "Optional reference card backboard", (0.34, 0.20, 0.014), (0, 0, 0), WOOD, 0.009)
    card = group("ClippedStrikeCard", socket, (0, 0, 0.015), True)
    box(card, "Pinned paper data card", (0.31, 0.17, 0.002), (0, 0, 0), PAPER, 0.001)
    group("ReferenceCardTextAnchor", card, (0, 0.075, 0.004))
    group("CardTextAnchor", card, (0, 0.075, 0.004))
    control_button(root, "CardClip", (-1.04, 0.66, 0.54), "PIN / TAKE", BRASS, 0.030)
    lamp = ball(root, "SignalLens", (-0.23, 1.98, 0.52), (0.018, 0.018, 0.015), CREAM)
    lamp.data.materials.clear()
    lamp.data.materials.append(GLOW)
    del lamp["atlas_palette"]
    lamp["dynamic_part"] = True
    tube(root, "External screened tuning conduit", [(0.18, 1.75, 0.26), (0.18, 1.85, 0.24), (0.72, 1.85, 0.24), (0.72, 1.49, 0.24)], 0.019, BRASS)
    rod(root, "Antenna insulator", (1.15, 2.13, -0.13), (1.15, 2.29, -0.13), 0.032, BAKELITE)
    return root


def build_portable_rangefinder():
    root = group("PortableCoincidenceRangefinder")
    box(root, "Radiused optical bridge housing", (0.60, 0.18, 0.24), (0, 0.015, 0), OLIVE, 0.045)
    box(root, "Rear measuring-control casting", (0.28, 0.15, 0.24), (0, -0.085, 0.11), OLIVE, 0.018)
    for side in (-1, 1):
        x = side * 0.27
        rod(root, "Objective optical barrel", (x, 0.015, -0.18), (x, 0.015, 0.08), 0.083, OLIVE, 40)
        for z in (-0.19, -0.12, 0.065):
            torus(root, "Machined objective collar", (x, 0.015, z), 0.084, 0.008, BRASS)
        rod(root, "Recessed blue objective glass", (x, 0.015, -0.193), (x, 0.015, -0.196), 0.070, BLUE, 40)
        torus(root, "Deep objective sunshade", (x, 0.015, -0.207), 0.076, 0.013, IRON)
    eyepiece = group("Eyepiece", root, (0, -0.012, 0.16))
    for x in (-0.048, 0.048):
        rod(eyepiece, "Binocular eyepiece tube", (x, 0, 0), (x, 0, 0.095), 0.033, BAKELITE, 32)
        torus(eyepiece, "Soft optical eyecup", (x, 0, 0.095), 0.034, 0.008, RUBBER)
        rod(eyepiece, "Eyepiece exit pupil glass", (x, 0, 0.09), (x, 0, 0.092), 0.024, BLUE, 32)
    group("EyepieceHit", eyepiece, (0, 0, 0.105))
    handle = group("CarryHandle", root, (0, 0.13, 0))
    tube(handle, "Arched leather carrying handle", [(-0.17, 0, 0), (-0.17, 0.065, 0), (-0.10, 0.09, 0), (0.10, 0.09, 0), (0.17, 0.065, 0), (0.17, 0, 0)], 0.016, LEATHER)
    for x in (-0.17, 0.17):
        box(handle, "Handle hinge foot", (0.05, 0.025, 0.05), (x, -0.004, 0), STEEL, 0.004)
    group("CarryHandleHit", handle, (0, 0.09, 0))
    cast_control_wheel(root, "RangeCoarseWheel", (-0.21, -0.008, 0.215), 0.066, RED)
    cast_control_wheel(root, "RangeFineWheel", (0.21, -0.008, 0.215), 0.042, BAKELITE)
    readout_pod(root, "RangeReadout", (0, 0.118, 0.202), 0.25, 0.052)
    group("RangeReadoutAnchor", root, (0, 0.118, 0.216))
    group("RangeCoarseWheelReadout", root, (-0.21, 0.095, 0.24))
    group("RangeFineWheelReadout", root, (0.21, 0.095, 0.24))
    control_button(root, "MeasureButton", (0, -0.058, 0.226), "NOTE", CREAM, 0.022)
    box(root, "Quick-release tripod dovetail", (0.16, 0.035, 0.16), (0, -0.108, -0.015), IRON, 0.007)
    group("TripodMount", root, (0, -0.125, -0.015))
    brand = group("ForwardMakerPlate", root, (0, 0.03, -0.132))
    brand.rotation_euler.z = math.pi
    plaque(brand, "COINCIDENCE / Mk.IV", (0, 0, 0), 0.28, 0.04)
    return root


def build_rangefinder_tripod():
    root = group("DeployableOpticalTripod")
    for i in range(3):
        a = i * math.tau / 3 + math.pi / 6
        foot = (math.cos(a) * 0.48, 0.03, math.sin(a) * 0.48)
        knee = (math.cos(a) * 0.18, 0.88, math.sin(a) * 0.18)
        rod(root, "Telescoping lower tripod leg", foot, knee, 0.023, BRASS, 20)
        rod(root, "Cast upper tripod leg", knee, (0, 1.15, 0), 0.037, OLIVE, 24)
        rod(root, "Tripod spreader brace", (0, 0.53, 0), (foot[0] * 0.72, 0.39, foot[2] * 0.72), 0.012, IRON, 12)
        ball(root, "Anti-slip tripod foot", foot, (0.065, 0.027, 0.065), RUBBER, 20)
        rod(root, "Leg clamp wing screw", (knee[0] - 0.04, knee[1], knee[2]), (knee[0] + 0.04, knee[1], knee[2]), 0.014, STEEL, 16)
    rod(root, "Oil-sealed traverse pedestal", (0, 1.06, 0), (0, 1.21, 0), 0.10, IRON, 40)
    torus(root, "Graduated pan bearing", (0, 1.19, 0), 0.115, 0.017, BRASS, "y")
    pan = group("PanPivot", root, (0, 1.20, 0), True)
    box(pan, "Worm-drive traverse saddle", (0.52, 0.16, 0.35), (0, -0.01, 0), OLIVE, 0.028)
    for x in (-0.18, 0.18):
        box(pan, "Elevation trunnion cheek", (0.05, 0.21, 0.20), (x, 0.10, 0), IRON, 0.014)
        rod(pan, "Elevation trunnion bearing", (x - 0.027, 0.15, 0), (x + 0.027, 0.15, 0), 0.055, BRASS, 28)
    elevation = group("ElevationPivot", pan, (0, 0.15, 0), True)
    box(elevation, "Optics mounting cradle", (0.28, 0.035, 0.22), (0, -0.11, 0), OLIVE, 0.008)
    group("RangefinderMount", elevation, (0, 0, 0))
    cast_control_wheel(pan, "PanCoarseWheel", (-0.25, -0.13, 0.23), 0.095, RED, (-0.25, 0.045, 0.255))
    cast_control_wheel(pan, "PanFineWheel", (-0.10, -0.28, 0.25), 0.052, BAKELITE, (-0.10, -0.16, 0.28))
    cast_control_wheel(pan, "ElevationCoarseWheel", (0.25, -0.13, 0.23), 0.095, RED, (0.25, 0.045, 0.255))
    cast_control_wheel(pan, "ElevationFineWheel", (0.10, -0.28, 0.25), 0.052, BAKELITE, (0.10, -0.16, 0.28))
    plaque(pan, "PAN", (-0.25, 0.13, 0.20), 0.18, 0.035)
    plaque(pan, "ELEVATION", (0.25, 0.13, 0.20), 0.24, 0.035)
    group("PickupHandle", root, (0, 1.05, -0.13))
    group("PickupHandleHit", root, (0, 1.05, -0.13))
    return root


def build_binoculars():
    root = group("FieldPrismaticBinoculars")
    for side in (-1, 1):
        x = side * 0.068
        rod(root, "Tapered binocular objective body", (x, -0.005, -0.16), (x, 0.005, 0.08), 0.054, BAKELITE, 36, 0.037)
        box(root, "Prism shoulder casing", (0.092, 0.09, 0.12), (x, 0.015, -0.006), OLIVE, 0.025)
        torus(root, "Objective brass lens rim", (x, -0.005, -0.165), 0.049, 0.005, BRASS)
        rod(root, "Deep binocular objective glass", (x, -0.005, -0.166), (x, -0.005, -0.168), 0.043, BLUE, 36)
        for i in range(12):
            a = i * math.tau / 12
            rod(root, "Objective grip fluting", (x + math.cos(a) * 0.053, -0.005 + math.sin(a) * 0.053, -0.13), (x + math.cos(a) * 0.050, -0.005 + math.sin(a) * 0.050, -0.10), 0.002, IRON, 6)
    rod(root, "Articulated binocular bridge", (-0.065, 0.035, 0.025), (0.065, 0.035, 0.025), 0.013, BRASS, 24)
    knob(root, "BinocularFocusWheel", (0, 0.048, 0.036), 0.023)
    eyepiece = group("Eyepiece", root, (0, 0.005, 0.10))
    for x in (-0.068, 0.068):
        rod(eyepiece, "Adjustable ocular tube", (x, 0, -0.01), (x, 0, 0.047), 0.031, BAKELITE, 28)
        torus(eyepiece, "Soft binocular eyecup", (x, 0, 0.050), 0.031, 0.006, RUBBER)
    group("EyepieceHit", eyepiece, (0, 0, 0.055))
    handle = group("CarryHandle", root, (0, 0.06, -0.01))
    tube(handle, "Stitched binocular neck strap", [(-0.115, -0.03, 0), (-0.14, 0.05, 0.01), (-0.08, 0.10, 0.02), (0.08, 0.10, 0.02), (0.14, 0.05, 0.01), (0.115, -0.03, 0)], 0.008, LEATHER)
    group("CarryHandleHit", handle, (0, 0.10, 0.02))
    group("SimpleRangeReadout", root, (0, 0.08, 0.10))
    return root


def build_scope():
    root = group("BrassOpticalRangefinder")
    for i in range(3):
        a = i * math.tau / 3 + math.pi / 6
        foot = (math.cos(a) * 0.40, 0.05, math.sin(a) * 0.40)
        knee = (math.cos(a) * 0.17, 0.93, math.sin(a) * 0.17)
        rod(root, "Telescoping brass lower leg", foot, knee, 0.021, BRASS)
        rod(root, "Cast tripod upper leg", knee, (0, 1.27, 0), 0.032, OLIVE)
        rod(root, "Tripod spreader", (0, 0.56, 0), (foot[0] * 0.70, 0.44, foot[2] * 0.70), 0.012, IRON)
        ball(root, "Rubber tripod foot", foot, (0.057, 0.025, 0.057), RUBBER)
        rod(root, "Leg adjustment wing bolt", (knee[0] - 0.035, knee[1], knee[2]), (knee[0] + 0.035, knee[1], knee[2]), 0.012, BRASS)
    rod(root, "Traverse column", (0, 1.10, 0), (0, 1.40, 0), 0.07, IRON, 36)
    torus(root, "Graduated traverse collar", (0, 1.26, 0), 0.11, 0.023, BRASS, "y")
    for i in range(24):
        a = i * math.tau / 24
        rod(root, "Traverse graduation", (math.cos(a) * 0.10, 1.285, math.sin(a) * 0.10), (math.cos(a) * 0.12, 1.285, math.sin(a) * 0.12), 0.0025, IRON, 4)
    for x in (-0.14, 0.14):
        box(root, "Optic trunnion cheek", (0.045, 0.19, 0.18), (x, 1.43, 0), OLIVE, 0.02)
    rod(root, "Optical tube", (0, 1.54, -0.37), (0, 1.54, 0.31), 0.108, OLIVE, 48)
    for z in (-0.35, -0.19, 0.13, 0.28):
        rod(root, "Machined lens cell", (0, 1.54, z - 0.022), (0, 1.54, z + 0.022), 0.119, BRASS, 48)
    rod(root, "Eyepiece extension", (0, 1.54, 0.28), (0, 1.54, 0.43), 0.067, BAKELITE, 40)
    torus(root, "Rubber eyecup", (0, 1.54, 0.44), 0.064, 0.015, RUBBER)
    rod(root, "Deep objective glass", (0, 1.54, -0.389), (0, 1.54, -0.382), 0.095, BLUE, 48)
    torus(root, "Lens sun hood", (0, 1.54, -0.40), 0.108, 0.017, IRON)
    handwheel(root, "ElevationHandwheel", (0.24, 1.36, 0.02), 0.095, RED, "x")
    rod(root, "Worm gear casing", (0.12, 1.31, 0), (0.25, 1.31, 0), 0.045, BRASS)
    for i in range(16):
        a = i * math.tau / 16
        box(root, "Elevation gear tooth", (0.024, 0.025, 0.033), (0.162, 1.43 + math.cos(a) * 0.11, math.sin(a) * 0.11), BRASS, 0.002)
    plaque(root, "OPTICAL RANGEFINDER / Mk.IV", (0, 1.17, 0.078), 0.27, 0.047)
    return root


def build_table():
    root = group("LinenBackedPlottingTable")
    for x in (-0.67, 0.67):
        for z in (-0.39, 0.39):
            box(root, "Tapered ash table leg", (0.105, 0.89, 0.105), (x, 0.445, z), WOOD, 0.016)
            box(root, "Cast iron foot ferrule", (0.12, 0.10, 0.12), (x, 0.06, z), IRON, 0.012)
            box(root, "Leg corner reinforcement", (0.16, 0.12, 0.015), (x, 0.78, z + (0.061 if z > 0 else -0.061)), IRON, 0.008)
    for x in (-0.67, 0.67):
        box(root, "Lower stretcher", (0.075, 0.095, 0.84), (x, 0.23, 0), WOOD)
    box(root, "Cross stretcher", (1.37, 0.095, 0.075), (0, 0.23, 0), WOOD)
    box(root, "Oiled timber slab", (1.68, 0.095, 1.04), (0, 0.89, 0), WOOD, 0.025)
    box(root, "Linen map backing", (1.51, 0.012, 0.91), (0, 0.946, 0), IRON, 0.007)
    verts = []
    for row in range(9):
        z = -0.43 + row * 0.1075
        for col in range(13):
            x = -0.72 + col * 0.12
            y = 0.958 + math.sin(col * 0.60 + row * 0.9) * 0.0015 + (0.009 if col in (0, 12) else 0)
            verts.append((x, y, z))
    faces = [(row * 13 + col, (row + 1) * 13 + col, (row + 1) * 13 + col + 1, row * 13 + col + 1) for row in range(8) for col in range(12)]
    paper = mesh(root, "Curled printed sector chart", verts, faces, PAPER, 0)
    paper.data.materials.clear()
    paper.data.materials.append(CHART)
    del paper["atlas_palette"]
    uv = paper.data.uv_layers.new(name="Chart UV")
    for poly in paper.data.polygons:
        for loop in poly.loop_indices:
            vi = paper.data.loops[loop].vertex_index
            uv.data[loop].uv = (vi % 13 / 12, 1 - vi // 13 / 8)
    # Drafting tools: brass rule, articulated protractor, hexagonal pencil.
    box(root, "Brass plotting rule", (0.72, 0.007, 0.055), (-0.24, 0.973, 0.21), BRASS, 0.003)
    for i in range(50):
        box(root, "Rule engraved tick", (0.002, 0.001, 0.023 if i % 5 == 0 else 0.011), (-0.584 + i * 0.014, 0.978, 0.194), IRON, 0)
    torus(root, "Protractor ring", (0.37, 0.974, 0.14), 0.14, 0.005, BRASS, "y")
    rod(root, "Protractor straight edge", (0.23, 0.974, 0.14), (0.51, 0.974, 0.14), 0.004, BRASS, 8)
    rod(root, "Sharpened pencil", (-0.56, 0.979, -0.28), (-0.23, 0.979, -0.22), 0.008, RED, 6)
    rod(root, "Pencil graphite point", (-0.23, 0.979, -0.22), (-0.20, 0.979, -0.214), 0.008, WOOD, 6, 0)
    for x in (-0.69, 0.69):
        box(root, "Map retaining clip", (0.06, 0.012, 0.05), (x, 0.976, -0.40), STEEL, 0.005)
    plaque(root, "RIVER SECTOR / PLOTTING TABLE 09", (0, 0.86, 0.531), 0.65, 0.065)
    return root


def build_printer():
    root = group("WallMountedTeleprinter")
    box(root, "Wall mounting plate", (1.03, 0.93, 0.06), (0, 1.08, -0.17), IRON, 0.025)
    for x in (-0.40, 0.40):
        rod(root, "Shelf support stay", (x, 0.61, -0.14), (x, 0.98, 0.22), 0.025, IRON)
    box(root, "Cast recorder shelf", (1.02, 0.07, 0.55), (0, 1.0, 0.04), WOOD, 0.025)
    box(root, "Rounded cast typewriter housing", (0.81, 0.30, 0.38), (0, 1.22, 0.02), OLIVE, 0.05)
    mesh(root, "Sloping keyboard deck", [(-0.42, 1.06, 0.39), (0.42, 1.06, 0.39), (0.42, 1.21, 0.15), (-0.42, 1.21, 0.15), (-0.42, 1.035, 0.39), (0.42, 1.035, 0.39), (0.42, 1.08, 0.15), (-0.42, 1.08, 0.15)], [(0, 1, 2, 3), (4, 7, 6, 5), (0, 4, 5, 1), (1, 5, 6, 2), (2, 6, 7, 3), (3, 7, 4, 0)], IRON, 0.014)
    for row in range(4):
        for col in range(10):
            x = -0.32 + col * 0.07 + (0.014 if row % 2 else 0)
            z = 0.17 + row * 0.057
            y = 1.23 - row * 0.032
            rod(root, "Porcelain key stem", (x, y - 0.015, z), (x, y + 0.005, z), 0.011, STEEL, 12)
            rod(root, "Rounded ivory keycap", (x, y, z), (x, y + 0.013, z), 0.022, CREAM if col != 9 else RED, 20)
    box(root, "Bakelite space bar", (0.34, 0.023, 0.035), (0, 1.087, 0.412), BAKELITE, 0.01)
    rod(root, "Rubber platen roller", (-0.52, 1.41, 0.00), (0.52, 1.41, 0.00), 0.055, RUBBER, 40)
    for side in (-1, 1):
        rod(root, "Knurled platen handwheel", (side * 0.54, 1.41, 0), (side * 0.60, 1.41, 0), 0.078, BAKELITE, 32)
        torus(root, "Platen brass rim", (side * 0.575, 1.41, 0), 0.077, 0.006, BRASS, "x")
    # Broad continuous paper rises from the roller, with a slightly curled top.
    verts = []
    for row in range(13):
        y = 1.43 + row * (1.04 / 12)
        z = -0.005 + 0.025 * math.sin(row / 12 * math.pi / 2)
        for x in (-0.50, 0.50):
            verts.append((x, y, z))
    paper = mesh(root, "Exposed continuous paper", verts, [(i * 2, i * 2 + 1, i * 2 + 3, i * 2 + 2) for i in range(12)], PAPER, 0)
    # Text is live Godot Label3D at this anchor, printed on the paper surface.
    group("PaperTextAnchor", root, (0, 2.42, 0.036))
    for x in (-0.48, 0.48):
        for row in range(30):
            rod(root, "Tractor feed perforation", (x, 1.46 + row * 0.033, 0.023), (x, 1.46 + row * 0.033, 0.025), 0.003, IRON, 8)
    for i in range(8):
        box(root, "Recorder ventilation slot", (0.025, 0.13, 0.005), (-0.24 + i * 0.066, 1.22, 0.216), IRON, 0.003)
    plaque(root, "FIELD MESSAGE RECORDER / 09", (0, 1.04, 0.453), 0.61, 0.045)
    tube(root, "Armoured teleprinter cable", [(0.44, 1.08, -0.10), (0.49, 0.87, -0.10), (0.41, 0.66, -0.12), (0.40, 0.41, -0.14)], 0.013, RUBBER)
    return root


def build_card_printer():
    root = group("DedicatedDataCardPrinter")
    for x in (-0.44, 0.44):
        for z in (-0.27, 0.27):
            box(root, "Card table timber leg", (0.085, 0.82, 0.085), (x, 0.41, z), WOOD, 0.012)
            box(root, "Card table cast foot", (0.11, 0.08, 0.11), (x, 0.05, z), IRON, 0.014)
    box(root, "Card table slab", (1.08, 0.08, 0.80), (0, 0.84, 0.08), WOOD, 0.024)
    box(root, "Cast card printer housing", (0.88, 0.41, 0.63), (0, 1.08, 0.02), OLIVE, 0.045)
    box(root, "Steel card-printer faceplate", (0.81, 0.29, 0.025), (0, 1.10, 0.35), IRON, 0.012)
    for x in (-0.30, 0.30):
        for i in range(6):
            box(root, "Card printer air vent", (0.015, 0.025, 0.32), (x, 1.07 + i * 0.028, -0.08), IRON, 0.003)
    box(root, "Card stock feed cassette", (0.42, 0.11, 0.37), (0.10, 1.32, -0.04), BAKELITE, 0.014)
    for i in range(5):
        box(root, "Stacked blank card stock", (0.36, 0.003, 0.27), (0.10, 1.38 + i * 0.003, -0.04), PAPER, 0.001)
    rod(root, "Card print push-button collar", (-0.32, 1.28, 0.16), (-0.32, 1.31, 0.16), 0.085, BRASS, 32)
    rod(root, "Large red PRINT push-button", (-0.32, 1.31, 0.16), (-0.32, 1.35, 0.16), 0.066, RED, 32)
    group("PrintButtonAnchor", root, (-0.32, 1.365, 0.16))
    plaque(root, "PRINT DATA CARD", (0, 1.12, 0.38), 0.72, 0.11)
    box(root, "Card output slot", (0.48, 0.055, 0.018), (0.10, 1.015, 0.381), BAKELITE, 0.006)
    box(root, "Separate data-card delivery tray", (0.56, 0.035, 0.50), (0.10, 0.985, 0.65), IRON, 0.013)
    for side in (-1, 1):
        box(root, "Card tray raised edge", (0.018, 0.075, 0.48), (0.10 + side * 0.27, 1.018, 0.65), OLIVE, 0.004)
    output = group("PrintedStrikeCard", root, (0.10, 1.010, 0.64), True)
    box(output, "Fresh printed data card", (0.35, 0.003, 0.24), (0, 0, 0), PAPER, 0.001)
    group("CardTextAnchor", output, (0, 0.005, -0.09))
    group("OutputTrayAnchor", root, (0.10, 1.055, 0.64))
    plaque(root, "COLLECT CARD", (0.10, 0.974, 0.914), 0.46, 0.065)
    bolts(root, (0, 1.10, 0), 0.75, 0.24, 0.385, 0.012)
    tube(root, "Printer armoured power lead", [(-0.42, 1.08, -0.20), (-0.51, 0.74, -0.28), (-0.46, 0.12, -0.27)], 0.014, RUBBER)
    return root


def build_wind():
    root = group("WindInstrumentBank")
    box(root, "Riveted weather instrument plate", (0.90, 0.43, 0.065), (0, 0, 0), OLIVE, 0.027)
    bolts(root, (0, 0, 0), 0.84, 0.37, 0.045, 0.012)
    gauge(root, "Direction", (-0.23, 0.025, 0.055), 0.16, 2, "DirectionNeedle")
    gauge(root, "WindSpeed", (0.23, 0.025, 0.055), 0.16, 3, "SpeedNeedle")
    plaque(root, "WIND / DIRECTION & VELOCITY", (0, -0.17, 0.048), 0.72, 0.045)
    return root


def build_compass():
    root = group("FieldCompass")
    rod(root, "Bakelite compass body", (0, -0.013, 0), (0, 0.01, 0), 0.082, BAKELITE, 64)
    torus(root, "Milled brass compass rim", (0, 0.009, 0), 0.077, 0.005, BRASS, "y")
    card = group("CompassCard", root, (0, 0, 0), True)
    face_disc(card, "Engraved graduated floating card", (0, 0.013, 0), 0.073, None, True, COMPASS)
    needle = group("CompassNeedle", root, (0, 0.016, 0), True)
    mesh(needle, "North red needle", [(-0.007, 0, 0), (0, 0, -0.064), (0.007, 0, 0)], [(0, 2, 1)], RED, 0)
    mesh(needle, "South luminous needle", [(-0.007, 0, 0), (0.007, 0, 0), (0, 0, 0.056)], [(0, 2, 1)], CREAM, 0)
    ball(root, "Compass jewelled spindle", (0, 0.018, 0), (0.008, 0.004, 0.008), BRASS)
    mesh(root, "Fixed red lubber index", [(-0.006, 0.022, -0.080), (0.006, 0.022, -0.080), (0, 0.022, -0.068)], [(0, 2, 1)], RED, 0)
    # A real hinged sight and lanyard loop give this an instrument silhouette.
    rod(root, "Compass hinge", (-0.035, 0, -0.081), (0.035, 0, -0.081), 0.008, BRASS)
    torus(root, "Lanyard loop", (0, -0.004, 0.096), 0.012, 0.003, BRASS, "y")
    for i in range(24):
        a = i * math.tau / 24
        box(root, "Compass edge grip", (0.005, 0.016, 0.005), (math.cos(a) * 0.081, -0.002, math.sin(a) * 0.081), IRON, 0.001)
    return root


def build_handboard():
    root = group("FieldHandboard")
    box(root, "Rounded timber field clipboard", (0.24, 0.012, 0.34), (0, 0, 0), WOOD, 0.018)
    box(root, "Linen backed note paper", (0.216, 0.0015, 0.29), (0, 0.007, 0.008), PAPER, 0.003)
    box(root, "Brass spring clip", (0.105, 0.009, 0.033), (0, 0.014, -0.137), BRASS, 0.005)
    rod(root, "Clip hinge", (-0.052, 0.019, -0.15), (0.052, 0.019, -0.15), 0.0045, STEEL, 16)
    for x in (-0.04, 0.04):
        rod(root, "Clipboard spring fastener", (x, 0.012, -0.134), (x, 0.020, -0.134), 0.004, IRON, 8)
    group("NoteTextAnchor", root, (0, 0.009, -0.105))
    rod(root, "Clipped field pencil", (0.117, 0.019, -0.10), (0.117, 0.019, 0.12), 0.0055, RED, 6)
    return root


def build_launcher():
    root = group("SmokeProjector")
    box(root, "Projector wall mounting plate", (0.09, 0.38, 0.32), (0, -0.15, 0), OLIVE, 0.02)
    rod(root, "Projector barrel", (-0.36, 0, 0), (0.47, 0.06, 0), 0.09, OLIVE, 40)
    torus(root, "Breech rim", (-0.35, 0, 0), 0.095, 0.014, BRASS, "x")
    torus(root, "Muzzle ring", (0.47, 0.06, 0), 0.092, 0.009, IRON, "x")
    handwheel(root, "BreechHandwheel", (-0.42, 0, 0), 0.13, RED, "x")
    for i in range(3):
        rod(root, "Red smoke cartridge", (-0.19 + i * 0.16, -0.45, 0.06), (-0.19 + i * 0.16, -0.22, 0.06), 0.05, RED, 24)
        rod(root, "Cartridge brass base", (-0.19 + i * 0.16, -0.47, 0.06), (-0.19 + i * 0.16, -0.43, 0.06), 0.052, BRASS, 24)
    return root


def build_clock():
    root = group("MissionClock")
    box(root, "Mission clock enclosure", (0.49, 0.24, 0.09), (0, 0, 0), IRON, 0.025)
    box(root, "Clock display recess", (0.41, 0.15, 0.008), (0, 0, 0.049), BAKELITE, 0.008)
    group("ClockTextAnchor", root, (0, 0, 0.058))
    bolts(root, (0, 0, 0), 0.44, 0.18, 0.058, 0.008)
    return root


def build_board():
    root = group("RadioProcedureBoard")
    box(root, "Aged timber instruction board", (1.42, 0.78, 0.044), (0, 0, 0), WOOD, 0.013)
    box(root, "Painted instruction field", (1.32, 0.70, 0.008), (0, 0, 0.028), PAPER, 0.003)
    group("InstructionTextAnchor", root, (0, 0.32, 0.036))
    bolts(root, (0, 0, 0), 1.32, 0.68, 0.038, 0.009)
    return root


def build_room():
    root = group("RivetedObservationPost")
    # Interior is 9 x 8 metres. Broad 1.75m-high windows retain roof machinery.
    box(root, "Concrete tower shaft", (6.4, 30, 6), (0, -15.15, 0), CONCRETE, 0.06)
    box(root, "Floor structural slab", (9.6, 0.30, 8.6), (0, -0.15, 0), CONCRETE, 0.03)
    box(root, "Ceiling slab", (9.6, 0.22, 8.6), (0, 3.51, 0), CONCRETE, 0.025)
    box(root, "Rear solid bulkhead", (9.6, 3.4, 0.3), (0, 1.7, 4.15), CONCRETE, 0.02)
    for side in (-1, 1):
        box(root, "Side lower wall", (0.3, 0.9, 8.6), (side * 4.65, 0.45, 0), CONCRETE, 0.02)
        box(root, "Side upper wall", (0.3, 0.75, 8.6), (side * 4.65, 3.025, 0), CONCRETE, 0.02)
    box(root, "Front lower wall", (9.6, 0.9, 0.3), (0, 0.45, -4.15), CONCRETE, 0.02)
    box(root, "Front upper wall", (9.6, 0.75, 0.3), (0, 3.025, -4.15), CONCRETE, 0.02)
    for x in (-4.5, 4.5):
        for z in (-4.0, 4.0):
            box(root, "Steel corner column", (0.16, 3.4, 0.16), (x, 1.7, z), IRON, 0.018)
    for row in range(8):
        for col in range(9):
            box(root, "Pressed steel floor tile", (0.982, 0.022, 0.982), (-4 + col, 0.014, -3.5 + row), FLOOR, 0.006)
    for z in (-3.96, 3.96):
        for x in range(-4, 5):
            box(root, "Lower enamel wall panel", (0.98, 0.70, 0.04), (x, 0.43, z), OLIVE, 0.012)
            for sx in (-0.45, 0.45):
                rod(root, "Wall panel rivet", (x + sx, 0.13, z - 0.03), (x + sx, 0.13, z + 0.03), 0.009, STEEL, 8)
    for side in (-1, 1):
        for z in range(-3, 4):
            box(root, "Side enamel wall panel", (0.04, 0.70, 0.98), (side * 4.46, 0.43, z), OLIVE, 0.012)
        box(root, "Timber side window sill", (0.34, 0.065, 8.05), (side * 4.48, 0.9, 0), WOOD, 0.015)
        for z in (-2.7, 0, 2.7):
            box(root, "Steel window mullion", (0.055, 1.75, 0.065), (side * 4.52, 1.775, z), IRON, 0.007)
    box(root, "Timber front sill", (9.08, 0.065, 0.34), (0, 0.9, -3.99), WOOD, 0.015)
    for x in (-3, 0, 3):
        box(root, "Front mullion", (0.055, 1.75, 0.055), (x, 1.775, -4.02), IRON, 0.007)
    for x in (-3.2, 0, 3.2):
        box(root, "Deep ceiling rib", (0.12, 0.16, 8.05), (x, 3.30, 0), IRON, 0.012)
    for z in (-2.8, 0, 2.8):
        box(root, "Cross ceiling rib", (9.05, 0.09, 0.12), (0, 3.35, z), IRON, 0.009)
    for y in (2.78, 2.94, 3.10):
        tube(root, "Back wall service pipe", [(-4.4, y, 3.88), (-2.2, y, 3.88), (-2.0, y + 0.08, 3.88), (1.6, y + 0.08, 3.88)], 0.022, IRON)
        for x in (-3.6, -1.7, 0.3):
            rod(root, "Pipe coupling", (x - 0.025, y + 0.08, 3.88), (x + 0.025, y + 0.08, 3.88), 0.032, BRASS)
    for x in (-4.33, 4.33):
        tube(root, "Floor to ceiling riser", [(x, 0.08, 3.83), (x, 2.95, 3.83), (x, 3.13, 3.65), (x, 3.13, 1.4)], 0.037, IRON)
        for y in (0.3, 1.35, 2.5):
            rod(root, "Riser clamped union", (x, y - 0.025, 3.83), (x, y + 0.025, 3.83), 0.051, BRASS)
    tube(root, "Armoured ceiling cable", [(-4.0, 3.20, 3.77), (-4.0, 3.20, 0.3), (-0.1, 3.20, 0.3), (-0.1, 3.20, -3.5)], 0.019, RUBBER)
    box(root, "Ventilation box", (0.12, 0.36, 0.72), (-4.41, 2.99, -0.4), OLIVE, 0.023)
    for i in range(10):
        box(root, "Vent grille slat", (0.02, 0.018, 0.64), (-4.33, 2.84 + i * 0.03, -0.4), IRON, 0.003)
    box(root, "Sealed access hatch", (0.62, 1.22, 0.06), (-1.80, 0.65, 3.90), OLIVE, 0.022)
    for y in (0.16, 1.14):
        rod(root, "Hatch hinge", (-2.13, y, 3.86), (-2.13, y + 0.12, 3.86), 0.019, STEEL)
    handwheel(root, "Hatch locking wheel", (-1.77, 0.77, 3.84), 0.10, RED)
    for at in ((0, 3.05, 0.55), (-1.95, 3.13, 3.0), (1.95, 3.13, 3.0), (-2.5, 3.05, -1.6)):
        fixture = group("CagedLantern", root, at)
        rod(fixture, "Lantern crown", (0, 0.08, 0), (0, 0.14, 0), 0.13, IRON, 32)
        lens = ball(fixture, "Warm lantern glass", (0, 0, 0), (0.085, 0.13, 0.085), PAPER)
        lens.data.materials.clear()
        lens.data.materials.append(GLOW)
        del lens["atlas_palette"]
        for i in range(6):
            a = i * math.tau / 6
            rod(fixture, "Lantern guard", (math.cos(a) * 0.11, -0.14, math.sin(a) * 0.11), (math.cos(a) * 0.11, 0.1, math.sin(a) * 0.11), 0.008, IRON, 8)
        torus(fixture, "Lantern cage foot", (0, -0.14, 0), 0.11, 0.012, IRON, "y")
    for at in ((3.87, 0.23, 2.35), (3.87, 0.67, 2.35)):
        box(root, "Signal stores chest", (0.70, 0.43, 0.51), at, WOOD, 0.025)
        for x in (-0.25, 0.25):
            box(root, "Chest iron band", (0.04, 0.44, 0.53), (at[0] + x, at[1], at[2]), IRON, 0.007)
    return root


def roof(parent, width, length, rise, at, palette=IRON):
    x, y, z = at
    return mesh(parent, "Folded standing seam roof", [(x - width / 2, y, z - length / 2), (x + width / 2, y, z - length / 2), (x, y + rise, z - length / 2), (x - width / 2, y, z + length / 2), (x + width / 2, y, z + length / 2), (x, y + rise, z + length / 2)], [(0, 3, 5, 2), (2, 5, 4, 1), (0, 2, 1), (3, 4, 5), (0, 1, 4, 3)], palette, 0.02)


def build_barn():
    root = group("RedTimberBarn")
    box(root, "Stone barn plinth", (25, 0.9, 15), (0, 0.45, 0), CONCRETE, 0.2)
    box(root, "Timber clad barn", (24, 10.9, 14), (0, 6.25, 0), RED, 0.18)
    roof(root, 26, 16, 4.2, (0, 11.7, 0))
    for side in (-1, 1):
        for i in range(15):
            box(root, "Barn siding batten", (0.13, 10.6, 0.13), (-11.4 + i * 1.63, 6.2, side * 7.07), WOOD, 0.03)
    box(root, "Double sliding barn door", (8.4, 7.8, 0.19), (0, 4.7, 7.17), WOOD, 0.08)
    for side in (-1, 1):
        rod(root, "Door diagonal brace", (side * 0.2, 1.0, 7.31), (side * 3.9, 8.3, 7.31), 0.10, CREAM, 4)
        box(root, "White barn corner trim", (0.3, 10.8, 0.3), (side * 11.9, 6.25, 7.08), CREAM, 0.04)
    box(root, "Door runner", (10.1, 0.28, 0.36), (0, 8.86, 7.2), STEEL, 0.03)
    box(root, "Hay loft aperture", (3.1, 2.0, 0.15), (0, 11.4, 7.2), BAKELITE, 0.03)
    for i in range(9):
        rod(root, "Ridge standing seam", (-12.9 + i * 3.2, 11.75 + (1 - abs(-12.9 + i * 3.2) / 13) * 4.2, -8), (-12.9 + i * 3.2, 11.75 + (1 - abs(-12.9 + i * 3.2) / 13) * 4.2, 8), 0.045, STEEL, 6)
    return root


def build_church():
    root = group("StoneVillageChurch")
    box(root, "Church foundation", (17.5, 0.9, 31.5), (0, 0.45, 0), CONCRETE, 0.15)
    box(root, "Limestone nave", (16, 12, 30), (0, 6.8, 0), CREAM, 0.22)
    roof(root, 18, 32, 5.7, (0, 12.8, 0))
    box(root, "Bell tower", (7.7, 31, 7.7), (0, 16, -14), CONCRETE, 0.3)
    rod(root, "Octagonal spire", (0, 31.5, -14), (0, 44, -14), 5.3, IRON, 8, 0)
    rod(root, "Spire cross stem", (0, 43.8, -14), (0, 47, -14), 0.14, IRON, 8)
    rod(root, "Spire cross arm", (-1.0, 45.8, -14), (1.0, 45.8, -14), 0.13, IRON, 8)
    for side in (-1, 1):
        for z in (-10, -3, 4, 11):
            box(root, "Stone buttress", (0.9, 9.2, 1.15), (side * 8.15, 4.9, z), CONCRETE, 0.10)
            box(root, "Recessed arched nave window", (0.08, 3.3, 1.5), (side * 8.05, 8.5, z + 2.1), BLUE, 0.02)
        box(root, "Belfry louver opening", (0.07, 4.6, 2.7), (side * 3.88, 26.0, -14), BAKELITE, 0.02)
        for y in range(24, 29):
            box(root, "Belfry louver", (0.10, 0.18, 2.8), (side * 3.94, y, -14), WOOD, 0.02)
    box(root, "Recessed oak church door", (3.2, 5.6, 0.14), (0, 3.4, 15.08), WOOD, 0.10)
    for i in range(6):
        box(root, "Door strap ironwork", (2.9, 0.09, 0.04), (0, 1.0 + i * 0.83, 15.18), IRON, 0.02)
    box(root, "Church steps", (5.2, 0.4, 2.4), (0, 0.2, 16.1), CONCRETE, 0.10)
    return root


def build_bridge():
    root = group("RivetedSteelTrussBridge")
    box(root, "Bridge deck", (14, 1.2, 56), (0, 1.6, 0), CONCRETE, 0.12)
    for z in (-28, 28):
        box(root, "Bridge abutment", (17, 2.4, 5), (0, 1.2, z), CONCRETE, 0.14)
    for side in (-1, 1):
        for y in (2.5, 7.4):
            box(root, "Truss longitudinal girder", (0.35, 0.40, 54), (side * 6.6, y, 0), IRON, 0.04)
        for i in range(7):
            z = -26 + i * 8.65
            box(root, "Truss vertical", (0.37, 4.9, 0.37), (side * 6.6, 4.95, z), OLIVE, 0.04)
            if i < 6:
                rod(root, "Diagonal box brace", (side * 6.6, 2.5, z), (side * 6.6, 7.4, z + 8.65), 0.17, OLIVE, 4)
        for i in range(13):
            z = -26 + i * 4.32
            box(root, "Riveted gusset", (0.06, 0.9, 0.9), (side * 6.85, 2.7, z), IRON, 0.05)
    return root


def build_water_tower():
    root = group("BracedWaterTower")
    for x in (-4.2, 4.2):
        for z in (-4.2, 4.2):
            rod(root, "Splayed structural leg", (x * 1.3, 0, z * 1.3), (x, 24, z), 0.32, IRON, 8)
            box(root, "Tower foundation shoe", (1.8, 0.6, 1.8), (x * 1.3, 0.3, z * 1.3), CONCRETE, 0.08)
    for y in (6, 13, 20):
        for side in (-1, 1):
            rod(root, "Lattice diagonal", (-4.5, y - 5.5, side * 4.5), (4.5, y + 1, side * 4.5), 0.12, IRON, 8)
            rod(root, "Lattice diagonal", (side * 4.5, y - 5.5, -4.5), (side * 4.5, y + 1, 4.5), 0.12, IRON, 8)
    rod(root, "Riveted cylindrical water tank", (0, 23, 0), (0, 31.2, 0), 7, STEEL, 48)
    rod(root, "Conical tank roof", (0, 31.2, 0), (0, 33.2, 0), 7.3, IRON, 48, 0.7)
    for y in (23.3, 27, 30.9):
        torus(root, "Tank hoop seam", (0, y, 0), 7.03, 0.11, IRON, "y")
    for y in range(1, 25):
        rod(root, "Access ladder rung", (-0.55, y, 4.8), (0.55, y, 4.8), 0.07, IRON, 8)
    rod(root, "Ladder rail", (-0.65, 0, 4.8), (-0.65, 25, 4.8), 0.10, IRON, 8)
    rod(root, "Ladder rail", (0.65, 0, 4.8), (0.65, 25, 4.8), 0.10, IRON, 8)
    return root


def build_factory():
    root = group("BrickRiverWorks")
    box(root, "Brick factory walls", (50, 11, 30), (28, 5.5, 0), RUST, 0.22)
    for x in (12, 28, 44):
        roof(root, 17, 32, 3.8, (x, 11, 0))
    for x in range(8, 51, 7):
        box(root, "Factory window", (3.5, 3.8, 0.12), (x, 6.5, 15.1), BLUE, 0.02)
        box(root, "Factory window mullion", (0.1, 3.9, 0.16), (x, 6.5, 15.2), IRON, 0.02)
    rod(root, "Tapered brick chimney", (0, 0, 0), (0, 54, 0), 3.7, RUST, 32, 2.7)
    for y in (3, 18, 35, 50, 54):
        torus(root, "Chimney iron band", (0, y, 0), 3.7 - y / 54, 0.17, IRON, "y")
    rod(root, "Dark chimney bore", (0, 54.01, 0), (0, 54.1, 0), 2.35, BAKELITE, 32)
    return root


def build_farm():
    root = group("WhiteFarmstead")
    box(root, "White plaster house", (20, 8, 12), (0, 4, 0), CREAM, 0.16)
    roof(root, 22, 14, 4.2, (0, 8, 0), RUST)
    box(root, "House chimney", (1.5, 5, 1.8), (6, 10.5, 0), RUST, 0.08)
    for x in (-6, 6):
        box(root, "Blue shuttered window", (2, 2.5, 0.1), (x, 4.8, 6.1), BLUE, 0.04)
        for side in (-1, 1):
            box(root, "Timber shutter", (0.8, 2.7, 0.12), (x + side * 1.5, 4.8, 6.15), OLIVE, 0.05)
    box(root, "Oak farmhouse door", (2, 3.4, 0.14), (0, 1.7, 6.1), WOOD, 0.07)
    box(root, "Outbuilding walls", (10, 5.5, 10), (23, 2.75, 6), WOOD, 0.1)
    roof(root, 12, 12, 2.8, (23, 5.5, 6), IRON)
    return root


def wheel(parent, x, y, z, radius=0.51):
    rod(parent, "Tyre", (x - 0.17, y, z), (x + 0.17, y, z), radius, RUBBER, 32)
    rod(parent, "Pressed wheel hub", (x - 0.18, y, z), (x + 0.18, y, z), radius * 0.64, IRON, 24)
    for i in range(6):
        a = i * math.tau / 6
        rod(parent, "Wheel hub bolt", (x - 0.19, y + math.sin(a) * radius * 0.38, z + math.cos(a) * radius * 0.38), (x + 0.19, y + math.sin(a) * radius * 0.38, z + math.cos(a) * radius * 0.38), 0.025, STEEL, 6)


def build_truck():
    root = group("SixWheelFieldTruck")
    box(root, "Ladder chassis", (2.18, 0.24, 6.4), (0, 0.72, 0), IRON, 0.04)
    box(root, "Cargo bed", (2.55, 0.27, 3.9), (0, 1.13, 1.1), WOOD, 0.04)
    # Chamfered hood/cab with sloped windshield, not stacked cube silhouettes.
    box(root, "Truck engine bonnet", (1.82, 0.62, 1.50), (0, 1.42, -2.39), OLIVE, 0.14)
    mesh(root, "Chamfered steel driving cab", [(-1.16, 1.05, -2.0), (1.16, 1.05, -2.0), (-1.12, 2.64, -1.8), (1.12, 2.64, -1.8), (-1.12, 2.72, -0.56), (1.12, 2.72, -0.56), (-1.16, 1.05, -0.5), (1.16, 1.05, -0.5)], [(0, 1, 3, 2), (2, 3, 5, 4), (4, 5, 7, 6), (0, 2, 4, 6), (1, 7, 5, 3), (0, 6, 7, 1)], OLIVE, 0.055)
    box(root, "Sloping windscreen", (1.97, 0.59, 0.035), (0, 2.25, -1.88), BLUE, 0.015, (0.13, 0, 0))
    box(root, "Windscreen central bar", (0.065, 0.65, 0.06), (0, 2.25, -1.91), IRON, 0.008)
    for side in (-1, 1):
        box(root, "Cab side window", (0.022, 0.67, 0.92), (side * 1.14, 2.22, -1.12), BLUE, 0.009)
        box(root, "Cab door seam", (0.03, 0.65, 0.025), (side * 1.18, 1.52, -0.61), IRON, 0.003)
        rod(root, "Door handle", (side * 1.20, 1.91, -0.92), (side * 1.20, 1.91, -0.71), 0.025, STEEL)
        for z in (-2.12, 1.17, 2.41):
            wheel(root, side * 1.17, 0.55, z)
        box(root, "Front mudguard", (0.36, 0.14, 1.56), (side * 1.16, 1.15, -2.12), OLIVE, 0.06)
        box(root, "Cab step", (0.42, 0.12, 0.86), (side * 1.2, 0.80, -0.89), IRON, 0.025)
    box(root, "Radiator grille recess", (1.34, 0.54, 0.04), (0, 1.43, -3.16), IRON, 0.025)
    for i in range(10):
        box(root, "Radiator grille bar", (0.035, 0.48, 0.05), (-0.58 + i * 0.13, 1.43, -3.20), STEEL, 0.007)
    for x in (-0.84, 0.84):
        rod(root, "Headlight pod", (x, 1.54, -3.0), (x, 1.54, -3.20), 0.17, IRON, 32)
        rod(root, "Headlamp lens", (x, 1.54, -3.21), (x, 1.54, -3.22), 0.139, CREAM, 32)
    box(root, "Steel front bumper", (2.55, 0.20, 0.20), (0, 0.87, -3.28), STEEL, 0.035)
    # Loafted canvas canopy, with visible sewn ribs and rolled rear flap.
    profile = [(-1.25, 1.25), (-1.25, 2.12), (-0.88, 2.88), (0, 3.15), (0.88, 2.88), (1.25, 2.12), (1.25, 1.25)]
    verts = [(x, y, z) for z in (-0.45, 3.05) for x, y in profile]
    faces = [(i, i + 1, i + 8, i + 7) for i in range(6)] + [tuple(range(6, -1, -1)), tuple(range(7, 14)), (6, 13, 7, 0)]
    mesh(root, "Sewn canvas cargo tilt", verts, faces, CANVAS, 0.025)
    for z in (-0.42, 0.44, 1.30, 2.16, 3.0):
        tube(root, "Canvas stitched hoop", [(x * 1.005, y + 0.012, z) for x, y in profile], 0.018, LEATHER)
    return root


def build_tank():
    root = group("RivetedMediumTank")
    box(root, "Sloped lower hull", (3.0, 0.92, 5.9), (0, 1.04, 0), OLIVE, 0.22)
    mesh(root, "Sloped glacis and hull shoulders", [(-1.75, 0.95, -3.2), (1.75, 0.95, -3.2), (-1.30, 1.82, -2.38), (1.30, 1.82, -2.38), (-1.30, 1.82, 2.35), (1.30, 1.82, 2.35), (-1.75, 0.95, 3.0), (1.75, 0.95, 3.0)], [(0, 1, 3, 2), (2, 3, 5, 4), (4, 5, 7, 6), (0, 2, 4, 6), (1, 7, 5, 3), (0, 6, 7, 1)], OLIVE, 0.07)
    for side in (-1, 1):
        box(root, "Track run", (0.66, 1.10, 6.35), (side * 1.59, 0.73, 0), RUBBER, 0.20)
        for z in (-2.45, -1.47, -0.49, 0.49, 1.47, 2.45):
            wheel(root, side * 1.77, 0.72, z, 0.45)
        for i in range(28):
            z = -3.01 + i * 0.224
            box(root, "Cast track shoe", (0.73, 0.07, 0.13), (side * 1.59, 1.30, z), IRON, 0.014)
        box(root, "Track guard", (0.78, 0.13, 6.52), (side * 1.58, 1.45, 0), OLIVE, 0.035)
    rod(root, "Turret race", (0, 1.74, -0.10), (0, 1.94, -0.10), 1.18, IRON, 40)
    ball(root, "Cast turret shell", (0, 2.19, -0.10), (1.15, 0.61, 1.52), OLIVE, 32)
    rod(root, "Commander's hatch", (0.22, 2.65, 0.12), (0.22, 2.85, 0.12), 0.38, OLIVE, 32)
    rod(root, "Gun mantlet", (0, 2.21, -1.15), (0, 2.21, -1.76), 0.34, IRON, 32)
    rod(root, "Tapered cannon tube", (0, 2.21, -1.60), (0, 2.21, -5.3), 0.12, OLIVE, 24, 0.075)
    rod(root, "Muzzle collar", (0, 2.21, -5.2), (0, 2.21, -5.42), 0.105, IRON, 24)
    rod(root, "Radio whip antenna", (0.68, 2.55, 0.83), (0.68, 4.5, 0.83), 0.011, IRON, 8)
    return root


def build_bunker():
    root = group("ConcretePillbox")
    box(root, "Heavy concrete bunker", (8, 2.7, 8), (0, 1.35, 0), CONCRETE, 0.28)
    box(root, "Overhanging reinforced roof", (8.7, 0.67, 8.7), (0, 2.95, 0), CONCRETE, 0.20)
    box(root, "Shadowed firing aperture", (5.5, 0.55, 0.10), (0, 1.79, -4.05), BAKELITE, 0.04)
    for i in range(8):
        ball(root, "Sandbag berm", (-3.3 + i * 0.95, 0.45, -4.5), (0.61, 0.34, 0.37), CANVAS, 12)
    return root


def build_infantry():
    root = group("FieldTrenchSection")
    box(root, "Revetment earth", (9, 0.55, 1.7), (0, 0.275, 0), WOOD, 0.14)
    for i in range(10):
        ball(root, "Sandbag parapet", (-4.1 + i * 0.91, 0.66, 0), (0.59, 0.29, 0.34), CANVAS, 12)
    for x in (-3, -1, 1, 3):
        rod(root, "Field uniform torso", (x, 0.3, 1.1), (x, 1.12, 1.1), 0.21, OLIVE, 12)
        ball(root, "Steel helmet", (x, 1.43, 1.1), (0.27, 0.17, 0.26), IRON, 12)
        ball(root, "Head silhouette", (x, 1.25, 1.1), (0.16, 0.20, 0.16), CANVAS, 12)
        rod(root, "Soldier arm", (x - 0.2, 0.94, 1.1), (x - 0.29, 0.73, 0.74), 0.08, OLIVE, 8)
        rod(root, "Rifle silhouette", (x - 0.3, 0.7, 0.70), (x - 0.3, 1.3, 0.5), 0.035, IRON, 8)
    return root


def build_panel():
    root = group("RecognitionPanel")
    # Yellow cloth is a distinct material, with a shaped mesh and weighted edge.
    mat = bpy.data.materials.new("Friendly air recognition yellow")
    mat.diffuse_color = (0.95, 0.76, 0.07, 1)
    verts = [(x, 0.1 + math.sin(x * 1.7 + z) * 0.025, z) for z in (-1.5, 0, 1.5) for x in (-2.5, 0, 2.5)]
    obj = mesh(root, "Yellow recognition cloth", verts, [(0, 3, 4, 1), (1, 4, 5, 2), (3, 6, 7, 4), (4, 7, 8, 5)], PAPER, 0)
    obj.data.materials.clear()
    obj.data.materials.append(mat)
    del obj["atlas_palette"]
    return root


def build_tree():
    root = group("WindBentBroadleaf")
    rod(root, "Tapered bent trunk", (0, 0, 0), (0.3, 7, -0.25), 0.60, WOOD, 10, 0.20)
    for i in range(7):
        a = i * 2.399
        tip = (math.cos(a) * 2.2, 7 + RNG.random() * 3.0, math.sin(a) * 2.2)
        rod(root, "Crown bough", (0.2, 4.0 + i * 0.3, 0), tip, 0.18, WOOD, 8, 0.06)
        bpy.ops.mesh.primitive_ico_sphere_add(subdivisions=2, radius=1, location=p(tip))
        obj = bpy.context.object
        obj.name = "Sculpted broadleaf crown"
        obj.scale = (2.7, 2.4, 2.1)
        bpy.ops.object.transform_apply(location=False, rotation=False, scale=True)
        for vertex in obj.data.vertices:
            vertex.co *= RNG.uniform(0.88, 1.12)
        finish(obj, root, OLIVE if i % 3 else CANVAS, 0)
    return root


def loft(parent, name, sections, palette, segments=24):
    """Edited radial profile along Godot Z, useful for fuselage/canopy shells."""
    verts = [(math.cos(i * math.tau / segments) * rx, y + math.sin(i * math.tau / segments) * ry, z) for z, y, rx, ry in sections for i in range(segments)]
    faces = []
    for row in range(len(sections) - 1):
        for i in range(segments):
            j = (i + 1) % segments
            faces.append((row * segments + i, row * segments + j, (row + 1) * segments + j, (row + 1) * segments + i))
    faces += [tuple(range(segments - 1, -1, -1)), tuple((len(sections) - 1) * segments + i for i in range(segments))]
    return mesh(parent, name, verts, faces, palette, 0.012)


def build_aircraft():
    root = group("RadialEngineStrikeAircraft")
    loft(root, "Edited tapered monocoque fuselage", [(-5.6, 0, 0.47, 0.5), (-4.3, 0, 0.71, 0.75), (-1.8, 0, 0.75, 0.77), (1.5, -0.05, 0.49, 0.59), (4.4, 0.05, 0.19, 0.31), (5.4, 0.10, 0.05, 0.10)], OLIVE, 32)
    # A formed wing airfoil, tapered in plan and in thickness at the tips.
    for side in (-1, 1):
        verts = [(side * x, y, z) for x, y, z in [(0.4, 0, -2.0), (6.8, 0.22, -0.95), (7.2, 0.22, -0.1), (6.75, 0.22, 0.8), (0.4, 0, 1.0), (0.4, -0.20, -1.5), (6.8, 0.10, -0.4), (0.4, -0.20, 0.7)]]
        mesh(root, "Tapered stressed skin wing", verts, [(0, 1, 2, 3, 4), (5, 7, 6), (0, 5, 6, 1), (1, 6, 2), (2, 6, 3), (3, 6, 7, 4), (0, 4, 7, 5)], OLIVE, 0.025)
        box(root, "Wing recognition stripe", (0.66, 0.025, 1.18), (side * 4.9, 0.235, 0), CREAM, 0.008)
        box(root, "Aileron hinge line", (3.0, 0.012, 0.025), (side * 5.1, 0.245, 0.73), IRON, 0)
    loft(root, "Framed cockpit canopy", [(-2.2, 0.65, 0.02, 0.02), (-1.6, 0.88, 0.48, 0.43), (0.2, 0.83, 0.37, 0.39), (1.1, 0.57, 0.02, 0.02)], BLUE, 12)
    for z in (-1.55, -0.55, 0.25):
        tube(root, "Cockpit canopy frame", [(-0.43, 0.76, z), (-0.31, 1.17, z), (0, 1.28, z), (0.31, 1.17, z), (0.43, 0.76, z)], 0.035, IRON)
    rod(root, "Radial engine cowling", (0, 0, -5.85), (0, 0, -4.55), 0.78, IRON, 40)
    for i in range(9):
        a = i * math.tau / 9
        rod(root, "Radial engine cylinder", (math.cos(a) * 0.27, math.sin(a) * 0.27, -5.91), (math.cos(a) * 0.63, math.sin(a) * 0.63, -5.91), 0.12, STEEL, 12)
    rod(root, "Propeller hub", (0, 0, -5.94), (0, 0, -6.35), 0.22, BRASS, 24, 0.07)
    for i in range(3):
        a = i * math.tau / 3
        blade = mesh(root, "Shaped propeller blade", [(-0.09, 0.12, -6.1), (0.02, 1.72, -6.06), (0.18, 1.92, -6.03), (0.30, 1.4, -6.10), (0.12, 0.12, -6.14)], [(0, 1, 2, 3, 4)], BAKELITE, 0)
        blade.rotation_euler.y = a
    mesh(root, "Vertical tail fin", [(-0.08, 0.1, 3.8), (-0.08, 2.0, 4.6), (-0.08, 2.2, 5.0), (-0.08, 0.0, 5.4), (0.08, 0.1, 3.8), (0.08, 2.0, 4.6), (0.08, 2.2, 5.0), (0.08, 0, 5.4)], [(0, 1, 2, 3), (4, 7, 6, 5), (0, 4, 5, 1), (1, 5, 6, 2), (2, 6, 7, 3), (3, 7, 4, 0)], OLIVE, 0.03)
    box(root, "Horizontal tailplane", (4.6, 0.12, 1.3), (0, 0.22, 4.3), OLIVE, 0.16)
    return root


def prepare_mesh(obj):
    bpy.ops.object.select_all(action="DESELECT")
    obj.select_set(True)
    bpy.context.view_layer.objects.active = obj
    for modifier in list(obj.modifiers):
        bpy.ops.object.modifier_apply(modifier=modifier.name)
    if "atlas_palette" not in obj:
        return
    if not obj.data.uv_layers:
        uv = obj.data.uv_layers.new(name="Workshop UV")
        for poly in obj.data.polygons:
            normal = poly.normal
            axis = max(range(3), key=lambda i: abs(normal[i]))
            for loop_index in poly.loop_indices:
                co = obj.data.vertices[obj.data.loops[loop_index].vertex_index].co
                u, v = (co.y, co.z) if axis == 0 else (co.x, co.z) if axis == 1 else (co.x, co.y)
                uv.data[loop_index].uv = ((u * 1.7) % 1, (v * 1.7) % 1)
    uv = obj.data.uv_layers.active
    # Blender joins UV layers by name. Every atlas surface must share this
    # layer, otherwise edited profiles receive zero-filled primitive UVs.
    uv.name = "UVMap"
    for poly in obj.data.polygons:
        tile = poly.material_index
        for loop_index in poly.loop_indices:
            u, v = uv.data[loop_index].uv
            # A little border prevents neighboring atlas tiles bleeding in mipmaps.
            uv.data[loop_index].uv = ((tile % 4 + 0.025 + min(1, max(0, u)) * 0.95) / 4,
                                      (3 - tile // 4 + 0.025 + min(1, max(0, v)) * 0.95) / 4)
        poly.material_index = 0
    obj.data.materials.clear()
    obj.data.materials.append(ATLAS)


def descendants(root):
    for child in root.children:
        yield child
        yield from descendants(child)


def dynamic_ancestor(obj, root):
    current = obj
    while current is not None and current != root:
        if current.get("dynamic_part"):
            return current
        current = current.parent
    return root


def share_glb_textures(filepath: Path) -> None:
    """Keep edited mesh data in GLB; reference one copy of each original map.

    Blender embeds textures in every GLB by default. External glTF image URIs
    let Godot reuse the same imported texture and avoid 24 duplicated atlases.
    """
    raw = filepath.read_bytes()
    json_size, json_kind = struct.unpack_from("<II", raw, 12)
    assert json_kind == 0x4E4F534A
    document = json.loads(raw[20:20 + json_size])
    bin_size, bin_kind = struct.unpack_from("<II", raw, 20 + json_size)
    assert bin_kind == 0x004E4942
    binary = raw[28 + json_size:28 + json_size + bin_size]
    views = document["bufferViews"]
    image_views = set()
    for image in document.get("images", []):
        view_index = image.pop("bufferView")
        image_views.add(view_index)
        view = views[view_index]
        offset = view.get("byteOffset", 0)
        content = binary[offset:offset + view["byteLength"]]
        filename = image["name"] + ".png"
        if filename in SHARED_IMAGES:
            assert SHARED_IMAGES[filename] == content, filename
        else:
            SHARED_IMAGES[filename] = content
            (TEXTURES / filename).write_bytes(content)
        image["uri"] = "../textures/" + filename
    packed = bytearray()
    retained = []
    remap = {}
    for index, view in enumerate(views):
        if index in image_views:
            continue
        while len(packed) % 4:
            packed.append(0)
        remap[index] = len(retained)
        offset = view.get("byteOffset", 0)
        replacement = dict(view, byteOffset=len(packed))
        packed.extend(binary[offset:offset + view["byteLength"]])
        retained.append(replacement)
    for accessor in document.get("accessors", []):
        if "bufferView" in accessor:
            accessor["bufferView"] = remap[accessor["bufferView"]]
        for sparse in accessor.get("sparse", {}).values():
            if isinstance(sparse, dict) and "bufferView" in sparse:
                sparse["bufferView"] = remap[sparse["bufferView"]]
    document["bufferViews"] = retained
    document["buffers"][0]["byteLength"] = len(packed)
    for node in document.get("nodes", []):
        # Blender names objects uniquely across the editable gallery, while
        # each exported model has its own independent semantic anchors.
        if "name" in node:
            node["name"] = re.sub(r"\.\d{3,}$", "", node["name"])
    encoded = json.dumps(document, separators=(",", ":")).encode()
    encoded += b" " * (-len(encoded) % 4)
    packed.extend(b"\0" * (-len(packed) % 4))
    total = 12 + 8 + len(encoded) + 8 + len(packed)
    filepath.write_bytes(struct.pack("<III", 0x46546C67, 2, total)
                         + struct.pack("<II", len(encoded), json_kind) + encoded
                         + struct.pack("<II", len(packed), bin_kind) + packed)


def export_model(name: str, builder):
    bpy.ops.object.select_all(action="DESELECT")
    root = builder()
    root.name = name
    for obj in list(descendants(root)):
        if obj.type == "MESH":
            prepare_mesh(obj)
    # Join edited parts by material and moving pivot. All variation lives in UVs.
    buckets = {}
    for obj in list(descendants(root)):
        if obj.type == "MESH" and obj.data.materials and not obj.get("dynamic_part"):
            anchor = dynamic_ancestor(obj, root)
            key = (anchor, obj.data.materials[0])
            buckets.setdefault(key, []).append(obj)
    for (anchor, material), objects in buckets.items():
        if len(objects) < 2:
            continue
        bpy.ops.object.select_all(action="DESELECT")
        for obj in objects:
            obj.select_set(True)
        bpy.context.view_layer.objects.active = objects[0]
        bpy.ops.object.join()
        merged = bpy.context.object
        merged.name = "AuthoredSurface" if anchor == root else anchor.name + "Surface"
        world = merged.matrix_world.copy()
        merged.parent = anchor
        merged.matrix_world = world
    bpy.ops.object.select_all(action="DESELECT")
    root.select_set(True)
    for obj in descendants(root):
        obj.select_set(True)
    bpy.context.view_layer.objects.active = root
    filepath = MODELS / (name + ".glb")
    bpy.ops.export_scene.gltf(filepath=str(filepath), export_format="GLB", use_selection=True,
                              export_apply=True, export_texcoords=True, export_normals=True,
                              export_yup=True, export_extras=False, export_cameras=False,
                              export_lights=False, export_animations=False)
    share_glb_textures(filepath)
    print("AUTHORED MODEL:", filepath.name, filepath.stat().st_size)
    ROOTS.append(root)


def main():
    for directory in (MODELS, TEXTURES, SOURCE):
        directory.mkdir(parents=True, exist_ok=True)
    bpy.ops.object.select_all(action="SELECT")
    bpy.ops.object.delete(use_global=False)
    make_textures()
    make_materials()
    builders = {
        "radio": build_radio, "map_table": build_table,
        "portable_rangefinder": build_portable_rangefinder, "rangefinder_tripod": build_rangefinder_tripod, "binoculars": build_binoculars,
        "wall_teleprinter": build_printer, "card_printer": build_card_printer, "wind_instruments": build_wind,
        "compass": build_compass, "handboard": build_handboard, "smoke_projector": build_launcher,
        "mission_clock": build_clock, "radio_procedure_board": build_board,
        "tower_room": build_room, "barn": build_barn, "church": build_church,
        "bridge": build_bridge, "water_tower": build_water_tower,
        "factory": build_factory, "farm": build_farm, "truck": build_truck,
        "tank": build_tank, "bunker": build_bunker, "infantry": build_infantry,
        "recognition_panel": build_panel, "tree": build_tree, "aircraft": build_aircraft,
    }
    for name, builder in builders.items():
        export_model(name, builder)
    # Save the actual editable workshop as a tidy collection gallery.
    for index, root in enumerate(ROOTS):
        root.location += Vector(((index % 6) * 75.0, (index // 6) * 85.0, 0))
    for image in bpy.data.images:
        if image.filepath and image.source == "FILE":
            image.pack()
    bpy.context.preferences.filepaths.save_version = 0
    bpy.ops.wm.save_as_mainfile(filepath=str(SOURCE / "talk_on_workshop.blend"), compress=True)
    # Remove only obsolete Godot-extracted copies from previous embedded builds.
    for image in MODELS.glob("*.png"):
        if any(image.stem.endswith("_" + Path(name).stem) for name in SHARED_IMAGES):
            image.unlink()
            image.with_suffix(".png.import").unlink(missing_ok=True)
    print("BLENDER ASSET BUILD COMPLETE")


if __name__ == "__main__":
    if "--refresh-instruments" in sys.argv:
        refresh_instrument_art()
    else:
        main()
