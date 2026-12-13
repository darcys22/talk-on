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
    clock_face_image().save(TEXTURES / "clock_face.png", optimize=True)
    reference_card_stock_image().save(TEXTURES / "reference_card_stock.png", optimize=True)
    room_plaster_image().save(TEXTURES / "room_plaster.png", optimize=True)
    ridge_albedo_image().save(TEXTURES / "ridge_albedo.png", optimize=True)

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


def ridge_albedo_image() -> Image.Image:
    """Natural terrain atlas: cloud, soil and mineral grain without paint chips."""
    size, tile = 512, 128
    image = np.zeros((size, size, 3), dtype=np.uint8)
    rng = np.random.default_rng(27189)
    colors = {OLIVE: (66, 87, 76), CANVAS: (91, 109, 90), CONCRETE: (119, 125, 121)}
    for index in range(16):
        color = colors.get(index, (100, 113, 101))
        cloud = Image.fromarray(rng.integers(0, 255, (tile, tile), dtype=np.uint8)).filter(ImageFilter.GaussianBlur(10))
        noise = (np.asarray(cloud).astype(float) - 127) * 0.6 + rng.normal(0, 1.15, (tile, tile))
        pixels = np.clip(np.asarray(color)[None, None, :] + noise[..., None], 0, 255).astype(np.uint8)
        x, y = (index % 4) * tile, (index // 4) * tile
        image[y:y + tile, x:x + tile] = pixels
    return Image.fromarray(image)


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
    global ATLAS, FACES, CHART, COMPASS, CLOCK, RIDGE, CARD_STOCK, ROOM_PLASTER, GLASS, GLOW, SKIN, TEMP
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
    CLOCK = image_material("Original field-clock enamel dial", "clock_face.png", 0.65)
    CARD_STOCK = image_material("Original unbleached reference-card stock", "reference_card_stock.png", 0.94)
    ROOM_PLASTER = image_material("Original weathered observation-post plaster", "room_plaster.png", 0.95)
    ROOM_PLASTER.node_tree.nodes.get("Principled BSDF").inputs["Specular IOR Level"].default_value = 0.18
    RIDGE = image_material("Weathered valley rock and grass", "ridge_albedo.png", 0.98)
    RIDGE.node_tree.nodes.get("Principled BSDF").inputs["Metallic"].default_value = 0.0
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
    SKIN = bpy.data.materials.new("Hand-painted warm field-operator skin")
    SKIN.use_nodes = True
    skin = SKIN.node_tree.nodes.get("Principled BSDF")
    skin.inputs["Base Color"].default_value = (0.47, 0.285, 0.17, 1)
    skin.inputs["Roughness"].default_value = 0.77
    skin.inputs["Subsurface Weight"].default_value = 0.08
    skin.inputs["Specular IOR Level"].default_value = 0.22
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


def plaque(parent, value, at, width, height=0.06, large=False):
    box(parent, "Riveted enamel plaque", (width, height, 0.012), at, IRON, 0.005)
    lines = value.splitlines() or [""]
    longest = max(1, max(len(line) for line in lines))
    if large:
        # Size against actual line count and uppercase glyph proportions, not
        # the combined string length including newline characters.
        size = min(height * 0.85 / (0.75 + len(lines) - 1), width * 0.90 / (longest * 0.58), 0.075)
    else:
        size = min(height * 0.40 / len(lines), width / longest * 1.25)
    label(parent, value, (at[0], at[1], at[2] + 0.008), size)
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


def gauge(parent, name, at, radius, tile=0, needle_name=None, material=None):
    rod(parent, "Cast instrument cup", (at[0], at[1], at[2] - 0.045), (at[0], at[1], at[2]), radius * 1.1, OLIVE, 48)
    torus(parent, "Machined gauge bezel", at, radius * 1.02, radius * 0.075)
    face_disc(parent, name + " printed face", (at[0], at[1], at[2] + 0.006), radius * 0.95, tile, material=material)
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



def radio_lever_material():
    """Bake a readable aged-metal palette without changing shared game textures."""
    color=np.asarray(Image.open(TEXTURES/"workshop_albedo.png").convert("RGB")).copy()
    orm=np.asarray(Image.open(TEXTURES/"workshop_orm.png").convert("RGB")).copy()
    targets={OLIVE:(103,119,101),IRON:(77,83,76),BAKELITE:(42,41,36),RED:(165,52,37)}
    for index,target in targets.items():
        x,y=(index%4)*TILE,(index//4)*TILE
        variation=color[y:y+TILE,x:x+TILE].astype(float)-np.asarray(PALETTE[index])
        color[y:y+TILE,x:x+TILE]=np.clip(np.asarray(target)+variation,0,255).astype(np.uint8)
        if index in (RED,BAKELITE):
            orm[y:y+TILE,x:x+TILE,1]=108
            orm[y:y+TILE,x:x+TILE,2]=0
        elif index==IRON:
            orm[y:y+TILE,x:x+TILE,1]=135
            orm[y:y+TILE,x:x+TILE,2]=95
    Image.fromarray(color).save(TEXTURES/"radio_lever_albedo.png",optimize=True)
    Image.fromarray(orm).save(TEXTURES/"radio_lever_orm.png",optimize=True)
    material=ATLAS.copy()
    material.name="Machined radio switch castings and oxblood bakelite"
    for node in material.node_tree.nodes:
        if node.type!="TEX_IMAGE" or node.image is None: continue
        if Path(node.image.filepath).name=="workshop_albedo.png":
            node.image=bpy.data.images.load(str(TEXTURES/"radio_lever_albedo.png"),check_existing=True)
            node.image.reload()
        elif Path(node.image.filepath).name=="workshop_orm.png":
            node.image=bpy.data.images.load(str(TEXTURES/"radio_lever_orm.png"),check_existing=True)
            node.image.reload()
            node.image.colorspace_settings.name="Non-Color"
    return material


def mark_radio_lever_parts(previous):
    for obj in set(bpy.data.objects)-previous:
        if obj.type=="MESH" and "atlas_palette" in obj: obj["radio_lever"]=True


def octagonal_switch_gate(parent, name, at, width, height, slot_width, slot_height):
    """A cast escutcheon with a genuine deep, chamfered travel opening."""
    def outline(w,h,c):
        return [(-w/2+c,-h/2),(w/2-c,-h/2),(w/2,-h/2+c),
                (w/2,h/2-c),(w/2-c,h/2),(-w/2+c,h/2),
                (-w/2,h/2-c),(-w/2,-h/2+c)]
    outer=outline(width,height,min(width,height)*.13)
    inner=outline(slot_width,slot_height,slot_width*.27)
    x,y,z=at
    vertices=[]
    for depth in (-.050,.005):
        for ring in (outer,inner):
            vertices.extend((x+u,y+v,z+depth) for u,v in ring)
    faces=[]
    for i in range(8):
        j=(i+1)%8
        faces.extend([(i,j,8+j,8+i),(16+i,24+i,24+j,16+j),
                      (i,16+i,16+j,j),(8+i,8+j,24+j,24+i)])
    mesh(parent,name+" hollow cast travel escutcheon",vertices,faces,OLIVE,.003)
    # A dark well behind the opening, rather than paint pretending to be a slot.
    box(parent,name+" deep enclosed travel well",(slot_width+.015,slot_height+.016,.012),
        (x,y,z-.058),BAKELITE,.006)
    # Distinct thin steel lining catches light on the real octagonal opening.
    vertices=[]
    for depth in (.006,.011):
        for ring in (outline(slot_width+.013,slot_height+.013,slot_width*.27+.005),inner):
            vertices.extend((x+u,y+v,z+depth) for u,v in ring)
    mesh(parent,name+" polished opening lip",vertices,faces,STEEL,.001)
    bolts(parent,(x,y,0),width-.035,height-.035,z+.009,.009 if width>.2 else .006)


def forged_lever_blade(parent, name, width, length):
    # Broad forged web, with shouldered root and a swept neck beneath the grip.
    profile=[(-.021,-.016),(.021,-.016),(.027,.012),(.022,length*.30),
             (.012,length*.49),(.017,length*.73),(.030,length*.90),
             (.025,length),(-.025,length),(-.030,length*.90),
             (-.017,length*.73),(-.012,length*.49),(-.022,length*.30),(-.027,.012)]
    vertices=[(x,y,z) for x in (-width/2,width/2) for y,z in profile]
    count=len(profile)
    faces=[tuple(range(count-1,-1,-1)),tuple(range(count,count*2))]
    faces.extend((i,(i+1)%count,(i+1)%count+count,i+count) for i in range(count))
    mesh(parent,name,vertices,faces,STEEL,.003)


def lathed_grip(parent, name, center_z, profile, palette, bore=.007):
    """A turned grip with real axial end bores and stepped, radiused shoulders."""
    segments=40
    vertices=[]
    for x,radius in profile:
        for i in range(segments):
            angle=i*math.tau/segments
            vertices.append((x,math.sin(angle)*radius,center_z+math.cos(angle)*radius))
    for x in (profile[0][0],profile[-1][0]):
        for i in range(segments):
            angle=i*math.tau/segments
            vertices.append((x,math.sin(angle)*bore,center_z+math.cos(angle)*bore))
    rings=len(profile)
    faces=[]
    for row in range(rings-1):
        for i in range(segments):
            j=(i+1)%segments
            faces.append((row*segments+i,row*segments+j,(row+1)*segments+j,(row+1)*segments+i))
    for i in range(segments):
        j=(i+1)%segments
        left,right=rings*segments,(rings+1)*segments
        faces.extend([(i,left+i,left+j,j),
                      ((rings-1)*segments+i,(rings-1)*segments+j,right+j,right+i),
                      (left+i,right+i,right+j,left+j)])
    result=mesh(parent,name,vertices,faces,palette,.0008)
    curved_faces=(rings-1)*segments
    for polygon in result.data.polygons:
        polygon.use_smooth=polygon.index<curved_faces or (polygon.index-curved_faces)%3==2
    return result


def gated_transmit_selector(parent, at):
    previous=set(bpy.data.objects)
    x,y,z=at
    mount=group("TransmitSelectorCastMount",parent)
    octagonal_switch_gate(mount,"Transmit selector",(x,y,z-.028),.315,.300,.078,.245)
    # Twin machined cheeks, oil-black axle, bronze thrust collars and locknuts.
    for side in (-1,1):
        box(mount,"TX selector bearing foot",(.041,.100,.075),(x+side*.073,y,z-.011),IRON,.008)
        rod(mount,"TX bronze pivot bush",(x+side*.047,y,z),(x+side*.093,y,z),.033,BRASS,40)
        torus(mount,"TX bearing machined thrust shoulder",(x+side*.095,y,z),.025,.005,STEEL,"x")
        rod(mount,"TX axle castellated retaining nut",(x+side*.095,y,z),(x+side*.109,y,z),.028,IRON,8)
        # A real open curved quadrant leaves space around the moving blade.
        vertices=[]
        for xx in (x+side*.062,x+side*.072):
            for radius in (.142,.166):
                for i in range(25):
                    angle=-.74+i*1.48/24
                    vertices.append((xx,y-math.sin(angle)*radius,z+math.cos(angle)*radius))
        faces=[]
        for i in range(24):
            faces.extend([(i,i+1,25+i+1,25+i),(50+i,75+i,75+i+1,50+i+1),
                          (i,50+i,50+i+1,i+1),(25+i,25+i+1,75+i+1,75+i)])
        faces.extend([(0,25,75,50),(24,74,99,49)])
        mesh(mount,"Open curved transmit selector quadrant",vertices,faces,IRON,.0015)
        for angle in (-.65,.65):
            cy,cz=y-math.sin(angle)*.155,z+math.cos(angle)*.155
            box(mount,"Replaceable transmit lever end-stop block",(.034,.026,.030),(x+side*.069,cy,cz),BRASS,.003)
            rod(mount,"End-stop captive steel screw",(x+side*.080,cy,cz),(x+side*.093,cy,cz),.007,STEEL,8)
    rod(mount,"TX selector through axle",(x-.105,y,z),(x+.105,y,z),.022,STEEL,32)
    rod(mount,"Spring-loaded selector detent barrel",(x-.135,y-.045,z+.043),(x-.086,y-.045,z+.043),.012,BRASS,24)
    for i in range(5):
        torus(mount,"Selector detent spring convolution",(x-.13+i*.007,y-.045,z+.043),.012,.0018,STEEL,"x")
    lever=group("TxSelectorLever",parent,at,True)
    forged_lever_blade(lever,"Broad shouldered transmit throw arm",.043,.181)
    lathed_grip(lever,"Oxblood lacquered bakelite T grip",.205,
        [(-.122,.018),(-.118,.027),(-.107,.032),(-.081,.035),(-.03,.037),
         (.03,.037),(.081,.035),(.107,.032),(.118,.027),(.122,.018)],RED,.008)
    for side in (-1,1):
        lathed_grip(lever,"Stepped brass T-grip ferrule",.205,
            [(side*.107,.031),(side*.110,.033),(side*.115,.032),(side*.118,.027)] if side>0 else
            [(-.118,.027),(-.115,.032),(-.110,.033),(-.107,.031)],BRASS,.008)
    lathed_grip(lever,"Split cast T-grip clamp yoke",.205,
        [(-.022,.038),(-.017,.043),(.017,.043),(.022,.038)],IRON,.036)
    for side in (-1,1):
        rod(lever,"Grip clamp bolt with exposed washer",(side*.028,-.041,.205),(side*.028,.041,.205),.007,BRASS,8)
    # An actual inlaid pointer follows the arm; labels remain fixed on the case.
    box(lever,"Engraved ivory transmit lever pointer",(.015,.007,.048),(0,.027,.148),CREAM,.001)
    group("TxSelectorLeverHit",lever,(0,0,.221))
    mark_radio_lever_parts(previous)
    return lever


def lever_stop_plate(parent, value, at, width):
    """Keep stop lettering inboard of two outside-margin captive fasteners."""
    x,y,z=at
    box(parent,"Lever stop enamel plate",(width,.043,.010),at,IRON,.003)
    safe_width=width-.044
    size=min(.0315,safe_width/(len(value)*.60))
    label(parent,value,(x,y,z+.007),size,CREAM)
    for side in (-1,1):
        xx=x+side*(width/2-.007)
        rod(parent,"Stop plate captive steel screw",(xx,y,z+.002),(xx,y,z+.009),.0035,STEEL,12)
        box(parent,"Stop plate screw slot",(.0045,.0007,.001),(xx,y,z+.010),IRON,0)


def sealed_paddle_switch(parent, name, at, grip_palette=BAKELITE, size=1.0, stop_labels=("1","0")):
    previous=set(bpy.data.objects)
    assembly=group(name+"SealedMount",parent,at)
    assembly.scale=Vector((size,size,size))
    x,y,z=0,0,0
    octagonal_switch_gate(assembly,name,(x,y,z-.028),.145,.200,.043,.140)
    for side in (-1,1):
        rod(assembly,"Squelch bronze pivot collar",(x+side*.035,y,z),(x+side*.054,y,z),.019,BRASS,32)
        rod(assembly,"Squelch pivot shoulder screw",(x+side*.053,y,z),(x+side*.061,y,z),.016,STEEL,8)
    lever=group(name,assembly,(0,0,0),True)
    forged_lever_blade(lever,"Short forged isolation switch web",.022,.082)
    vertices=[]
    sections=[(.064,.011,.010),(.076,.026,.020),(.108,.028,.022),(.130,.023,.017),(.140,.012,.009)]
    for depth,rx,ry in sections:
        for i in range(24):
            angle=i*math.tau/24
            vertices.append((math.cos(angle)*rx,math.sin(angle)*ry,depth))
    faces=[]
    for row in range(len(sections)-1):
        for i in range(24):
            j=(i+1)%24
            faces.append((row*24+i,row*24+j,(row+1)*24+j,(row+1)*24+i))
    faces.extend([tuple(range(23,-1,-1)),tuple((len(sections)-1)*24+i for i in range(24))])
    paddle=mesh(lever,"Flared sculpted bakelite isolation paddle",vertices,faces,grip_palette,.0015)
    for polygon in paddle.data.polygons:
        polygon.use_smooth=polygon.index<(len(sections)-1)*24
    for offset in (-.012,0,.012):
        box(lever,"Paddle finger grip fluting",(.0025,.028,.003),(offset,0,.132),IRON,.0007)
    box(lever,"Engraved ivory squelch paddle index",(.014,.005,.003),(0,0,.141),CREAM,.001)
    group(name+"Hit",lever,(0,0,.139))
    for label_,dy in ((stop_labels[0],.063),(stop_labels[1],-.063)):
        lever_stop_plate(assembly,label_,(x+(.130 if size>1 else .125),y+dy,z-.018),.10 if size>1 else .08)
    mark_radio_lever_parts(previous)
    return lever


def control_button(parent, name, at, title, palette=CREAM, radius=0.045, label_spec=None):
    x, y, z = at
    rod(parent, "Button threaded bezel", (x, y, z - 0.038), (x, y, z + 0.006), radius * 1.25, BRASS, 32)
    button = group(name, parent, at, True)
    rod(button, "Spring-loaded push-button", (0, 0, 0), (0, 0, 0.038), radius, palette, 32, radius * 0.88)
    group(name + "Hit", button, (0, 0, 0.045))
    if label_spec is None:
        plaque(parent, title, (x, y - radius - 0.055, z - 0.015), 0.23, 0.045)
    else:
        plaque(parent, title, (x, label_spec[2], z - 0.015), label_spec[0], label_spec[1], large=True)
    group(name + "Readout", parent, (x, y + radius + 0.065, z + 0.02))
    return button


def radio_lamp(parent, name, at, radius=.026, lens_material=None):
    x, y, z = at
    rod(parent, "Sealed indicator lamp threaded brass socket", (x, y, z-.025), (x, y, z), radius*1.48, BRASS, 32)
    torus(parent, "Indicator lamp knurled guard rim", at, radius*1.30, .004, IRON)
    lens = ball(parent, name, (x, y, z+.009), (radius, radius, radius*.55), CREAM, 24)
    lens.data.materials.clear()
    lens.data.materials.append(lens_material or GLOW)
    del lens["atlas_palette"]
    lens["dynamic_part"] = True


def turned_receiver_shell(parent,name,at,profile,palette):
    """Lathe a closed bell section, including its real recessed inner surface."""
    x,y,z=at
    vertices=[]; rings=[]; faces=[]; sides=64
    for depth,radius in profile:
        indices=[]
        for i in range(1 if radius==0 else sides):
            angle=i*math.tau/sides
            indices.append(len(vertices))
            vertices.append((x+math.cos(angle)*radius,y+math.sin(angle)*radius,z+depth))
        rings.append(indices)
    for a,b in zip(rings[:-1],rings[1:]):
        for i in range(sides):
            j=(i+1)%sides
            if len(a)==1: faces.append((a[0],b[j],b[i]))
            elif len(b)==1: faces.append((a[i],a[j],b[0]))
            else: faces.append((a[i],a[j],b[j],b[i]))
    obj=mesh(parent,name,vertices,faces,palette,0)
    for polygon in obj.data.polygons: polygon.use_smooth=abs(polygon.normal.y)<.97
    return obj


def perforated_receiver_grille(parent,name,at,radius,hole_rings,palette):
    """Machine actual through holes into one replaceable transmitter diaphragm."""
    x,y,z=at
    grille=rod(parent,name,(x,y,z-.004),(x,y,z+.004),radius,palette,64)
    vertices=[]; faces=[]; sides=16
    for ring_radius,count in hole_rings:
        for index in range(count):
            angle=index*math.tau/count
            cx=x+math.cos(angle)*ring_radius;cy=y+math.sin(angle)*ring_radius
            start=len(vertices)
            hole=.0055 if radius>.07 else .0031
            for depth in (z-.012,z+.012):
                for i in range(sides):
                    a=i*math.tau/sides
                    vertices.append((cx+math.cos(a)*hole,cy+math.sin(a)*hole,depth))
            faces.extend([tuple(start+i for i in range(sides-1,-1,-1)),tuple(start+sides+i for i in range(sides))])
            faces.extend((start+i,start+(i+1)%sides,start+(i+1)%sides+sides,start+i+sides) for i in range(sides))
    cutter=mesh(parent,name+" machining cutters",vertices,faces,IRON,0)
    bpy.context.view_layer.objects.active=grille
    for modifier in list(grille.modifiers): bpy.ops.object.modifier_apply(modifier=modifier.name)
    boolean=grille.modifiers.new("Precision drilled acoustic perforations","BOOLEAN")
    boolean.operation="DIFFERENCE";boolean.solver="EXACT";boolean.object=cutter
    bpy.ops.object.modifier_apply(modifier=boolean.name)
    bpy.data.objects.remove(cutter,do_unlink=True)
    bevel=grille.modifiers.new("Deburred acoustic hole edges","BEVEL")
    bevel.width=.00045;bevel.segments=2
    return grille


def braided_receiver_lead(parent,name,points,radius=.008):
    # Catmull-Rom centreline with crossing textile strands. The braid is
    # modelled cord around the rubber core, visible in a close inspection.
    knots=[Vector(points[0]),*map(Vector,points),Vector(points[-1])]
    centres=[]
    for segment in range(1,len(knots)-2):
        a,b,c,d=knots[segment-1:segment+3]
        for index in range(20):
            t=index/20
            centres.append((b*2+(c-a)*t+(a*2-b*5+c*4-d)*t*t+(-a+b*3-c*3+d)*t*t*t)*.5)
    centres.append(Vector(points[-1]))
    tube(parent,name+" flexible insulated core",centres,radius,RUBBER)
    for direction,palette in ((1,CANVAS),(-1,BAKELITE)):
        strand=[]
        for i,centre in enumerate(centres):
            tangent=(centres[min(i+1,len(centres)-1)]-centres[max(0,i-1)]).normalized()
            normal=tangent.cross(Vector((0,1,0)))
            if normal.length<.01: normal=tangent.cross(Vector((1,0,0)))
            normal.normalize();binormal=tangent.cross(normal).normalized()
            angle=i*.95*direction
            strand.append(centre+(normal*math.cos(angle)+binormal*math.sin(angle))*radius*.94)
        tube(parent,name+" crossing woven textile strand",strand,radius*.18,palette)


def build_separate_receiver(front):
    """Early field telephone acoustics: hooked receiver and separate transmitter."""
    previous=set(bpy.data.objects)
    box(front,"Receiver hook shaped cast wall foot",(.17,.23,.035),(-.06,1.345,1.03),IRON,.015)
    bolts(front,(-.06,1.345,0),.12,.17,1.053,.005)
    for side in (-1,1):
        # Edited horn cheeks carry the hanging collar; neither moves with PTT.
        outline=[(-.018,-.045),(.018,-.045),(.027,.013),(.023,.075),(.010,.086),(-.010,.074)]
        verts=[(-.06+side*.033+u,1.35+v,z) for z in (1.055,1.125) for u,v in outline]
        n=len(outline)
        faces=[tuple(range(n-1,-1,-1)),tuple(range(n,n*2))]+[(i,(i+1)%n,(i+1)%n+n,i+n) for i in range(n)]
        mesh(front,"Forged receiver hook with curled retaining horn",verts,faces,BRASS,.004)
        box(front,"Receiver hook leather saddle liner",(.027,.016,.035),(-.06+side*.033,1.414,1.120),LEATHER,.004)
    earpiece=group("Earpiece",front,(-.06,1.25,1.10),True)
    turned_receiver_shell(earpiece,"Moulded bakelite bell earpiece with hollow acoustic cup",(0,0,0),
        [(0,0),(0,.028),(.018,.033),(.037,.045),(.068,.064),(.097,.091),
         (.112,.105),(.126,.108),(.136,.100),(.130,.089),(.113,.082),
         (.092,.061),(.062,.039),(.045,.023),(.045,0)],BAKELITE)
    torus(earpiece,"Rolled brass receiver bell retaining lip",(0,0,.126),.102,.0045,BRASS)
    torus(earpiece,"Soft replaceable earpiece cushion",(0,0,.132),.096,.0065,RUBBER)
    rod(earpiece,"Recessed black receiver diaphragm",(0,0,.080),(0,0,.083),.058,RUBBER,48)
    perforated_receiver_grille(earpiece,"Pierced receiver diaphragm cover",(0,0,.088),.050,[(0,1),(.022,6),(.039,11)],IRON)
    handle=group("TurnedReceiverHandle",earpiece,(0,.016,.020))
    handle.rotation_euler.x=-math.pi/2
    turned_receiver_shell(handle,"Turned fluted bakelite earpiece grip",(0,0,0),
        [(0,0),(0,.022),(.016,.029),(.028,.027),(.043,.019),(.121,.020),(.141,.028),(.156,.029),(.168,.021),(.168,0)],BAKELITE)
    for depth in (.032,.135,.158): torus(handle,"Earpiece grip turned brass collar",(0,0,depth),.025,.003,BRASS)
    for i in range(12):
        angle=i*math.tau/12
        rod(handle,"Fine earpiece grip longitudinal fluting",(math.cos(angle)*.020,math.sin(angle)*.020,.048),
            (math.cos(angle)*.020,math.sin(angle)*.020,.119),.0013,IRON,6)
    group("EarpieceHit",earpiece,(0,.050,.143))
    group("EarpieceGripHit",earpiece,(0,.125,.048))
    # The carbon transmitter has its own articulated cast fork, trunnions and
    # a genuinely perforated brass front, rather than another receiver cup.
    box(front,"Transmitter bracket bolted cast shoe",(.145,.11,.045),(.05,.735,1.035),IRON,.012)
    bolts(front,(.05,.735,0),.10,.066,1.063,.005)
    for side in (-1,1):
        stem=[(-.018,.0),(.018,.0),(.034,.060),(.028,.130),(.010,.173),(-.014,.163),(-.008,.086)]
        verts=[(.05+side*.041+u,.75+v,z) for z in (1.075,1.135) for u,v in stem]
        n=len(stem)
        mesh(front,"Shouldered articulated transmitter support web",verts,
            [tuple(range(n-1,-1,-1)),tuple(range(n,n*2))]+[(i,(i+1)%n,(i+1)%n+n,i+n) for i in range(n)],IRON,.004)
    rod(front,"Transmitter support lower pivot axle",(-.025,.775,1.11),(.125,.775,1.11),.022,BRASS,32)
    for side in (-1,1):
        rod(front,"Transmitter lower pivot locking nut",(.05+side*.070,.775,1.11),(.05+side*.080,.775,1.11),.023,STEEL,8)
    microphone=group("TransmitterMicrophone",front,(.05,.93,1.13),True)
    turned_receiver_shell(microphone,"Spun carbon transmitter acoustic housing",(0,0,0),
        [(0,0),(0,.042),(.016,.055),(.035,.086),(.057,.108),(.084,.119),
         (.109,.122),(.120,.116),(.118,.106),(.096,.104),(.072,.087),(.049,.052),(.043,0)],BAKELITE)
    for side in (-1,1):
        rod(front,"Transmitter cast yoke pivot collar",(.05+side*.103,.93,1.184),(.05+side*.136,.93,1.184),.023,BRASS,32)
        rod(front,"Transmitter fork knurled lock screw",(.05+side*.134,.93,1.184),(.05+side*.146,.93,1.184),.025,STEEL,8)
    rod(microphone,"Transmitter black acoustic fabric backing",(0,0,.108),(0,0,.112),.109,BAKELITE,64)
    perforated_receiver_grille(microphone,"Replaceable drilled brass transmitter grille",(0,0,.121),.109,
        [(0,1),(.025,7),(.050,13),(.077,19)],BRASS)
    torus(microphone,"Transmitter rolled brass protective rim",(0,0,.123),.118,.008,BRASS)
    torus(microphone,"Transmitter rubber diaphragm seal",(0,0,.115),.110,.004,RUBBER)
    for i in range(4):
        angle=math.pi/4+i*math.tau/4
        x=math.cos(angle)*.117;y=math.sin(angle)*.117
        rod(microphone,"Transmitter grille captive fastening",(x,y,.119),(x,y,.136),.0055,STEEL,12)
        box(microphone,"Transmitter fastening driver slot",(.008,.0015,.001),(x,y,.137),IRON,0)
    group("TransmitterMicrophoneHit",microphone,(0,0,.143))
    # A separate proper mechanical key is legible from the operating position.
    box(front,"PTT key cast spring mechanism mounting shoe",(.325,.240,.045),(0,.55,1.040),IRON,.020)
    bolts(front,(0,.55,0),.290,.210,1.068,.005)
    button=group("TransmitButton",front,(0,.55,1.085),True)
    for x in (-.080,.080):
        rod(button,"PTT key spring plunger",(x,0,-.025),(x,0,.022),.014,BRASS,24)
        for i in range(5): torus(button,"PTT key return spring turn",(x,0,-.020+i*.006),.018,.0025,STEEL)
    box(button,"Radiused bakelite push-to-talk key",(.280,.180,.050),(0,0,.025),BAKELITE,.017)
    box(button,"Inlaid porcelain PTT finger plate",(.252,.150,.005),(0,0,.053),CREAM,.009)
    ink=label(button,"PUSH\nTO TALK",(0,0,.057),.052,IRON)
    ink.name="Charcoal porcelain key inscription"
    for y in (-.060,.060):
        for side in (-1,1):
            rod(button,"PTT key porcelain retaining pin",(side*.113,y,.052),(side*.113,y,.058),.0018,BRASS,8)
    group("TransmitButtonHit",button,(0,0,.060))
    braided_receiver_lead(front,"Earpiece woven cloth lead",
        [(-.06,1.43,1.12),(-.18,1.39,1.10),(-.22,1.20,1.10),(-.19,.98,1.10),(-.13,.79,1.10),(-.10,.75,1.06)])
    braided_receiver_lead(front,"Transmitter woven cloth lead",
        [(.05,.825,1.17),(.18,.79,1.12),(.21,.66,1.10),(.205,.43,1.08),(.17,.34,1.05)],.007)
    for x,y in ((-.10,.75),(.17,.34)):
        rod(front,"Threaded braided-lead cable gland",(x,y,1.02),(x,y,1.092),.021,BRASS,24)
        torus(front,"Cable gland sealing ferrule",(x,y,1.088),.014,.004,BAKELITE)
    mark_radio_lever_parts(previous)


def radio_knob(parent, name, at, radius=.095, readout=None):
    # A fluted bakelite control with a real spindle, chrome skirt and index.
    x, y, z = at
    torus(parent, "Graduated receiver knob mounting ring", (x,y,z-.023), radius*1.45, .006, BRASS)
    for tick in range(11):
        angle=math.radians(220-tick*26)
        box(parent, "Engraved knob scale graduation", (.004,.016 if tick%5==0 else .009,.003),
            (x+math.cos(angle)*radius*1.37,y+math.sin(angle)*radius*1.37,z-.018), CREAM,0,
            (0,0,angle-math.pi/2))
    pivot=knob(parent,name,at,radius)
    pivot["dynamic_part"]=True
    group(name+"Hit",pivot,(0,0,.069))
    if readout is not None:
        readout_pod(parent,name+"Readout",readout,.26,.055)
    return pivot


def build_receiver_panel(parent):
    head=group("ReceiverSidePanel",parent,(.95,.25,0))
    head.rotation_euler.z=math.pi/2
    box(head,"Rounded receiver cast enclosure",(1.70,1.76,.66),(0,1.03,0),OLIVE,.055)
    box(head,"Recessed receiver service casting",(1.57,1.62,.075),(0,1.03,.35),IRON,.027)
    box(head,"Machine enamel receiver face",(1.49,1.55,.065),(0,1.03,.40),OLIVE,.022)
    bolts(head,(0,1.03,0),1.42,1.47,.445,.014)
    for side in (-1,1):
        for i in range(15):
            box(head,"Receiver case pressed ventilation louver",(.012,.025,.32),(side*.855,.45+i*.078,0),IRON,.004)
        tube(head,"Cast lifting handle",[(side*.67,1.92,-.12),(side*.67,2.,-.12),(side*.48,2.,-.12),(side*.48,1.92,-.12)],.022,IRON)
    box(head,"Receiver memory strip cast extension",(1.55,.24,.12),(0,2.005,.43),OLIVE,.018)
    bolts(head,(0,2.005,0),1.43,.15,.50,.008)
    cast_control_wheel(head,"RadioSelectWheel",(-.57,1.78,.56),.105,RED)
    readout_pod(head,"RadioSelectWheelReadout",(-.27,1.78,.50),.20,.066)
    for i,x in enumerate((-.49,-.235,.02,.275,.53)):
        radio_lamp(head,"SideRadio%dLamp"%(i+1),(x,1.995,.53),.025)
        plaque(head,"R%d"%(i+1),(x,2.08,.515),.13,.055,large=True)
        group("SideRadio%dNoteHit"%(i+1),head,(x,2.08,.538))
    readout_pod(head,"FrequencyReadoutAnchor",(.15,1.37,.50),.75,.10)
    group("CoarseTuneWheelReadout",head,(.15,1.37,.514))
    cast_control_wheel(head,"TypeWheel",(-.48,1.22,.56),.16,RED,(-.48,1.54,.50))
    cast_control_wheel(head,"CoarseTuneWheel",(.12,.95,.58),.23,RED)
    cast_control_wheel(head,"FineTuneWheel",(.58,.95,.58),.105,BAKELITE,(.58,1.18,.50))
    plaque(head,"COARSE / Mc/s",(.12,.68,.47),.43,.055)
    plaque(head,"FINE",(.58,.79,.47),.23,.05)
    gauge(head,"Signal",(.60,1.58,.485),.11,0,"SignalNeedle")
    sealed_paddle_switch(head,"GeneratorLever",(-.55,.68,.56),RED,1.22,("ON","OFF"))
    plaque(head,"MAIN POWER",(-.55,.86,.47),.31,.050,large=True)
    readout_pod(head,"GeneratorLeverReadout",(-.55,.98,.50),.29,.062)
    cast_control_wheel(head,"ModeWheel",(.56,.37,.54),.085,IRON,(.56,.55,.50))
    plaque(head,"MODULATION",(.56,.25,.47),.28,.038)
    green=GLOW.copy();green.name="Green assignment lamp glass"
    shader=green.node_tree.nodes.get("Principled BSDF")
    shader.inputs["Base Color"].default_value=(.025,.26,.055,1)
    shader.inputs["Emission Color"].default_value=(.035,.42,.065,1)
    shader.inputs["Emission Strength"].default_value=.25
    for slot,x in (("A",-.20),("B",.16)):
        control_button(head,"Assign%sButton"%slot,(x,.36,.54),"LOAD "+slot,CREAM,.057,(.27,.065,.235))
        radio_lamp(head,"Assign%sLamp"%slot,(x+.115,.36,.54),.020,green)
    radio_lamp(head,"SignalLens",(.68,1.78,.53),.019)
    rod(head,"Antenna insulated feedthrough",(.65,1.93,-.13),(.65,2.10,-.13),.030,BAKELITE)
    tube(head,"Screened antenna conduit",[(.65,1.92,-.13),(.65,1.82,-.30),(.37,1.66,-.32)],.018,BRASS)
    return head


def build_radio_manual():
    root=group("RadioManual")
    # The open binding retains two boards, laid paper signatures and a curved
    # spine instead of a single flat rectangle pretending to be a book.
    for side in (-1,1):
        x=side*.106
        box(root,"Rounded stitched leather cover board",(.207,.296,.008),(x,0,-.012),LEATHER,.009)
        box(root,"Recessed canvas cover lining",(.197,.284,.003),(x,0,-.0065),CANVAS,.004)
        for layer in range(9):
            box(root,"Individual folded paper signature",(.192-layer*.00016,.264-layer*.00024,.0012),
                (x+side*layer*.00022,0,-.003+layer*.00135),PAPER,.001)
        # Fine impressed page edges are visible beyond the printed inset.
        for line in range(12):
            rod(root,"Deckled paper fore-edge impression",(x+side*.095,-.129+line*.023,-.002),
                (x+side*.096,-.123+line*.023,.008),.00032,CREAM,6)
        for edge in (-1,1):
            y=edge*.141
            for stitch in range(21):
                u=x-.093+stitch*.0091
                tube(root,"Waxed linen saddle stitch",[(u,y,-.007),(u+.004,y,-.0058)],.00045,CREAM)
        # A ruled rolled gutter curves into the spine, outside live text.
        for i in range(9):
            t=i/8
            xx=side*(.003+.010*t)
            zz=.005+.008*(1-t)**2
            rod(root,"Curved raised page gutter",(xx,-.128,zz),(xx,.128,zz),.00075,PAPER,8)
        name="Left" if side<0 else "Right"
        width,height=.178,.232
        vertices=[(x-width/2,-height/2,.011),(x+width/2,-height/2,.011),
                  (x+width/2,height/2,.011),(x-width/2,height/2,.011)]
        page=mesh(root,"Manual%sPaper"%name,vertices,[(0,1,2,3)],PAPER,0)
        page.data.materials.clear();page.data.materials.append(CARD_STOCK)
        del page["atlas_palette"]
        page["dynamic_part"]=True
        uv=page.data.uv_layers.new(name="Manual page print UV")
        for loop in page.data.loops:
            px,py,_=vertices[loop.vertex_index]
            uv.data[loop.index].uv=((px-x)/width+.5,py/height+.5)
        group("Manual%sPage"%name,root,(x,0,.014))
        for edge in (-1,1):
            # Folded brass cover-corner guards protect the real leather edges.
            y=edge*.143
            vertices=[(x+side*.100,y,-.006),(x+side*.073,y,-.006),
                      (x+side*.100,y-edge*.025,-.006),
                      (x+side*.100,y,-.014),(x+side*.073,y,-.014),
                      (x+side*.100,y-edge*.025,-.014)]
            mesh(root,"Folded brass book corner protector",vertices,
                 [(0,1,2),(5,4,3),(0,3,4,1),(1,4,5,2),(2,5,3,0)],BRASS,.0006)
    tube(root,"Flexible leather spine",[(0,-.146,-.009),(-.003,-.10,-.010),(0,.10,-.010),(0,.146,-.009)],.009,LEATHER)
    for y in (-.11,-.055,0,.055,.11):
        tube(root,"Raised sewn spine band",[(-.012,y,-.005),(0,y,.002),(.012,y,-.005)],.0016,CREAM)
    # The supporting wrist, fingers and thumb are profiled edited meshes.
    def hand_profile(name,sections,palette,skin=False):
        vertices=[]
        for y,x,z,rx,rz in sections:
            for i in range(24):
                angle=i*math.tau/24
                vertices.append((x+math.cos(angle)*rx,y,z+math.sin(angle)*rz))
        faces=[]
        for row in range(len(sections)-1):
            for i in range(24):
                j=(i+1)%24
                faces.append((row*24+i,row*24+j,(row+1)*24+j,(row+1)*24+i))
        faces += [tuple(range(23,-1,-1)),tuple((len(sections)-1)*24+i for i in range(24))]
        result=mesh(root,name,vertices,faces,palette,.0012)
        if skin:
            result.data.materials.clear();result.data.materials.append(SKIN)
            del result["atlas_palette"]
        return result
    hand_profile("Shaped supporting left hand and wrist",[(-.252,-.157,-.031,.024,.018),
        (-.220,-.165,-.025,.028,.020),(-.185,-.174,-.020,.034,.023),
        (-.153,-.178,-.018,.031,.022),(-.132,-.178,-.015,.025,.019)],CREAM,True)
    hand_profile("Folded field-coat cuff",[(-.272,-.157,-.034,.034,.028),
        (-.252,-.157,-.032,.035,.029),(-.240,-.160,-.031,.031,.025)],OLIVE)
    hand_profile("Thumb holding the leather book corner",[(-.167,-.151,-.011,.012,.013),
        (-.150,-.158,.003,.014,.014),(-.133,-.169,.016,.013,.013),
        (-.123,-.177,.021,.010,.009),(-.121,-.182,.019,.005,.005)],CREAM,True)
    for i in range(4):
        x=-.202+i*.017
        hand_profile("Curled supporting finger",[(-.177,x,-.025,.009,.011),
            (-.154,x,-.021,.009,.012),(-.140,x,-.015,.008,.010),
            (-.132,x,-.011,.006,.006)],CREAM,True)
    group("ManualGripAnchor",root,(-.177,-.157,-.012))
    return root


def radio_microphone_face():
    image=Image.new("RGB",(512,512),(197,187,145))
    draw=ImageDraw.Draw(image)
    draw.ellipse((14,14,498,498),fill=(210,202,167),outline=(69,63,46),width=6)
    for step in range(51):
        angle=math.radians(140+step*4.7)
        inner=174 if step%10==0 else 186 if step%5==0 else 198
        color=(136,41,26) if step>=45 else (36,40,33)
        draw.line((256+math.cos(angle)*inner,256+math.sin(angle)*inner,
                   256+math.cos(angle)*216,256+math.sin(angle)*216),fill=color,width=5 if step%5==0 else 3)
    for value in range(0,101,20):
        angle=math.radians(140+value*2.35)
        draw.text((256+math.cos(angle)*145,256+math.sin(angle)*145),str(value),
                  font=font(29,True),anchor="mm",fill=(41,43,34))
    draw.text((256,336),"MODULATION",font=font(30,True),anchor="mm",fill=(41,43,34))
    draw.text((256,380),"MIC LEVEL / %",font=font(22),anchor="mm",fill=(67,66,48))
    image.save(TEXTURES/"radio_microphone_face.png",optimize=True)
    return image_material("Ivory microphone modulation dial","radio_microphone_face.png",.72,.10)


def finish_radio_lettering(root):
    # Inlaid luminous ivory paint keeps real mesh inscriptions legible on the
    # shaded operating face, rather than replacing plaques with HUD labels.
    ink=bpy.data.materials.new("Inlaid luminous ivory radio lettering")
    ink.use_nodes=True
    shader=ink.node_tree.nodes.get("Principled BSDF")
    shader.inputs["Base Color"].default_value=(.72,.66,.46,1)
    shader.inputs["Roughness"].default_value=.80
    shader.inputs["Emission Color"].default_value=(.72,.66,.46,1)
    shader.inputs["Emission Strength"].default_value=.24
    for obj in descendants(root):
        if obj.type=="MESH" and obj.name.startswith("Engraved "):
            obj.data.materials.clear()
            obj.data.materials.append(ink)
            if "atlas_palette" in obj: del obj["atlas_palette"]


def build_radio():
    global LEVER_ATLAS
    LEVER_ATLAS=radio_lever_material()
    root = group("UnifiedDualWatchRadioCabinet")
    microphone_face=radio_microphone_face()
    # One continuous cabinet carries the front fire-control desk and its
    # perpendicular receiver face. Controls are authored moving mesh groups.
    for x in (-1.10, 1.10):
        for z in (-0.66, 0.66):
            box(root, "Vibration isolated cast cabinet shoe", (0.27, 0.11, 0.29), (x, 0.07, z), IRON, 0.018)
            box(root, "Rubber machine isolation sole", (0.25, 0.025, 0.27), (x, 0.018, z), RUBBER, 0.006)
    box(root, "Continuous radiused instrument cabinet", (2.65, 2.17, 1.75), (0, 1.235, 0), OLIVE, 0.055)
    box(root, "Machined iron cabinet plinth", (2.72, 0.16, 1.82), (0, 0.18, 0), IRON, 0.025)
    box(root, "Heavy upper rolled cabinet cornice", (2.72, 0.085, 1.82), (0, 2.315, 0), IRON, 0.018)
    for x in (-1.29, 1.29):
        box(root, "Oil-dark oak cabinet side cheek", (0.09, 2.06, 1.72), (x, 1.24, 0), WOOD, 0.018)
        for z in (-0.83, 0.83):
            box(root, "Steel cabinet edge binding", (0.12, 2.10, 0.045), (x, 1.24, z), IRON, 0.008)
            for y in (0.30, 0.65, 1.0, 1.35, 1.70, 2.13):
                rod(root, "Cabinet binding brass rivet", (x, y, z - 0.018), (x, y, z + 0.018), 0.010, BRASS, 8)
    box(root, "Front recessed instrument bulkhead", (2.46, 1.99, 0.055), (0, 1.25, 0.895), IRON, 0.020)
    box(root, "Olive machined transmission fascia", (2.36, 1.88, 0.045), (0, 1.26, 0.940), OLIVE, 0.018)
    bolts(root, (0, 1.26, 0), 2.25, 1.78, 0.969, 0.012)
    for i in range(10):
        box(root, "Left service panel pressed ventilation", (0.02, 0.024, 0.42), (-1.337, 0.49 + i * 0.115, -0.10), IRON, 0.004)
    for y in (0.55, 1.85):
        box(root, "Rear service hinge leaf", (0.15, 0.11, 0.018), (-0.95, y, -0.889), STEEL, 0.007)
    tube(root, "Shielded rear power harness", [(0.95, 0.34, -0.89), (0.98, 0.10, -0.90), (0.30, 0.045, -0.91), (-0.45, 0.05, -0.90)], 0.018, RUBBER)
    front=group("FrontControls",root)
    plaque(front,"TALK-ON / DUAL WATCH TRANSCEIVER",(0,2.205,.995),2.04,.075,large=True)
    # Two complete receiver strips flank the central microphone and handset.
    for slot,x in (("A",-.65),("B",.65)):
        box(front,"Receiver %s inset instrument tray"%slot,(1.02,1.12,.026),(x,1.52,.976),IRON,.018)
        bolts(front,(x,1.52,0),.94,1.04,.995,.008)
        readout_pod(front,"Receiver%sReadout"%slot,(x,2.00,1.015),.66,.083)
        readout_pod(front,"Receiver%sFrequencyReadout"%slot,(x,1.73,1.015),.80,.13)
        radio_lamp(front,"%sRxLamp"%slot,(x+(-.43 if slot=="A" else .43),2.00,1.026),.024)
        plaque(front,"RX",(x+(-.43 if slot=="A" else .43),1.918,1.016),.10,.040,large=True)
        radio_knob(front,"VolumeWheel"+slot,(x-.22,1.20,1.065),.093,(x-.22,.98,1.015))
        plaque(front,"VOL",(x-.22,1.415,1.015),.27,.052,large=True)
        sealed_paddle_switch(front,"SquelchLever"+slot,(x+.22,1.17,1.065))
        readout_pod(front,"SquelchLever%sReadout"%slot,(x+.22,.98,1.015),.26,.055)
        plaque(front,"SQL",(x+.22,1.415,1.015),.27,.052,large=True)
        plaque(front,"RECEIVER "+slot,(x,1.535,1.015),.77,.050,large=True)
    gauge(front,"Microphone modulation",(0,1.90,1.040),.115,None,"MicrophoneNeedle",microphone_face)
    plaque(front,"MIC",(0,2.075,1.045),.19,.045,large=True)
    radio_lamp(front,"TxLamp",(0,1.60,1.045),.030)
    plaque(front,"TX",(0,1.505,1.045),.13,.042,large=True)
    build_separate_receiver(front)
    # Two-position transmit selector has a clear independent mechanical index.
    gated_transmit_selector(front,(-.60,.56,1.065))
    for title,y in (("A",.695),("B",.425)):
        plaque(front,title,(-.85,y,1.035),.10,.060,large=True)
    plaque(front,"SELECT TRANSMIT",(-.60,.89,1.015),.59,.045,large=True)
    readout_pod(front,"TxSelectorReadout",(-.60,.77,1.015),.38,.055)
    # A pressed mesh speaker, cloth backing, grille ribs and removable frame
    # finish the remaining fascia without inventing another command panel.
    box(front,"Receiver speaker removable steel frame",(.75,.48,.055),(.67,.59,1.020),IRON,.024)
    box(front,"Receiver speaker woven cloth baffle",(.65,.38,.016),(.67,.59,1.055),CANVAS,.016)
    for row in range(9):
        box(front,"Horizontal protective speaker grille rib",(.65,.013,.021),(.67,.43+row*.04,1.071),IRON,.004)
    for col in range(16):
        box(front,"Fine woven speaker grille vertical strand",(.003,.36,.004),(.37+col*.04,.59,1.067),BAKELITE,.001)
    bolts(front,(.67,.59,0),.68,.41,1.077,.009)
    group("ReferenceCardMount",front,(-.96,.50,1.004))
    build_receiver_panel(root)
    finish_radio_lettering(root)
    return root


def clock_face_image():
    image = Image.new("RGB", (512, 512), (213, 206, 176))
    draw = ImageDraw.Draw(image)
    for tick in range(60):
        a = math.radians(tick * 6 - 90)
        radius = 204 if tick % 5 == 0 else 220
        draw.line((256 + math.cos(a) * radius, 256 + math.sin(a) * radius, 256 + math.cos(a) * 237, 256 + math.sin(a) * 237), fill=(39, 46, 37), width=5 if tick % 5 == 0 else 2)
    for hour in range(1, 13):
        a = math.radians(hour * 30 - 90)
        draw.text((256 + math.cos(a) * 173, 256 + math.sin(a) * 173), str(hour), font=font(44, True), fill=(34, 41, 34), anchor="mm")
    draw.text((256, 330), "TOWER NINE", font=font(20, True), fill=(56, 61, 47), anchor="mm")
    draw.text((256, 355), "FIELD CHRONOMETER", font=font(13), fill=(72, 74, 58), anchor="mm")
    return image


def build_clock():
    root = group("AnalogFieldWallClock")
    rod(root, "Cast wall clock drum", (0, 0, -0.065), (0, 0, 0.012), 0.31, IRON, 64)
    torus(root, "Clock machined brass bezel", (0, 0, 0.018), 0.287, 0.015, BRASS)
    face_disc(root, "Printed chronometer face", (0, 0, 0.020), 0.271, None, False, CLOCK)
    for name, length, width, depth, palette in (("HourHand", 0.145, 0.014, 0.026, IRON), ("MinuteHand", 0.215, 0.009, 0.030, IRON), ("SecondHand", 0.238, 0.0025, 0.034, RED)):
        hand = group(name, root, (0, 0, depth), True)
        vertices = [(-width, -0.035, 0), (width, -0.035, 0), (width * 0.65, length * 0.80, 0), (0, length, 0), (-width * 0.65, length * 0.80, 0)]
        mesh(hand, name + " shaped steel pointer", vertices, [(0, 1, 2, 3, 4)], palette, 0)
    ball(root, "Clock hand spindle", (0, 0, 0.039), (0.020, 0.020, 0.009), BRASS)
    for i in range(4):
        a = i * math.tau / 4 + math.pi / 4
        rod(root, "Clock bezel fastening", (math.cos(a) * 0.30, math.sin(a) * 0.30, 0.005), (math.cos(a) * 0.30, math.sin(a) * 0.30, 0.028), 0.010, STEEL, 6)
    return root


def build_wristwatch():
    """A raised operator's wrist, tailored cuff and 48mm mechanical watch."""
    root=group("Wristwatch")

    def loft(name,sections,palette,skin=False,sides=32):
        vertices=[]
        for x,y,z,ry,rz in sections:
            for i in range(sides):
                a=i*math.tau/sides
                vertices.append((x,y+math.cos(a)*ry,z+math.sin(a)*rz))
        faces=[tuple(reversed(range(sides)))]
        for row in range(len(sections)-1):
            for i in range(sides):
                nxt=(i+1)%sides;a=row*sides+i;b=row*sides+nxt
                faces.append((a,b,b+sides,a+sides))
        faces.append(tuple(range((len(sections)-1)*sides,len(sections)*sides)))
        obj=mesh(root,name,vertices,faces,palette,0)
        for poly in obj.data.polygons:poly.use_smooth=True
        if skin:
            obj.data.materials.clear();obj.data.materials.append(SKIN);del obj["atlas_palette"]
        return obj

    # Edited anatomical cross-sections, with a relaxed closed hand extending
    # from the wrist. The watch is the focal point; the cuff runs off-frame.
    loft("Continuous operator wrist and shaped palm",[
        (-.115,0,-.035,.031,.025),(-.065,0,-.034,.0315,.025),
        (-.025,0,-.033,.0325,.025),(.025,0,-.033,.033,.025),
        (.065,.001,-.034,.035,.026),(.100,.002,-.035,.041,.027),
        (.145,.003,-.036,.044,.025),(.173,.004,-.038,.040,.022),
        (.181,.004,-.041,.035,.019)],CREAM,True)
    for i,y in enumerate((-.028,-.009,.012,.031)):
        end=.224-abs(i-1.3)*.009
        loft("Sculpted relaxed finger with folded knuckle",[
            (.160,y,-.039,.010,.019),(.178,y,-.038,.0105,.019),
            (.193,y,-.041,.010,.017),(end,y,-.050,.009,.014),
            (end+.001,y,-.063,.008,.010),(end-.012,y,-.070,.006,.006)],CREAM,True,20)
        tube(root,"Fine transverse knuckle crease",[(.188,y-.006,-.024),(.190,y,-.023),(.188,y+.006,-.024)],.00055,LEATHER)
    loft("Shaped thumb resting against the closed hand",[
        (.078,-.025,-.043,.016,.020),(.100,-.047,-.046,.018,.018),
        (.131,-.056,-.052,.015,.016),(.155,-.049,-.063,.011,.012),
        (.159,-.042,-.068,.006,.007)],CREAM,True,24)
    loft("Heavy twill coat sleeve with tailored elbow folds",[
        (-.30,0,-.039,.046,.039),(-.252,.002,-.038,.048,.041),
        (-.221,-.001,-.037,.043,.036),(-.197,.002,-.038,.047,.040),
        (-.175,0,-.036,.042,.035),(-.153,.001,-.037,.046,.038),
        (-.126,0,-.035,.041,.034),(-.108,0,-.035,.040,.034)],OLIVE)
    loft("Folded wool coat cuff with inner facing",[
        (-.124,0,-.035,.043,.036),(-.119,0,-.035,.044,.037),
        (-.096,0,-.035,.043,.036),(-.090,0,-.035,.040,.033)],CANVAS)
    for x in (-.117,-.098):
        points=[(x,math.cos(i*math.tau/40)*.043,-.035+math.sin(i*math.tau/40)*.0365)for i in range(41)]
        tube(root,"Coat cuff double sewn edge",points,.0009,CREAM)
    box(root,"Reinforced sleeve fastening tab",(.046,.016,.004),(-.128,-.018,.001),OLIVE,.003,(0,0,-.10))
    rod(root,"Four-hole horn cuff button",(-.111,-.018,.002),(-.111,-.018,.006),.0065,BAKELITE,24)
    for x,y in ((-.113,-.020),(-.109,-.020),(-.113,-.016),(-.109,-.016)):
        rod(root,"Cuff button recessed sewing hole",(x,y,.006),(x,y,.0064),.00065,IRON,8)

    # Full curved strap around the wrist, including its hidden return, buckle
    # and stitched canvas edges. It joins real lugs on either end of the case.
    vertices=[];steps=64
    for layer in (0,.0022):
        for i in range(steps+1):
            a=math.radians(50+260*i/steps)
            for x in (-.012,.012):
                vertices.append((x,math.sin(a)*(.037+layer),-.034+math.cos(a)*(.031+layer)))
    strip=(steps+1)*2;faces=[]
    for i in range(steps):
        a=i*2;faces.extend(((a,a+1,a+3,a+2),(a+strip,a+2+strip,a+3+strip,a+1+strip),
                          (a,a+2,a+2+strip,a+strip),(a+1,a+1+strip,a+3+strip,a+3)))
    faces.extend(((0,strip,strip+1,1),(strip-2,strip-1,2*strip-1,2*strip-2)))
    mesh(root,"Continuous woven watch strap",vertices,faces,CANVAS,0)
    for x in (-.009,.009):
        for i in range(42):
            a0=math.radians(53+254*i/42);a1=a0+math.radians(2.5)
            tube(root,"Watch strap individual cream stitch",[(x,math.sin(a)*.0394,-.034+math.cos(a)*.0334)for a in (a0,a1)],.00045,CREAM)
    tube(root,"Hollow brushed-steel strap buckle",[(-.015,-.011,-.068),(.015,-.011,-.068),(.015,.010,-.068),(-.015,.010,-.068),(-.015,-.011,-.068)],.0015,STEEL)
    rod(root,"Strap buckle spring bar",(-.013,-.008,-.068),(.013,-.008,-.068),.0013,BRASS,16)
    rod(root,"Strap buckle tongue",(0,-.008,-.068),(0,.008,-.069),.0010,STEEL,16)
    for y in (-.022,-.016):
        box(root,"Punched strap sizing hole",(.0025,.0035,.0006),(0,y,-.065),IRON,.0004)

    case=group("ProfiledWatchCase",root)
    case.rotation_euler.x=math.pi/2
    turned_profile(case,"Turned 48mm brushed-steel watch case",[
        (0,-.009),(.020,-.009),(.023,-.0075),(.024,-.004),(.024,.006),
        (.023,.009),(.0218,.012),(.0205,.013),(.020,.0115),(.020,.008),(0,.008)],(0,0,0),STEEL,64)
    torus(root,"Watch bezel brass retaining ring",(0,0,.0125),.0216,.0014,BRASS)
    torus(root,"Watch case black sealing gasket",(0,0,-.004),.0238,.0009,RUBBER)
    for side in (-1,1):
        for x in (-.0155,.0155):
            lug=[(x-.0035,side*.017,-.004),(x+.0035,side*.017,-.004),
                 (x+.0030,side*.031,-.007),(x-.0030,side*.031,-.007),
                 (x-.0035,side*.017,.005),(x+.0035,side*.017,.005),
                 (x+.0030,side*.031,-.001),(x-.0030,side*.031,-.001)]
            mesh(root,"Swept polished watch strap lug",lug,[(0,3,2,1),(4,5,6,7),(0,1,5,4),(1,2,6,5),(2,3,7,6),(3,0,4,7)],STEEL,.001)
        rod(root,"Watch strap removable spring bar",(-.018,side*.029,-.005),(.018,side*.029,-.005),.0016,BRASS,20)
    rod(root,"Watch winding stem",(.022,0,.001),(.0275,0,.001),.0026,BRASS,20)
    rod(root,"Knurled watch winding crown",(.026,0,.001),(.032,0,.001),.0058,STEEL,32)
    for i in range(20):
        a=i*math.tau/20;y=math.cos(a)*.0058;z=.001+math.sin(a)*.0058
        rod(root,"Crown machined grip flute",(.0263,y,z),(.0317,y,z),.00045,IRON,6)
    face_disc(root,"Watch enamel chronometer dial",(0,0,.012),.0203,None,False,CLOCK)
    group("WatchFaceAnchor",root,(0,0,.0123))
    for name,length,width,depth,color in (("WatchHourHand",.0118,.0008,.0135,IRON),
            ("WatchMinuteHand",.0170,.00055,.0143,IRON),("WatchSecondHand",.0190,.00016,.0151,RED)):
        hand=group(name,root,(0,0,depth),True)
        outline=[(-width,-.0035,0),(width,-.0035,0),(width*.8,length*.72,0),(0,length,0),(-width*.8,length*.72,0)]
        mesh(hand,"Balanced shaped mechanical watch pointer",outline,[tuple(range(5))],color,0)
        if name!="WatchSecondHand":
            box(hand,"Inset luminous watch hand fill",(width*.7,length*.53,.00015),(0,length*.48,.00015),CREAM,0)
    ball(root,"Jewelled watch hand retaining cap",(0,0,.016),(.0017,.0017,.0008),BRASS,24)
    face_disc(root,"Slightly domed watch mineral crystal",(0,0,.017),.0207,None,False,GLASS)
    for i in range(4):
        a=(i+.5)*math.tau/4;x,y=math.cos(a)*.0229,math.sin(a)*.0229
        rod(root,"Watch bezel recessed screw",(x,y,.009),(x,y,.011),.0009,IRON,12)
    return root


def room_plaster_image():
    rng = np.random.default_rng(556902)
    cloud = Image.fromarray(rng.integers(0, 255, (256, 256), dtype=np.uint8)).filter(ImageFilter.GaussianBlur(11))
    grain = (np.asarray(cloud).astype(float) - 127) * 0.7 + rng.normal(0, .45, (256,256))
    pixels = np.clip(np.array((119,121,111))[None,None,:] + grain[...,None], 0, 255).astype(np.uint8)
    return Image.fromarray(pixels)


def reference_card_stock_image():
    rng = np.random.default_rng(556901)
    grain = rng.normal(0, 0.85, (128, 128))
    cloud = Image.fromarray(rng.integers(0, 255, (128, 128), dtype=np.uint8)).filter(ImageFilter.GaussianBlur(7))
    grain += (np.asarray(cloud).astype(float) - 127) * 0.3
    color = np.clip(np.array((224, 215, 187))[None, None, :] + grain[..., None], 0, 255).astype(np.uint8)
    return Image.fromarray(color)


def build_reference_card():
    root = group("ImmutablePrintedReferenceCard")
    width, height, cut = 0.13, 0.09, 0.0015
    outline = [(-width/2 + cut, -height/2), (width/2-cut, -height/2),
               (width/2, -height/2+cut), (width/2, height/2-cut),
               (width/2-cut, height/2), (-width/2+cut, height/2),
               (-width/2, height/2-cut), (-width/2, -height/2+cut)]
    shell = [(x, y, z) for z in (-.0006, .0006) for x, y in outline]
    faces = [tuple(reversed(range(8)))] + [(i, (i+1)%8, (i+1)%8+8, i+8) for i in range(8)]
    mesh(root, "Clipped paper edges and card reverse", shell, faces, PAPER, 0)
    paper = mesh(root, "ReferenceCardPaper", [(x, y, .0006) for x, y in outline], [tuple(range(8))], PAPER, 0)
    paper.data.materials.clear(); paper.data.materials.append(CARD_STOCK); del paper["atlas_palette"]
    paper["dynamic_part"] = True
    uv = paper.data.uv_layers.new(name="Reference card print UV")
    for loop in paper.data.loops:
        x, y = outline[loop.vertex_index]
        uv.data[loop.index].uv = (x/width+.5, y/height+.5)
    group("CardPrintAnchor", root, (0, 0, .002))
    group("CardTextAnchor", root, (-.058, .036, .002))
    return root


def build_reference_map():
    root = group("FoldedLinenFieldMap")
    box(root, "Thin linen-backed map substrate", (0.523, 0.0018, 0.383), (0, -0.002, 0), CANVAS, 0.003)
    vertices = []
    for row in range(7):
        z = -0.19 + row * (0.38 / 6)
        for col in range(9):
            x = -0.26 + col * 0.065
            ridge = 0.0038 * max(0, 1 - abs(x) / 0.025) + 0.002 * max(0, 1 - abs(z) / 0.020)
            if abs(x) > 0.249 and abs(z) > 0.179:
                ridge += 0.005
            vertices.append((x, ridge, z))
    faces = [(r * 9 + c, (r + 1) * 9 + c, (r + 1) * 9 + c + 1, r * 9 + c + 1) for r in range(6) for c in range(8)]
    paper = mesh(root, "ReferenceMapPaper", vertices, faces, PAPER, 0)
    paper.data.materials.clear(); paper.data.materials.append(CHART); del paper["atlas_palette"]
    paper["dynamic_part"] = True
    uv = paper.data.uv_layers.new(name="Chart UV")
    for polygon in paper.data.polygons:
        for loop in polygon.loop_indices:
            index = paper.data.loops[loop].vertex_index
            uv.data[loop].uv = ((index % 9) / 8, 1 - (index // 9) / 6)
    # Fold seams and battered, slightly curled edges remain outside the live inset map.
    for x in (-0.26, 0, 0.26):
        rod(root, "Pressed linen fold seam", (x, 0.002, -0.185), (x, 0.002, 0.185), 0.0008, PAPER, 6)
    anchor = group("ReferenceMapAnchor", root, (0, 0.008, 0))
    anchor.rotation_euler.x = -math.pi / 2
    return root


def build_field_gate():
    root = group("WeatheredFieldGate")
    for x in (-2.8, 2.8):
        box(root, "Rough field-gate oak post", (0.28, 1.6, 0.28), (x, 0.8, 0), WOOD, 0.035)
        box(root, "Gate-post protective cap", (0.34, 0.10, 0.34), (x, 1.62, 0), IRON, 0.018)
    for y in (0.35, 0.77, 1.19):
        box(root, "Weathered gate rail", (5.2, 0.14, 0.09), (0, y, 0.04), WOOD, 0.018)
    for x in (-2.4, 0, 2.4):
        box(root, "Gate vertical stile", (0.15, 1.25, 0.12), (x, 0.78, 0), WOOD, 0.015)
    rod(root, "Iron gate diagonal brace", (-2.45, 0.20, -0.035), (2.45, 1.34, -0.035), 0.055, IRON, 4)
    for y in (0.36, 1.18):
        rod(root, "Gate hinge pin", (-2.68, y - 0.07, 0.10), (-2.68, y + 0.07, 0.10), 0.045, STEEL, 16)
        box(root, "Forged strap hinge", (0.65, 0.055, 0.026), (-2.25, y, 0.10), IRON, 0.008)
    tube(root, "Gate latch handle", [(2.38, 1.20, 0.13), (2.38, 1.30, 0.13), (2.56, 1.30, 0.13)], 0.025, BRASS)
    for side in (-1, 1):
        for i in range(4):
            at = (side * (3.4 + i * 0.75), 0.28, -0.12)
            ball(root, "Weathered mossy boundary stone", at, (0.50, 0.28, 0.36), CONCRETE if i % 2 else OLIVE, 12)
    return root


def rangefinder_readout_bank(parent):
    """A sealed three-window repeater, slaved to the optical measurements."""
    bank = group("OpticalMeasurementBank", parent)
    box(bank, "Radiused cast measurement repeater shell", (.60,.132,.068), (0,.162,.214), OLIVE,.019)
    box(bank, "Sealed rear cover gasket", (.576,.112,.007), (0,.162,.177), RUBBER,.012)
    for x in (-.257,.257):
        box(bank,"Measurement bank mounting saddle",(.055,.057,.12),(x,.103,.177),IRON,.008)
        rod(bank,"Bank saddle captive shoulder bolt",(x,.079,.241),(x,.079,.250),.005,BRASS,8)

    def outline(width,height,chamfer):
        return [(-width/2+chamfer,-height/2),(width/2-chamfer,-height/2),
                (width/2,-height/2+chamfer),(width/2,height/2-chamfer),
                (width/2-chamfer,height/2),(-width/2+chamfer,height/2),
                (-width/2,height/2-chamfer),(-width/2,-height/2+chamfer)]

    for name,title,unit,x in (("BearingReadout","AZT","DEG",-.19),
                              ("RangeReadout","RNG","METRES",0),
                              ("ElevationReadout","ELE","DEG",.19)):
        # A real open machined bezel leaves the numerical face recessed below
        # its glass and guard lip. There is no opaque plane over the live ink.
        outer=outline(.169,.071,.008)
        inner=outline(.145,.046,.004)
        vertices=[(x+u,.155+v,z) for z in (.245,.276) for ring in (outer,inner) for u,v in ring]
        faces=[]
        for i in range(8):
            j=(i+1)%8
            faces.extend([(i,j,8+j,8+i),(16+i,24+i,24+j,16+j),
                          (i,16+i,16+j,j),(8+i,8+j,24+j,24+i)])
        mesh(bank,title+" machined open brass window bezel",vertices,faces,BRASS,.0015)
        box(bank,title+" recessed black optical face",(.148,.049,.006),(x,.155,.250),BAKELITE,.004)
        lens=box(bank,title+" protected polished window glass",(.145,.046,.0015),(x,.155,.269),BLUE,.002)
        lens.data.materials.clear(); lens.data.materials.append(GLASS); del lens["atlas_palette"]
        for side in (-1,1):
            xx=x+side*.078
            rod(bank,title+" captive bezel screw",(xx,.155,.272),(xx,.155,.280),.0026,STEEL,12)
            box(bank,title+" bezel screw slot",(.0038,.0007,.001),(xx,.155,.2807),IRON,0)
        box(bank,title+" inset enamel identification plate",(.105,.022,.004),(x,.209,.252),IRON,.002)
        label(bank,title,(x,.209,.255),.017,CREAM)
        label(bank,unit,(x,.111,.254),.0085,CREAM)
        group(name,parent,(x,.155,.264))
        group(name+"Hit",parent,(x,.155,.264))
    # End screws are deliberately outside the three legends and apertures.
    bolts(bank,(0,.162,0),.572,.108,.254,.0038)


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
    for name,x,radius,palette in (("ZoomCoarseWheel",-.21,.066,RED),("ZoomFineWheel",.21,.042,BAKELITE)):
        wheel=cast_control_wheel(root,name,(x,-.008,.215),radius,palette)
        label(wheel,"Z",(0,0,.048),radius*.31,CREAM)
    rangefinder_readout_bank(root)
    control_button(root, "RecordRangeButton", (0, -0.058, 0.226), "NOTE", CREAM, 0.022)
    group("OpticalOrigin",root,(0,.015,-.208))
    box(root, "Quick-release tripod dovetail", (0.16, 0.035, 0.16), (0, -0.108, -0.015), IRON, 0.007)
    group("TripodMount", root, (0, -0.125, -0.015))
    brand = group("ForwardMakerPlate", root, (0, 0.03, -0.132))
    brand.rotation_euler.z = math.pi
    plaque(brand, "COINCIDENCE / Mk.IV", (0, 0, 0), 0.28, 0.04)
    # The compass is part of the instrument, not a room-mounted aid. Its
    # liquid-damped card and prism window remain legible beside the range drum.
    pod = group("IntegratedMagneticCompass", root, (0.225, 0.192, -0.10))
    for x in (-0.048, 0.048):
        box(pod, "Compass pod dovetail foot", (0.022, 0.105, 0.075), (x, -0.075, -0.014), IRON, 0.005)
        rod(pod, "Pod mounting bolt", (x, -0.035, 0.026), (x, -0.035, 0.038), 0.006, BRASS, 8)
    rod(pod, "Liquid-damped compass capsule", (0, -0.018, 0), (0, 0.012, 0), 0.068, OLIVE, 64)
    torus(pod, "Compass pod machined bezel", (0, 0.014, 0), 0.063, 0.006, BRASS, "y")
    for i in range(32):
        a = i * math.tau / 32
        rod(pod, "Pod bezel grip knurl", (math.cos(a) * 0.068, 0.007, math.sin(a) * 0.068), (math.cos(a) * 0.068, 0.019, math.sin(a) * 0.068), 0.0016, IRON, 6)
    compass_card(root, "RangeCompassCard", "RangeCompassNeedle", (0.225, 0.212, -0.10), 0.058)
    mesh(pod, "Range compass fixed lubber index", [(-0.004, 0.036, -0.065), (0.004, 0.036, -0.065), (0, 0.036, -0.055)], [(0, 2, 1)], RED, 0)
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
    cast_control_wheel(pan, "PanCoarseWheel", (-0.25, -0.13, 0.23), 0.095, RED)
    cast_control_wheel(pan, "PanFineWheel", (-0.10, -0.28, 0.25), 0.052, BAKELITE)
    cast_control_wheel(pan, "ElevationCoarseWheel", (0.25, -0.13, 0.23), 0.095, RED)
    cast_control_wheel(pan, "ElevationFineWheel", (0.10, -0.28, 0.25), 0.052, BAKELITE)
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


def build_table():
    root = group("AdjustableOakDraftingTable")
    deck_width, deck_depth = 5.60, 2.50
    paper_width, paper_depth = 5.20, 2.25
    base_half, hinge_y, hinge_z, clamp_radius = 2.40, .68, .90, 1.70
    side_x = deck_width / 2 - .03
    # The base stays upright. A real front hinge and slotted quadrants carry
    # the inclined deck; tilting the whole old table would tilt its legs too.
    for x in (-base_half, base_half):
        for z in (-0.80, 0.80):
            vertices = [(x + sx * half, y, z + sz * half)
                        for y, half in ((0.06, 0.045), (0.66, 0.067))
                        for sx, sz in ((-1, -1), (1, -1), (1, 1), (-1, 1))]
            mesh(root, "Tapered mortised oak drafting leg", vertices,
                 [(0, 3, 2, 1), (4, 5, 6, 7), (0, 1, 5, 4), (1, 2, 6, 5), (2, 3, 7, 6), (3, 0, 4, 7)], WOOD, 0.008)
            box(root, "Forged foot ferrule", (0.115, 0.11, 0.115), (x, 0.065, z), IRON, 0.012)
            box(root, "Leg mortise iron collar", (0.15, 0.12, 0.15), (x, 0.60, z), IRON, 0.009)
            for yy in (0.565, 0.635):
                rod(root, "Collar through bolt", (x - 0.085, yy, z), (x + 0.085, yy, z), 0.009, BRASS, 8)
        box(root, "Oak base side stretcher", (0.115, 0.12, 1.76), (x, 0.23, 0), WOOD, 0.012)
        box(root, "Level cast upper side rail", (0.12, 0.12, 1.76), (x, 0.63, 0), IRON, 0.012)
        rod(root, "Base diagonal tension stay", (x, 0.28, -0.72), (x, 0.59, 0.72), 0.020, BRASS, 20)
    for z in (-0.80, 0.80):
        box(root, "Through-tenoned oak cross stretcher", (4.98, 0.12, 0.11), (0, 0.23, z), WOOD, 0.012)
        box(root, "Level front and rear apron", (4.96, 0.14, 0.10), (0, 0.62, z), WOOD, 0.012)
    # The expanded sheet has its own braced furniture, not a scaled set of
    # old legs and oversized bolt heads. A centre stay prevents frame racking.
    rod(root, "Central base diagonal tie rod", (-2.32, .25, -.72), (2.32, .25, .72), .018, STEEL, 20)
    rod(root, "Opposed base diagonal tie rod", (-2.32, .25, .72), (2.32, .25, -.72), .018, STEEL, 20)
    box(root, "Crossed tie-rod diamond union", (.16,.045,.16), (0,.25,0), BRASS,.008, (0,math.pi/4,0))
    rod(root, "Full-width deck hinge shaft", (-2.70, hinge_y, hinge_z), (2.70, hinge_y, hinge_z), 0.030, STEEL, 40)
    for x in (-base_half, -1.50, 1.50, base_half):
        rod(root, "Interleaved brass hinge knuckle", (x - 0.11, hinge_y, hinge_z), (x + 0.11, hinge_y, hinge_z), 0.040, BRASS, 32)
    # True curved adjustment slots, with open gaps rather than painted strips.
    def quadrant_strip(x, inner, outer, begin, end):
        segments = max(2, round((end - begin) * 1.5))
        vertices = []
        for xx in (x - 0.012, x + 0.012):
            for radius in (inner, outer):
                for i in range(segments + 1):
                    a = math.radians(begin + (end - begin) * i / segments)
                    vertices.append((xx, hinge_y + math.sin(a) * radius, hinge_z - math.cos(a) * radius))
        n = segments + 1
        faces = []
        for i in range(segments):
            faces.extend(((i, i + 1, n + i + 1, n + i), (2 * n + i, 3 * n + i, 3 * n + i + 1, 2 * n + i + 1),
                          (i, 2 * n + i, 2 * n + i + 1, i + 1), (n + i, n + i + 1, 3 * n + i + 1, 3 * n + i)))
        faces.extend(((0, n, 3 * n, 2 * n), (n - 1, 3 * n - 1, 4 * n - 1, 2 * n - 1)))
        mesh(root, "Machined open quadrant adjustment slot", vertices, faces, IRON, 0.002)
    for side in (-1, 1):
        x = side * side_x
        quadrant_strip(x, clamp_radius-.04, clamp_radius-.02, 10, 58)
        quadrant_strip(x, clamp_radius+.02, clamp_radius+.04, 10, 58)
        quadrant_strip(x, clamp_radius-.04, clamp_radius+.04, 10, 11.5)
        quadrant_strip(x, clamp_radius-.04, clamp_radius+.04, 56.5, 58)
        rod(root, "Quadrant rear floor-frame brace", (side * base_half, 0.63, -0.80), (x, .95, -0.67), 0.028, STEEL, 24)
        for angle in (15,25,35,45,55):
            a = math.radians(angle)
            tick = group("Engraved drafting angle scale", root, (x+side*.018, hinge_y+math.sin(a)*(clamp_radius+.08), hinge_z-math.cos(a)*(clamp_radius+.08)))
            tick.rotation_euler.z = side*math.pi/2
            label(tick, str(angle), (0,0,0), .019, CREAM)
    pivot = group("DeckPivot", root, (0, hinge_y, hinge_z), True)
    pivot.rotation_euler.x = math.radians(38)
    for side, suffix in ((-1,"L"),(1,"R")):
        x = side*side_x
        rod(pivot, "Sliding quadrant clamp threaded spindle", (x-.155,0,-clamp_radius), (x+.155,0,-clamp_radius), .016, BRASS, 28)
        for offset in (-.022,.022):
            rod(pivot, "Clamp polished slotted-quadrant washer", (x+offset-side*.006,0,-clamp_radius), (x+offset+side*.006,0,-clamp_radius), .047, STEEL, 32)
        wheel = handwheel(pivot, "SideClampWheel"+suffix, (side*(side_x+.13),0,-clamp_radius), .085, BAKELITE, "x")
        wheel["dynamic_part"] = True
        rod(wheel, "Side clamp crank spindle", (side*.015,.085,0), (side*.075,.085,0), .009, STEEL, 20)
        rod(wheel, "Side clamp rotating bakelite grip", (side*.055,.085,0), (side*.110,.085,0), .013, BAKELITE, 20)
        hit = group("SideClampWheel"+suffix+"Hit", wheel, (side*.12,0,0))
        hit.rotation_euler.z = side*math.pi/2
    deck = group("HingedDraftingDeck", pivot, (0, .052, -deck_depth/2), True)
    box(deck, "Thick oiled oak drafting slab", (deck_width, 0.104, deck_depth), (0, -0.052, 0), WOOD, 0.025)
    box(deck, "Inset steel linen mounting bed", (deck_width-.28, 0.012, deck_depth-.08), (0, -0.002, 0), IRON, 0.008)
    for x in (-deck_width/2+.04, deck_width/2-.04):
        box(deck, "Brass bound drafting-board edge", (0.026, 0.055, deck_depth-.03), (x, -0.016, 0), BRASS, 0.005)
        box(deck, "Oak underside deck bearer", (0.13, 0.14, deck_depth-.12), (x * 0.87, -0.118, 0), WOOD, 0.010)
    box(deck, "Centre deck underside stiffening bearer", (.12,.13,deck_depth-.12), (0,-.118,0), WOOD,.010)
    box(deck, "Raised front pencil retaining lip", (deck_width-.08, 0.035, 0.045), (0, 0.014, deck_depth/2-.025), WOOD, 0.008)
    width, height = paper_width, paper_depth
    vertices = [(-width / 2, 0.008, -height / 2), (width / 2, 0.008, -height / 2),
                (width / 2, 0.008, height / 2), (-width / 2, 0.008, height / 2)]
    paper = mesh(deck, "Linen-backed inset plotting sheet", vertices, [(0, 3, 2, 1)], PAPER, 0)
    paper.data.materials.clear()
    paper.data.materials.append(CHART)
    del paper["atlas_palette"]
    uv = paper.data.uv_layers.new(name="Chart UV")
    coords = ((0, 1), (1, 1), (1, 0), (0, 0))
    for poly in paper.data.polygons:
        for loop in poly.loop_indices:
            uv.data[loop].uv = coords[paper.data.loops[loop].vertex_index]
    anchor = group("MapPaperAnchor", deck, (0, 0.011, 0))
    anchor.rotation_euler.x = -math.pi / 2
    for x in (-2.28, 0, 2.28):
        box(deck, "Spring steel map retaining clip", (0.15, 0.015, 0.055), (x, 0.018, -paper_depth/2-.015), STEEL, 0.005)
        rod(deck, "Map clip hinge pin", (x - 0.075, 0.026, -paper_depth/2-.030), (x + 0.075, 0.026, -paper_depth/2-.030), 0.004, BRASS, 16)
    rod(deck, "Hexagonal plotting pencil in edge tray", (-deck_width/2+.10, 0.032, .78), (-deck_width/2+.10, 0.032, 1.20), 0.007, RED, 6)
    rod(deck, "Exposed graphite pencil point", (-deck_width/2+.10, 0.032, 1.20), (-deck_width/2+.10, 0.032, 1.23), 0.007, WOOD, 6, 0)
    plaque(root, "FIELD PLOTTER / PATTERN 09", (0, 0.59, hinge_z-.007), 1.04, 0.065)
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
    box(root, "Card stock feed cassette", (0.21, 0.09, 0.16), (0.10, 1.31, -0.04), BAKELITE, 0.014)
    for i in range(5):
        box(root, "Stacked blank card stock", (0.13, 0.002, 0.09), (0.10, 1.36 + i * 0.002, -0.04), PAPER, 0.001)
    rod(root, "Card print push-button collar", (-0.32, 1.28, 0.16), (-0.32, 1.31, 0.16), 0.085, BRASS, 32)
    rod(root, "Large red PRINT push-button", (-0.32, 1.31, 0.16), (-0.32, 1.35, 0.16), 0.066, RED, 32)
    group("PrintButtonAnchor", root, (-0.32, 1.365, 0.16))
    box(root, "Card format selector cast top riser", (.33,.16,.11), (.29,1.35,.20), OLIVE, .018)
    bolts(root, (.29,1.35,0), .27,.11,.259,.006)
    selector = knob(root, "CardKindWheel", (.29,1.35,.29), .045)
    selector["dynamic_part"] = True
    group("CardKindWheelHit", selector, (0,0,.078))
    readout_pod(root, "CardKindReadout", (.02,1.35,.28), .20,.056)
    plaque(root, "FIELD / RADIOS", (.15,1.445,.24), .43,.038)
    plaque(root, "PRINT DATA CARD", (0, 1.12, 0.38), 0.72, 0.11)
    box(root, "Card output slot", (0.17, 0.020, 0.018), (0.10, 1.015, 0.381), BAKELITE, 0.006)
    box(root, "Separate data-card delivery tray", (0.23, 0.035, 0.25), (0.10, 0.985, 0.53), IRON, 0.013)
    for side in (-1, 1):
        box(root, "Card tray raised edge", (0.012, 0.045, 0.23), (0.10 + side * 0.109, 1.008, 0.53), OLIVE, 0.004)
    group("OutputTrayAnchor", root, (0.10, 0.998, 0.53))
    plaque(root, "COLLECT CARD", (0.10, 0.974, 0.661), 0.25, 0.045)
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


def compass_card(parent, card_name, needle_name, at, radius):
    """Independent horizontal magnetic parts, north along local -Z."""
    card = group(card_name, parent, at, True)
    face_disc(card, "Engraved graduated floating card", (0, 0.001, 0), radius, None, True, COMPASS)
    needle = group(needle_name, parent, (at[0], at[1] + 0.006, at[2]), True)
    mesh(needle, "North red magnetic pointer", [(-radius * 0.085, 0, 0), (0, 0, -radius * 0.83), (radius * 0.085, 0, 0)], [(0, 2, 1)], RED, 0)
    mesh(needle, "South luminous magnetic pointer", [(-radius * 0.085, 0, 0), (radius * 0.085, 0, 0), (0, 0, radius * 0.72)], [(0, 2, 1)], CREAM, 0)
    ball(parent, "Jewelled magnetic spindle", (at[0], at[1] + 0.008, at[2]), (radius * 0.08, radius * 0.035, radius * 0.08), BRASS)


def prism_housing(parent, name, at, width, height):
    """A deep lens hood and machined bezel, with room for live optical figures."""
    prism = group(name, parent, at)
    profile = [(-width * 0.5, -height * 0.68, -0.025), (width * 0.5, -height * 0.68, -0.025),
               (width * 0.5, height * 0.68, -0.025), (-width * 0.5, height * 0.68, -0.025),
               (-width * 0.46, -height * 0.58, 0.008), (width * 0.46, -height * 0.58, 0.008),
               (width * 0.46, height * 0.58, 0.008), (-width * 0.46, height * 0.58, 0.008)]
    mesh(prism, "Faceted brass reading prism", profile, [(0, 1, 5, 4), (1, 2, 6, 5), (2, 3, 7, 6), (3, 0, 4, 7), (0, 3, 2, 1)], BRASS, 0.003)
    box(prism, "Optical reading recess", (width * 0.91, height, 0.008), (0, 0, 0.006), BAKELITE, 0.003)
    for side in (-1, 1):
        box(prism, "Prism lateral light shield", (0.006, height * 1.30, 0.026), (side * width * 0.50, 0, 0.007), IRON, 0.002)
        rod(prism, "Prism focus trunnion", (side * width * 0.53, -0.008, -0.006), (side * width * 0.53, 0.012, -0.006), 0.006, BAKELITE, 16)
    box(prism, "Prism upper light hood", (width * 1.08, 0.007, 0.033), (0, height * 0.63, 0.005), IRON, 0.002)
    for x in (-width * 0.42, width * 0.42):
        rod(prism, "Prism retaining screw", (x, -height * 0.72, -0.004), (x, -height * 0.72, 0.004), 0.0025, STEEL, 8)
    return prism


def sighting_frame(parent):
    # A true open frame: target scenery shows through the aperture, including
    # at the exact principal ray. The hairline is authored geometry, not HUD.
    outer = [(-0.065, 0.050), (0.065, 0.050), (0.078, 0.063), (0.078, 0.217),
             (0.065, 0.230), (-0.065, 0.230), (-0.078, 0.217), (-0.078, 0.063)]
    inner = [(-0.045, 0.075), (0.045, 0.075), (0.055, 0.085), (0.055, 0.195),
             (0.045, 0.205), (-0.045, 0.205), (-0.055, 0.195), (-0.055, 0.085)]
    vertices = [(x, y, z) for z in (-0.105, -0.095) for ring in (outer, inner) for x, y in ring]
    faces = []
    for i in range(8):
        j = (i + 1) % 8
        faces.extend(((i, j, j + 8, i + 8), (i + 16, i + 24, j + 24, j + 16),
                      (i, i + 16, j + 16, j), (i + 8, j + 8, j + 24, i + 24)))
    lid = group("RaisedSightingLid", parent)
    mesh(lid, "Bevelled open lensatic sight frame", vertices, faces, OLIVE, 0.0025)
    for y in (0.075, 0.205):
        box(lid, "Hairline tension socket", (0.010, 0.009, 0.008), (0, y, -0.094), BRASS, 0.0015)
    rod(lid, "Fine luminous target sight wire", (0, 0.079, -0.093), (0, 0.201, -0.093), 0.00055, CREAM, 8)
    rod(lid, "Principal ray sight crossbar", (-0.007, 0.14, -0.093), (0.007, 0.14, -0.093), 0.00045, CREAM, 8)
    for x in (-0.056, 0.056):
        box(lid, "Cast sight lid hinge cheek", (0.018, 0.042, 0.028), (x, 0.038, -0.087), OLIVE, 0.003)
        rod(lid, "Lid hinge captive screw", (x - 0.012, 0.025, -0.087), (x + 0.012, 0.025, -0.087), 0.005, BRASS, 16)
    group("CompassSight", parent, (0, 0.14, -0.10))


def build_compass():
    root = group("PrismaticSightingCompass")
    rod(root, "Ribbed bakelite compass capsule", (0, -0.020, 0), (0, 0.009, 0), 0.087, BAKELITE, 64)
    rod(root, "Olive compass cast lower shell", (0, -0.024, 0), (0, -0.015, 0), 0.090, OLIVE, 64)
    torus(root, "Milled brass liquid capsule rim", (0, 0.011, 0), 0.080, 0.006, BRASS, "y")
    torus(root, "Inner compass glass retaining ring", (0, 0.016, 0), 0.075, 0.0018, STEEL, "y")
    compass_card(root, "CompassCard", "CompassNeedle", (0, 0.013, 0), 0.073)
    mesh(root, "Fixed luminous lubber index", [(-0.004, 0.025, -0.081), (0.004, 0.025, -0.081), (0, 0.025, -0.070)], [(0, 2, 1)], RED, 0)
    for i in range(48):
        a = i * math.tau / 48
        box(root, "Machined compass bezel knurl", (0.003, 0.017, 0.004), (math.cos(a) * 0.087, -0.002, math.sin(a) * 0.087), IRON, 0.0007, (0, -a, 0))
    sighting_frame(root)
    rod(root, "Full-width opening sight hinge", (-0.064, 0.025, -0.087), (0.064, 0.025, -0.087), 0.006, BRASS, 24)
    for x in (-0.04, 0, 0.04):
        rod(root, "Hinge interleaved barrel", (x - 0.010, 0.025, -0.087), (x + 0.010, 0.025, -0.087), 0.0072, OLIVE, 20)
    # The prism projects the floating card into a separate recessed window.
    # Runtime figures are physical inscriptions within this machined housing.
    prism_housing(root, "MagnifyingCardPrism", (0, 0.035, 0.107), 0.125, 0.035)
    group("CompassBearingReadout", root, (0, 0.035, 0.12))
    group("CompassReadingHit", root, (0, 0.035, 0.12))
    label(root, "MAGNETIC / DEGREES", (0, 0.071, 0.111), 0.008, CREAM)
    label(root, "ALIGN SIGHT WIRE", (0, 0.216, -0.089), 0.0065, CREAM)
    for x in (-0.081, 0.081):
        rod(root, "Compass strap eye bracket", (x, -0.015, 0.039), (x, -0.015, 0.061), 0.006, BRASS, 12)
    tube(root, "Stitched leather compass hand loop", [(-0.081, -0.015, 0.050), (-0.110, -0.035, 0.050), (-0.095, -0.073, 0.045), (0, -0.084, 0.040), (0.095, -0.073, 0.045), (0.110, -0.035, 0.050), (0.081, -0.015, 0.050)], 0.009, LEATHER)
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


def build_board():
    root = group("RadioProcedureBoard")
    box(root, "Aged timber instruction board", (1.42, 0.78, 0.044), (0, 0, 0), WOOD, 0.013)
    box(root, "Painted instruction field", (1.32, 0.70, 0.008), (0, 0, 0.028), PAPER, 0.003)
    group("InstructionTextAnchor", root, (0, 0.32, 0.036))
    bolts(root, (0, 0, 0), 1.32, 0.68, 0.038, 0.009)
    # At its 1.25 runtime scale the top plates meet the 3.4m ceiling. The
    # folded straps sit on the timber borders, clear of the printed drill.
    strap_profile = [(0.255, 0.027), (0.385, 0.027), (0.429, -0.032),
                     (0.438, -0.032), (0.438, -0.085), (0.432, -0.085),
                     (0.432, -0.039), (0.380, 0.021), (0.255, 0.021)]
    for x in (-0.68, 0.68):
        vertices = [(xx, y, z) for xx in (x - 0.016, x + 0.016) for y, z in strap_profile]
        count = len(strap_profile)
        faces = [tuple(reversed(range(count))), tuple(range(count, count * 2))]
        faces += [(i, (i + 1) % count, (i + 1) % count + count, i + count) for i in range(count)]
        mesh(root, "Bent worn brass suspension strap", vertices, faces, BRASS, 0.001)
        box(root, "Ceiling suspension mounting plate", (0.14, 0.006, 0.12), (x, 0.438, -0.045), IRON, 0.003)
        for z in (-0.084, -0.007):
            rod(root, "Ceiling captive threaded stud", (x, 0.425, z), (x, 0.450, z), 0.007, BRASS, 12)
            rod(root, "Ceiling suspension hex nut", (x, 0.425, z), (x, 0.435, z), 0.012, STEEL, 6)
        for y in (0.282, 0.355):
            rod(root, "Board suspension face stud", (x, y, 0.018), (x, y, 0.040), 0.009, BRASS, 8)
            box(root, "Suspension stud screwdriver slot", (0.010, 0.0018, 0.002), (x, y, 0.041), IRON, 0)
    return root


def build_valley_ridge():
    root = group("SculptedOuterValleyRidge")
    columns, rows = 129, 49
    vertices = []
    for row in range(rows):
        north = row * 2200.0 / (rows - 1)
        for col in range(columns):
            east = -4800.0 + col * 9600.0 / (columns - 1)
            crest = 920.0 + math.sin(east / 730.0) * 190.0 + math.sin(east / 263.0) * 65.0
            peak = 265.0 + abs(math.sin(east / 670.0 + 0.7)) * 125.0 + math.sin(east / 181.0) * 35.0
            front = peak * max(0.0, 1.0 - abs(north - crest) / (700.0 + 65.0 * math.sin(east / 330.0))) ** 1.10
            rear_crest = 1660.0 + math.sin(east / 610.0 + 1.1) * 165.0
            rear = (290.0 + abs(math.sin(east / 510.0)) * 145.0) * max(0.0, 1.0 - abs(north - rear_crest) / 690.0) ** 1.08
            spur = 72.0 * abs(math.sin(east / 235.0 + north / 540.0)) * max(0.0, 1.0 - abs(north - 570.0) / 650.0)
            height = max(front, rear, spur)
            # Narrow incisions run down folded shoulders instead of making rounded hills.
            drainage = (1.0 - abs(math.sin(east / 157.0 + north / 1150.0))) ** 7
            height -= drainage * 36.0 * min(1.0, height / 230.0)
            height += (math.sin(east / 89.0 + north / 143.0) * 5.0 + math.sin(east / 37.0 - north / 73.0) * 2.5) * min(1.0, height / 100.0)
            fade = min(1.0, north / 280.0) * min(1.0, (2200.0 - north) / 180.0) * min(1.0, (4800.0 - abs(east)) / 420.0)
            vertices.append((east, max(0.0, height * max(0.0, fade)), -north))
    faces = []
    for row in range(rows - 1):
        for col in range(columns - 1):
            a = row * columns + col
            if (row + col) % 2:
                faces.extend(((a, a + 1, a + columns), (a + 1, a + columns + 1, a + columns)))
            else:
                faces.extend(((a, a + 1, a + columns + 1), (a, a + columns + 1, a + columns)))
    mountain = mesh(root, "Edited folded ridgelines with erosion spurs", vertices, faces, CANVAS, 0)
    mountain["terrain_surface"] = True
    # Material boundaries follow exposed slope and altitude, not random blobs.
    for polygon in mountain.data.polygons:
        altitude = sum(mountain.data.vertices[i].co.z for i in polygon.vertices) / len(polygon.vertices)
        steepness = 1.0 - abs(polygon.normal.z)
        stripe = math.sin(polygon.center.x / 460.0 + polygon.center.y / 570.0)
        polygon.material_index = CONCRETE if steepness > .24 or altitude > 345.0 else OLIVE if stripe > .25 else CANVAS
        polygon.use_smooth = True
    return root


def turned_profile(parent, name, profile, at, palette=OLIVE, segments=48):
    """Revolve an edited solid/hollow profile, including real inner surfaces."""
    vertices, rings = [], []
    for radius, height in profile:
        if radius == 0:
            rings.append([len(vertices)])
            vertices.append((at[0], at[1] + height, at[2]))
        else:
            ring = []
            for i in range(segments):
                a = i * math.tau / segments
                ring.append(len(vertices))
                vertices.append((at[0] + math.cos(a) * radius, at[1] + height, at[2] + math.sin(a) * radius))
            rings.append(ring)
    faces = []
    for first, second in zip(rings[:-1], rings[1:]):
        for i in range(segments):
            j = (i + 1) % segments
            if len(first) == 1:
                faces.append((first[0], second[j], second[i]))
            elif len(second) == 1:
                faces.append((first[i], first[j], second[0]))
            else:
                faces.append((first[i], first[j], second[j], second[i]))
    obj = mesh(parent, name, vertices, faces, palette, 0.001)
    for poly in obj.data.polygons: poly.use_smooth = True
    return obj


def add_room_details(parent):
    shelf = group("PersonalEquipmentWallShelf", parent, (-1.35, 2.26, 3.84))
    shelf.rotation_euler.z = math.pi
    box(shelf, "Oak shelf with worn rounded nosing", (1.25, 0.045, 0.35), (0, 0, 0.18), WOOD, 0.012)
    for x in (-0.48, 0.48):
        box(shelf, "Shelf riveted wall mounting strap", (0.045, 0.36, 0.035), (x, -0.10, 0.02), IRON, 0.006)
        rod(shelf, "Shelf diagonal forged bracket", (x, -0.25, 0.035), (x, -0.023, 0.31), 0.014, IRON, 12)
        bolts(shelf, (x, -0.09, 0), 0.024, 0.25, 0.044, 0.005)
    turned_profile(shelf, "Hollow enamel coffee mug", [(0, 0), (.032, 0), (.043, .006), (.045, .085), (.044, .100), (.038, .104), (.035, .096), (.035, .014), (0, .014)], (-0.38, .025, .22), CREAM)
    torus(shelf, "Rolled chipped enamel mug rim", (-0.38, .125, .22), .041, .003, IRON, "y")
    tube(shelf, "Curved mug handle", [(-.339, .106, .22), (-.315, .108, .22), (-.300, .087, .22), (-.305, .058, .22), (-.338, .050, .22)], .006, CREAM)
    turned_profile(shelf, "Ribbed insulated field thermos", [(0, 0), (.038, 0), (.046, .012), (.046, .230), (.041, .250), (.031, .263), (.031, .282), (0, .282)], (-.15, .025, .18), OLIVE)
    for yy in (.05, .08, .20, .23):
        torus(shelf, "Thermos machined body band", (-.15, yy, .18), .046, .003, BRASS, "y")
    turned_profile(shelf, "Thermos screw-on drinking cup", [(0, 0), (.035, 0), (.038, .006), (.038, .045), (.032, .051), (0, .051)], (-.15, .275, .18), BAKELITE)
    for i, color in enumerate((LEATHER, OLIVE, RED, WOOD)):
        x = .10 + i * .075
        box(shelf, "Bound field manual paper block", (.055, .235 + i * .01, .205), (x, .147 + i * .005, .20), PAPER, .003)
        for xx in (-.034, .034):
            box(shelf, "Field manual cloth-bound cover", (.009, .255 + i * .01, .225), (x + xx, .147 + i * .005, .20), color, .003)
        box(shelf, "Embossed cloth manual spine", (.072, .255 + i * .01, .013), (x, .147 + i * .005, .315), color, .004)
        label(shelf, "FIELD\n09", (x, .18, .323), .012, BRASS)
        for yy in (.08, .24):
            box(shelf, "Manual spine gilt rule", (.049, .003, .001), (x, yy, .323), BRASS, 0)
    phones = group("HangingPaddedHeadphones", shelf, (.40, -.36, .18))
    band = [(math.cos(i * math.pi / 20) * .12, .12 + math.sin(i * math.pi / 20) * .12, 0) for i in range(21)]
    tube(phones, "Spring steel headphone band", band, .008, STEEL)
    tube(phones, "Padded leather headphone headband", band[3:-3], .013, LEATHER)
    for side in (-1, 1):
        ball(phones, "Bakelite headphone ear shell", (side * .12, .09, 0), (.033, .059, .048), BAKELITE, 24)
        ball(phones, "Soft headphone earpad", (side * .104, .09, .005), (.025, .049, .039), RUBBER, 24)
        rod(phones, "Headphone articulated hanger", (side * .12, .12, 0), (side * .12, .19, 0), .006, BRASS, 16)
    tube(phones, "Headphone lead on wall hook", [(.12, .065, 0), (.16, .035, .01), (.17, -.02, -.03), (.12, -.02, -.07)], .004, RUBBER)
    rod(shelf, "Headphone brass wall hook", (.40, -.02, .03), (.40, -.10, .15), .010, BRASS, 16)
    rack = group("WallMountedToolRack", parent, (-5.35, 2.65, 1.20))
    rack.rotation_euler.z = math.pi / 2
    box(rack, "Tool rack oak mounting board", (.92, .48, .035), (0, 0, 0), WOOD, .012)
    bolts(rack, (0, 0, 0), .84, .40, .025, .008)
    plaque(rack, "TOOLS / RETURN AFTER USE", (0, .177, .030), .76, .043)
    for i, x in enumerate((-.32, -.16, .02)):
        rod(rack, "Tool hanging hook", (x, .11, .025), (x, .11, .068), .006, BRASS, 12)
        if i < 2:
            rod(rack, "Forged spanner shank", (x, -.16, .064), (x, .055, .064), .014 if i == 0 else .010, STEEL, 8)
            for side in (-1, 1):
                rod(rack, "Open-jaw spanner prong", (x + side * .021, .038, .064), (x + side * .034, .095, .064), .010, STEEL, 8)
            torus(rack, "Ring-end spanner", (x, -.17, .064), .022, .007, STEEL)
        else:
            rod(rack, "Screwdriver fluted bakelite grip", (x, -.13, .064), (x, -.045, .064), .024, RED, 12)
            rod(rack, "Screwdriver hardened shaft", (x, -.045, .064), (x, .10, .064), .005, STEEL, 12)
            box(rack, "Screwdriver flat blade", (.012, .025, .003), (x, .108, .064), STEEL, .001)
    for coil in range(5):
        torus(rack, "Coiled spare insulated wire", (.28, -.03, .07 + coil * .007), .105 - coil * .006, .004, RUBBER)
    tube(rack, "Spare wire tucked loose end", [(.28, -.13, .07), (.33, -.18, .07), (.39, -.12, .07)], .004, RUBBER)


def add_roof_windsock(roof):
    """Swivel, real open cloth shell and articulated stitched fabric sections."""
    # Preserve the tall fixed mast as its own batch. Joining it to the rail
    # makes the entire skyline look occupied to the optical near-clip test.
    support = group("RoofWindsockMast", roof, dynamic=True)
    rod(support, "Windsock upper mast bridge", (-5.31,5.98,-2.12), (-5.31,5.98,-1.08), .027, STEEL, 28)
    for z in (-2.12,-1.08):
        rod(support, "Windsock bridge bolted riser", (-5.31,5.75,z), (-5.31,5.99,z), .026, OLIVE, 28)
        rod(support, "Windsock mast diagonal web", (-5.31,5.97,z), (-5.31,6.80,-1.6), .018, STEEL, 24)
    rod(support, "Extended galvanised windsock spindle", (-5.31,5.97,-1.60), (-5.31,7.96,-1.60), .033, STEEL, 32)
    for y in (7.90,7.94):
        torus(support, "Greased swivel bearing collar", (-5.31,y,-1.60), .033,.008,BRASS,"y")
    # The mouth hangs downwind of an overhead swivel arm. Even a fully
    # drooping sock cannot strike its own mast or the instrument rain hood.
    yaw = group("WindsockPivot", roof, (-5.31,7.65,-1.60), True)
    box(yaw,"Cast swivel-arm counterweight",(.14,.09,.18),(0,.30,-.15),IRON,.012)
    for side in (-1,1):
        tube(yaw,"Forged overhead fork supporting tilting mouth ring",[(0,.30,0),(side*.17,.30,.45),(side*.238,.30,.65),(side*.238,0,.65)],.012,IRON)
        rod(yaw,"Windsock mouth trunnion pin",(side*.210,0,.65),(side*.255,0,.65),.016,BRASS,24)
    pitch = group("WindsockPitch",yaw,(0,0,.65),True)
    pitch.rotation_euler.x = math.radians(14)
    torus(pitch,"Rolled windsock mouth hoop",(0,0,0),.22,.008,STEEL)
    torus(pitch,"Reinforced sewn inlet webbing",(0,0,.012),.220,.006,CREAM)
    for i in range(8):
        a=i*math.tau/8
        x,y=math.cos(a)*.22,math.sin(a)*.22
        torus(pitch,"Brass mouth lacing eyelet",(x,y,.014),.0065,.0018,BRASS)
        tube(pitch,"Windsock hoop cotton tie",[(x,y,-.012),(x*1.025,y*1.025,.010),(x,y,.032)],.0024,CREAM)
    length, sections, circum = 1.55,6,48
    segment_length=length/sections
    owner=pitch
    def cloth_point(distance,a,inside=False):
        radius=.22+(.065-.22)*distance/length
        envelope=min(1,distance/.12)
        radius+=envelope*(.0038*math.sin(a*7+distance*8)+.0020*math.sin(a*13-distance*11))
        if inside:radius-=.0018
        return math.cos(a)*radius,math.sin(a)*radius
    for section in range(sections):
        cloth=group("WindsockCloth%d"%(section+1),owner,(0,0,0 if section==0 else segment_length),True)
        vertices=[];rings=9
        for inside in (False,True):
            for row in range(rings):
                z=row*segment_length/(rings-1);distance=section*segment_length+z
                for col in range(circum):
                    x,y=cloth_point(distance,col*math.tau/circum,inside)
                    vertices.append((x,y,z))
        faces=[];layer=rings*circum
        for row in range(rings-1):
            for col in range(circum):
                nxt=(col+1)%circum;a=row*circum+col;b=row*circum+nxt
                faces.extend(((a,b,b+circum,a+circum),(a+layer,a+circum+layer,b+circum+layer,b+layer)))
        for row in (0,rings-1):
            for col in range(circum):
                nxt=(col+1)%circum;a=row*circum+col;b=row*circum+nxt
                faces.append((a,a+layer,b+layer,b))
        fabric=mesh(cloth,"Shaped double-wall woven windsock stripe",vertices,faces,RED if section%2==0 else CREAM,0)
        for poly in fabric.data.polygons:poly.use_smooth=True
        for z in (.006,segment_length-.006):
            points=[]
            for i in range(circum+1):
                a=i*math.tau/circum;x,y=cloth_point(section*segment_length+z,a)
                points.append((x*1.006,y*1.006,z))
            tube(cloth,"Folded windsock stripe seam piping",points,.0018,CREAM)
        for seam in range(3):
            a=seam*math.tau/3
            for stitch in range(7):
                z=.018+stitch*.034
                points=[]
                for zz in (z,z+.009):
                    x,y=cloth_point(section*segment_length+zz,a)
                    points.append((x*1.009,y*1.009,zz))
                tube(cloth,"Individual cotton lock stitch",points,.0010,CREAM)
        owner=cloth
    group("WindsockTailAnchor",owner,(0,0,segment_length))


def add_roof_access(parent):
    stairs = group("ObservationRoofStairs", parent, dynamic=True)
    group("StairBaseAnchor", stairs, (4.55, 0, 1.20))
    group("StairTopAnchor", stairs, (4.55, 3.60, -2.80))
    roof = group("WalkableObservationRoof", parent, dynamic=True)
    group("RoofDeckAnchor", roof, (0, 3.60, 0))
    # The flight is built in its original work frame, then turned west as a
    # complete authored assembly. The roof cutout uses the final room frame.
    shaft = group("RoofStairwellFrame", roof, dynamic=True)
    opening = (-.10, 2.15, -3.95, -2.40)
    left, right, front, rear = opening
    group("RoofOpeningMinAnchor", roof, (left, 3.6, front))
    group("RoofOpeningMaxAnchor", roof, (right, 3.6, rear))
    # A real cut slab, not a black painted hatch. Its underside stays at3.40m.
    for x0, x1, z0, z1 in ((-5.8, left, -4.3, 4.3), (right, 5.8, -4.3, 4.3),
                           (left, right, -4.3, front), (left, right, rear, 4.3)):
        box(roof, "Cut reinforced-concrete roof slab", (x1-x0, .18, z1-z0), ((x0+x1)/2, 3.49, (z0+z1)/2), CONCRETE, .004)
    # Continuous plate cells include inset dark seam bands without overlapping
    # coplanar faces. Every walkable point is exactly roofY3.60.
    east = {-5.8, 5.8, left, right}
    north = {-4.3, 4.3, front, rear}
    for i in range(-5, 6): east.update((i-.007, i+.007))
    for i in range(-4, 5): north.update((i-.007, i+.007))
    east, north = sorted(east), sorted(north)
    vertices, faces, palettes = [], [], []
    for x0, x1 in zip(east[:-1], east[1:]):
        for z0, z1 in zip(north[:-1], north[1:]):
            x, z = (x0+x1)/2, (z0+z1)/2
            if left < x < right and front < z < rear: continue
            index = len(vertices)
            vertices += [(x0, 3.6, z0), (x1, 3.6, z0), (x1, 3.6, z1), (x0, 3.6, z1)]
            faces.append((index, index+3, index+2, index+1))
            palettes.append(IRON if x1-x0 < .02 or z1-z0 < .02 else FLOOR)
    deck = mesh(roof, "Continuous seamed traction-plate roof deck", vertices, faces, FLOOR, 0)
    for poly, palette in zip(deck.data.polygons, palettes): poly.material_index = palette
    for x in (3.73, 5.32):
        box(shaft, "Stairwell cut-edge steel channel", (.075, .19, 2.33), (x, 3.495, -1.625), IRON, .008)
        box(shaft, "Raised stairwell safety curb", (.040, .10, 2.25), (x, 3.65, -1.625), BRASS, .004)
    for z in (-2.77, -.48):
        box(shaft, "Hatch end folded steel flashing", (1.62, .035, .07), (4.525, 3.585, z), STEEL, .005)
    # Edited C-channel stringers. The open channel points into the stair.
    section = [(-.05,-.10), (.05,-.10), (.05,-.085), (-.035,-.085),
               (-.035,.085), (.05,.085), (.05,.10), (-.05,.10)]
    for side, x in ((1, 3.90), (-1, 5.20)):
        vertices = []
        for y, z in ((-.08, 1.20), (3.52, -2.80)):
            for u, v in section:
                vertices.append((x+side*u, y+v*.743294146, z+v*.668964732))
        n = len(section)
        faces = [tuple(reversed(range(n))), tuple(range(n,n*2))]
        faces += [(i,(i+1)%n,(i+1)%n+n,i+n) for i in range(n)]
        mesh(stairs, "Rolled open-channel stair stringer", vertices, faces, IRON, .003)
        box(stairs, "Stringer bolted floor shoe", (.23,.04,.34), (x,.045,1.16), IRON, .009)
        for xx in (-.075,.075):
            rod(stairs, "Stringer floor anchor stud", (x+xx,.03,1.12), (x+xx,.10,1.12), .010, BRASS, 8)
    for i in range(20):
        height = (i+1)*.18
        centre = 1.20-(i+.5)*.20
        for x in (3.93,5.17):
            box(stairs, "Tread outer folded flange", (.045,.045,.19), (x,height-.0225,centre), IRON, .003)
            box(stairs, "Stringer tread mounting cleat", (.022,.14,.10), (x,height-.085,centre), STEEL, .003)
            rod(stairs, "Tread cleat through bolt", (x-.027,height-.08,centre), (x+.027,height-.08,centre), .008, BRASS, 8)
        # Open, intersecting bars form actual holes through every tread.
        for bar in range(17):
            x = 3.97+bar*(1.16/16)
            box(stairs, "Serrated stair grating bearing bar", (.013,.027,.175), (x,height-.0135,centre), STEEL, .0015)
        for offset in (-.058,.058):
            box(stairs, "Stair grating cross rod", (1.22,.018,.012), (4.55,height-.026,centre+offset), IRON, .002)
        box(stairs, "Folded worn tread nosing", (1.28,.045,.022), (4.55,height-.0225,centre+.095), BRASS, .003)
        for x in (3.98,5.12):
            rod(stairs, "Tread fixing hex bolt", (x,height-.008,centre+.060), (x,height+.008,centre+.060), .008, IRON, 6)
    # Railings follow the rise. Turning the finished flight west gives a clear
    # east approach and open west landing, away from the radio cabinet.
    for x in (3.88,5.22):
        for k in range(6):
            z = 1.20-k*.80
            y = k*.72
            rod(stairs, "Stair safety stanchion", (x,y+.02,z), (x,y+1.04,z), .025, IRON, 20)
            box(stairs, "Stair handrail welded gusset", (.065,.13,.04), (x,y+.10,z), STEEL, .005)
        for above, radius in ((1.04,.029),(.54,.019)):
            rod(stairs, "Continuous inclined handrail", (x,above,1.22), (x,3.60+above,-2.82), radius, BRASS if above>1 else IRON, 24)
    def guard(a, b, owner=roof):
        length = math.dist(a,b)
        count = max(1,math.ceil(length/1.6))
        for i in range(count+1):
            f=i/count;x=a[0]+(b[0]-a[0])*f;z=a[2]+(b[2]-a[2])*f
            box(owner, "Roof rail bolted footplate", (.15,.025,.15), (x,3.6125,z), IRON, .004)
            rod(owner, "Roof safety rail stanchion", (x,3.62,z), (x,4.65,z), .025, IRON, 20)
            for xx in (-.048,.048):
                rod(owner, "Roof guard anchor bolt", (x+xx,3.61,z+.045), (x+xx,3.643,z+.045), .006, BRASS, 8)
        rod(owner, "Continuous rounded roof handrail", (a[0],4.65,a[2]), (b[0],4.65,b[2]), .029, IRON, 24)
        rod(owner, "Roof intermediate guard rail", (a[0],4.13,a[2]), (b[0],4.13,b[2]), .020, STEEL, 20)
    for a,b in (((-5.5,0,-4),(5.5,0,-4)),((5.5,0,-4),(5.5,0,4)),
                ((5.5,0,4),(-5.5,0,4)),((-5.5,0,4),(-5.5,0,-4))):
        guard(a,b)
    # The front perimeter rail already guards the outer shaft edge. Adding a
    # second parallel rail there would intersect it; only the inner side and
    # closed lower end need separate guards. The west stair head stays open.
    for a,b in (((3.73,0,-2.75),(3.73,0,-.50)),((3.73,0,-.50),(5.32,0,-.50))):
        guard(a,b,shaft)
    for x in (-5.50,5.50):
        box(roof, "Roof perimeter folded toe board", (.035,.13,8.0), (x,3.665,0), IRON, .004)
    for z in (-4.,4.):
        box(roof, "Roof perimeter folded toe board", (11.,.13,.035), (0,3.665,z), IRON, .004)
    # Two weather-meter posts sit beyond the player's western walk bound.
    mast = group("RoofWeatherInstrumentMast", roof, dynamic=True)
    for z in (-2.12,-1.08):
        box(mast, "Weather mast bolted baseplate", (.22,.035,.22), (-5.31,3.6175,z), IRON, .006)
        rod(mast, "Twin painted steel weather mast", (-5.31,3.63,z), (-5.31,5.86,z), .033, OLIVE, 24)
        for xx in (-.073,.073):
            for zz in (-.073,.073):
                rod(mast, "Weather mast foundation stud", (-5.31+xx,3.61,z+zz), (-5.31+xx,3.67,z+zz), .008, BRASS, 8)
        for y in (5.16,5.75):
            box(mast, "Weather bank mounting bracket", (.18,.055,.070), (-5.25,y,z), IRON, .006)
    rod(mast, "Weather mast diagonal brace", (-5.31,3.88,-2.12), (-5.31,5.72,-1.08), .014, STEEL, 16)
    rod(mast, "Weather mast rear crossmember", (-5.31,5.45,-2.22), (-5.31,5.45,-.98), .025, BRASS, 20)
    hood=[(-5.50,5.88,-2.43),(-5.50,5.88,-.77),(-5.10,5.81,-.77),(-5.10,5.81,-2.43),
          (-5.50,5.866,-2.43),(-5.50,5.866,-.77),(-5.10,5.796,-.77),(-5.10,5.796,-2.43)]
    mesh(mast,"Folded weather-meter rain hood",hood,[(0,1,2,3),(4,7,6,5),(0,4,5,1),(1,5,6,2),(2,6,7,3),(3,7,4,0)],OLIVE,.004)
    mount=group("WindInstrumentMount",roof,(-5.20,5.45,-1.60));mount.rotation_euler.z=math.pi/2
    add_roof_windsock(roof)

    # R_y(+90): old base(4.55,0,1.20) becomes(3.85,0,-3.20),
    # and old top(4.55,3.60,-2.80) becomes(-.15,3.60,-3.20).
    for assembly in (stairs, shaft):
        assembly.location = p((2.65, 0, 1.35))
        assembly.rotation_euler.z = math.pi / 2


def build_room():
    root = group("RivetedObservationPost")
    # Interior is 11 x 8 metres. Narrower 1m-high windows sit below the accessible roof.
    box(root, "Concrete tower shaft", (6.4, 30, 6), (0, -15.15, 0), CONCRETE, 0.06)
    box(root, "Floor structural slab", (11.6, 0.30, 8.6), (0, -0.15, 0), CONCRETE, 0.03)
    box(root, "Rear solid bulkhead", (11.6, 3.4, 0.3), (0, 1.7, 4.15), CONCRETE, 0.02)
    for side in (-1, 1):
        box(root, "Side lower wall", (0.3, 1.3, 8.6), (side * 5.65, 0.65, 0), CONCRETE, 0.02)
        box(root, "Side upper wall", (0.3, 1.1, 8.6), (side * 5.65, 2.85, 0), CONCRETE, 0.02)
    box(root, "Front lower wall", (11.6, 1.3, 0.3), (0, 0.65, -4.15), CONCRETE, 0.02)
    box(root, "Front upper wall", (11.6, 1.1, 0.3), (0, 2.85, -4.15), CONCRETE, 0.02)
    for x in (-5.5, 5.5):
        for z in (-4.0, 4.0):
            box(root, "Steel corner column", (0.16, 3.4, 0.16), (x, 1.7, z), IRON, 0.018)
    for row in range(8):
        for col in range(11):
            box(root, "Pressed steel floor tile", (0.982, 0.022, 0.982), (-5 + col, 0.014, -3.5 + row), FLOOR, 0.006)
    for z in (-3.96, 3.96):
        for x in range(-5, 6):
            box(root, "Lower enamel wall panel", (0.98, 1.10, 0.04), (x, 0.65, z), OLIVE, 0.012)
            for sx in (-0.45, 0.45):
                rod(root, "Wall panel rivet", (x + sx, 0.13, z - 0.03), (x + sx, 0.13, z + 0.03), 0.009, STEEL, 8)
    for side in (-1, 1):
        for z in range(-3, 4):
            box(root, "Side enamel wall panel", (0.04, 1.10, 0.98), (side * 5.46, 0.65, z), OLIVE, 0.012)
        box(root, "Timber side window sill", (0.34, 0.065, 8.05), (side * 5.48, 1.3, 0), WOOD, 0.015)
        for z in (-2.7, 0, 2.7):
            box(root, "Steel window mullion", (0.055, 1.00, 0.065), (side * 5.52, 1.80, z), IRON, 0.007)
    box(root, "Timber front sill", (11.08, 0.065, 0.34), (0, 1.3, -3.99), WOOD, 0.015)
    for x in (-3.7, 0, 3.7):
        box(root, "Front mullion", (0.055, 1.00, 0.055), (x, 1.80, -4.02), IRON, 0.007)
    # Ceiling structure is trimmed to the actual transverse roof opening.
    for x in (-4.2, 0, 4.2):
        spans = ((-4.025, -3.95), (-2.40, 4.025)) if -.16 < x < 2.21 else ((-4.025, 4.025),)
        for z0,z1 in spans:
            box(root, "Roof-opening trimmed ceiling rib", (.12,.16,z1-z0), (x,3.30,(z0+z1)/2), IRON, .008)
    for z in (-2.8, 0, 2.8):
        spans = ((-5.525, -.10), (2.15, 5.525)) if -4.01 < z < -2.34 else ((-5.525, 5.525),)
        for x0,x1 in spans:
            box(root, "Cross ceiling rib", (x1-x0,.09,.12), ((x0+x1)/2,3.35,z), IRON, .009)
    for y in (2.78, 2.94, 3.10):
        tube(root, "Back wall service pipe", [(-5.4, y, 3.88), (-2.2, y, 3.88), (-2.0, y + 0.08, 3.88), (1.6, y + 0.08, 3.88)], 0.022, IRON)
        for x in (-4.6, -1.7, 0.3):
            rod(root, "Pipe coupling", (x - 0.025, y + 0.08, 3.88), (x + 0.025, y + 0.08, 3.88), 0.032, BRASS)
    for x in (-5.33, 5.33):
        tube(root, "Floor to ceiling riser", [(x, 0.08, 3.83), (x, 2.95, 3.83), (x, 3.13, 3.65), (x, 3.13, 1.4)], 0.037, IRON)
        for y in (0.3, 1.35, 2.5):
            rod(root, "Riser clamped union", (x, y - 0.025, 3.83), (x, y + 0.025, 3.83), 0.051, BRASS)
    tube(root, "Armoured ceiling cable", [(-5.0, 3.20, 3.77), (-5.0, 3.20, 0.3), (-0.1, 3.20, 0.3), (-0.1, 3.20, -3.5)], 0.019, RUBBER)
    box(root, "Ventilation box", (0.12, 0.36, 0.72), (-5.41, 2.99, -0.4), OLIVE, 0.023)
    for i in range(10):
        box(root, "Vent grille slat", (0.02, 0.018, 0.64), (-5.33, 2.84 + i * 0.03, -0.4), IRON, 0.003)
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
    for x in (-3.7, 0.0, 3.7):
        for y in (1.36, 2.23):
            box(root, "Window mullion mounting shoe", (0.18, 0.12, 0.13), (x, y, -4.00), IRON, 0.012)
            for offset in (-0.055, 0.055):
                rod(root, "Window shoe fixing bolt", (x + offset, y, -3.91), (x + offset, y, -3.88), 0.012, BRASS, 6)
        for offset in (-0.043, 0.043):
            box(root, "Front frame compressed weather seal", (0.012, .86, 0.015), (x + offset, 1.80, -3.979), RUBBER, 0.003)
    for side in (-1, 1):
        for z in (-2.7, 0, 2.7):
            box(root, "Side frame bolted mounting shoe", (0.13, 0.12, 0.18), (side * 5.47, 1.36, z), IRON, 0.012)
            rod(root, "Window latch hinge", (side * 5.40, 1.65, z - 0.065), (side * 5.40, 1.65, z + 0.065), 0.018, BRASS, 16)
            rod(root, "Forged window latch handle", (side * 5.40, 1.65, z), (side * 5.30, 1.77, z), 0.017, IRON, 16)
            for offset in (-0.044, 0.044):
                box(root, "Side frame compressed weather seal", (0.015, .86, 0.012), (side * 5.47, 1.80, z + offset), RUBBER, 0.003)
    for side in (-1, 1):
        for z in (-3.91, 3.91):
            # Edited triangular gusset under each corner, plus a sheet-metal sill cap.
            vertices = [(side * 5.43, 1.22, z), (side * 5.15, 1.22, z), (side * 5.43, .94, z), (side * 5.43, 1.22, z + .04), (side * 5.15, 1.22, z + .04), (side * 5.43, .94, z + .04)]
            mesh(root, "Triangular riveted window-sill gusset", vertices, [(0, 1, 2), (3, 5, 4), (0, 3, 4, 1), (1, 4, 5, 2), (2, 5, 3, 0)], IRON, .006)
            box(root, "Corner sill protective folded cap", (.34, .017, .34), (side * 5.43, 1.34, z), IRON, .010)
    plaque(root, "POST 09 / RIVER SECTOR", (-5.06, 1.85, 3.95), .60, .16)
    add_room_details(root)
    add_roof_access(root)
    for obj in descendants(root):
        if obj.type == "MESH" and obj.get("atlas_palette") == CONCRETE:
            obj["room_plaster"] = True
    return root


def roof(parent, width, length, rise, at, palette=IRON):
    x, y, z = at
    return mesh(parent, "Folded standing seam roof", [(x - width / 2, y, z - length / 2), (x + width / 2, y, z - length / 2), (x, y + rise, z - length / 2), (x - width / 2, y, z + length / 2), (x + width / 2, y, z + length / 2), (x, y + rise, z + length / 2)], [(0, 3, 5, 2), (2, 5, 4, 1), (0, 2, 1), (3, 4, 5), (0, 1, 4, 3)], palette, 0.02)


# One original, mip-padded material atlas for the three rural compounds.
ASHLAR, FLINT, LIME, SLATE, PANTILE, OXBLOOD, OAK, VERDIGRIS = range(8)
MORTAR, IRONWORK, PANES, STAINED, BRICK, STRAW, GOLD, IVORY = range(8, 16)
RURAL = None


def rural_material():
    global RURAL
    if RURAL is not None:
        return RURAL
    rng = np.random.default_rng(721)
    palette = [
        (187, 172, 140), (123, 116, 99), (224, 213, 177), (59, 68, 77),
        (150, 76, 48), (155, 54, 35), (100, 69, 43), (50, 87, 78),
        (146, 137, 121), (35, 35, 33), (30, 43, 48), (58, 82, 99),
        (147, 84, 57), (189, 149, 78), (207, 149, 62), (224, 217, 194),
    ]
    atlas = Image.new("RGB", (SIZE, SIZE))
    for i, colour in enumerate(palette):
        surface = Image.new("RGB", (TILE, TILE), colour)
        draw = ImageDraw.Draw(surface)

        def shade(change):
            return tuple(max(0, min(255, round(c + change))) for c in colour)

        # Irregular joints, staggered slate courses and streaks of lime run-off.
        if i in (ASHLAR, FLINT, SLATE, PANTILE, BRICK):
            h = (9 if i == BRICK else 8 if i in (SLATE, PANTILE) else 14)
            for row in range(TILE // h + 1):
                y, x = row * h, -int(rng.integers(5, 23))
                while x < TILE:
                    w = int(rng.integers(16, 39)) if i in (ASHLAR, FLINT) else 19 if i == BRICK else 12
                    tone = int(rng.normal(0, 9))
                    draw.rectangle((x, y, x + w, y + h), fill=shade(tone), outline=shade(tone - 22))
                    draw.line((x + 1, y + 1, x + w - 1, y + 1), fill=shade(tone + 12))
                    x += w
        if i in (OXBLOOD, OAK, VERDIGRIS):
            for x in range(0, TILE, 8):
                tone = int(rng.normal(0, 9))
                draw.rectangle((x, 0, x + 7, TILE), fill=shade(tone))
                draw.line((x, 0, x, TILE), fill=shade(tone - 36))
                draw.line((x + 1, 0, x + 1, TILE), fill=shade(tone + 13))
            for _ in range(340):
                x, y = rng.integers(TILE, size=2)
                draw.line((x, y, x, y + rng.integers(4, 50)), fill=shade(rng.normal(0, 17)))
        if i == STRAW:
            for _ in range(2700):
                x, y = rng.integers(TILE, size=2)
                draw.line((x, y, x + rng.integers(-8, 9), y + rng.integers(2, 17)), fill=shade(rng.normal(0, 28)))
        if i == STAINED:
            for y in range(-8, TILE + 8, 8):
                for x in range((y // 8 % 2) * 8, TILE + 8, 16):
                    tone = rng.choice([PANES, STAINED, OXBLOOD, GOLD, STAINED, VERDIGRIS])
                    draw.polygon([(x - 8, y), (x, y - 8), (x + 8, y), (x, y + 8)],
                                 fill=palette[tone], outline=palette[IRONWORK])
        mottling = rng.normal(0, 4, (TILE, TILE))
        for scale, amplitude in [(5, 9), (27, 5), (73, 3)]:
            noise = Image.fromarray(rng.normal(0, amplitude, (scale, scale)).astype(np.float32))
            mottling += np.asarray(noise.resize((TILE, TILE), Image.Resampling.BICUBIC))
        pixels = np.clip(np.asarray(surface) + mottling[:, :, None], 0, 255).astype(np.uint8)
        atlas.paste(Image.fromarray(pixels), (i % 4 * TILE, i // 4 * TILE))
    path = TEXTURES / "rural_masonry.png"
    atlas.save(path, optimize=True)
    previous = bpy.data.images.get(path.name)
    if previous:
        bpy.data.images.remove(previous)
    RURAL = image_material("Stone, slate and weatherboard", path.name, 0.92)
    return RURAL


class RuralBuilding:
    """Closed, editable masonry and carpentry sections in one UV-mapped Blender mesh."""

    def __init__(self):
        self.points, self.faces, self.tiles = [], [], []
        self.face()

    def face(self, at=(0, 0, 0), quarter_turns=0):
        # Reuse the actual joinery on gable ends and side elevations.
        self.origin = Vector(at)
        self.right = Vector(((1, 0, 0), (0, 0, -1), (-1, 0, 0), (0, 0, 1))[quarter_turns % 4])
        self.out = self.right.cross(Vector((0, 1, 0)))

    def section(self, a, b, tile):
        start, count = len(self.points), len(a)
        for x, y, z in a + b:
            self.points.append(self.origin + self.right * x + Vector((0, y, 0)) + self.out * z)
        self.faces.extend([tuple(range(start, start + count)), tuple(range(start + count, start + 2 * count))])
        for i in range(count):
            j, k = start + i, start + (i + 1) % count
            self.faces.append((j, k, k + count, j + count))
        self.tiles.extend([tile] * (count + 2))

    def profile(self, outline, z, depth, tile):
        self.section([(x, y, z - depth / 2) for x, y in outline],
                     [(x, y, z + depth / 2) for x, y in outline], tile)

    def block(self, at, size, tile):
        x, y, z = at
        w, h, d = size
        self.profile([(x + u * w / 2, y + v * h / 2) for u, v in [(-1, -1), (1, -1), (1, 1), (-1, 1)]], z, d, tile)

    def beam(self, a, b, radius, tile, sides=4, end_radius=None):
        axis = (Vector(b) - Vector(a)).normalized()
        right = axis.orthogonal().normalized()
        up = axis.cross(right)

        def ring(centre, r):
            angles = [(i + 0.5) * math.tau / sides for i in range(sides)]
            return [Vector(centre) + (right * math.cos(t) + up * math.sin(t)) * r for t in angles]

        self.section(ring(a, radius), ring(b, end_radius if end_radius is not None else radius), tile)

    def roof(self, at, width, depth, rise, tile, trim):
        x, y, z = at
        for sign in (-1, 1):
            end = x + sign * width / 2
            slope = [(end, y), (x, y + rise), (x, y + rise + .26), (end, y + .26)]
            self.profile(slope, z, depth, tile)
            for front in (-1, 1):
                self.beam((end, y, z + front * depth / 2), (x, y + rise, z + front * depth / 2), .23, trim)
        self.beam((x, y + rise + .22, z - depth / 2), (x, y + rise + .22, z + depth / 2), .18, tile, 8)

    def finish(self, name):
        root = group(name)
        obj = mesh(root, name + " masonry and joinery", self.points, self.faces, 0, 0)
        obj.data.materials.clear()
        obj.data.materials.append(rural_material())
        del obj["atlas_palette"]
        uv = obj.data.uv_layers.new(name="UVMap")
        # Follow the vertical grain of the boards and the fall of each slope.
        # Small details sample part of a tile so mortar never scales to a pinhead.
        for poly, tile in zip(obj.data.polygons, self.tiles, strict=True):
            axis = max(range(3), key=lambda i: abs(poly.normal[i]))
            coords = [obj.data.vertices[i].co for i in poly.vertices]
            us = [v.y if axis == 0 else v.x for v in coords]
            vs = [v.y if axis == 2 else v.z for v in coords]
            if axis == 2 and max(us) - min(us) < max(vs) - min(vs):
                us, vs = vs, us
            span = 4 if tile in (STAINED, BRICK, OAK, VERDIGRIS) else 12
            du, dv = max(span, max(us) - min(us)), max(span, max(vs) - min(vs))
            for index, u, v in zip(poly.loop_indices, us, vs):
                uv.data[index].uv = ((tile % 4 + .025 + .95 * (u - min(us)) / du) / 4,
                                     (3 - tile // 4 + .025 + .95 * (v - min(vs)) / dv) / 4)
        return root


def fence(b, start, end, z):
    count = math.ceil((end - start) / 3.5)
    for i in range(count + 1):
        x = start + (end - start) * i / count
        b.block((x, .78, z), (.24, 1.56, .24), OAK)
        for y in (.58, 1.19):
            b.beam((x, y, z + .16), (x, y, z + .26), .046, IRONWORK, 6)
    for y in (.58, 1.19):
        b.block(((start + end) / 2, y, z + .17), (end - start, .18, .09), OAK)


def hay_rick(b, x, z):
    for layer in range(3):
        for i in range(3 - layer):
            u, v = x + (i - 1 + layer / 2) * 1.64, .53 + 1.06 * layer
            b.block((u, v, z), (1.60, 1.06, 2.4), STRAW)
            for offset in (-.5, .5):
                b.block((u + offset, v, z), (.055, 1.08, 2.44), OAK)


def build_barn():
    b = RuralBuilding()
    # The flared gambrel sits over a real red-board gable. Leave the centre
    # sliding doors parted around the shadow of the threshing floor.
    b.block((0, .42, 0), (24.4, .84, 14.35), FLINT)
    b.profile([(-12, .8), (-12, 8.7), (-8, 13.8), (0, 16.1), (8, 13.8), (12, 8.7), (12, .8)], 0, 14, OXBLOOD)
    for side in (-1, 1):
        b.profile([(side * 12.7, 8.2), (side * 8, 13.8), (side * 8, 14.2), (side * 12.7, 8.6)], 0, 15.8, SLATE)
        b.block((side * 12.56, 8.28, 0), (.31, .39, 15.86), IVORY)
        b.block((side * 8, 14.03, 0), (.26, .26, 15.85), MORTAR)
        for front in (-1, 1):
            b.beam((side * 12.7, 8.25, front * 7.94), (side * 8, 13.89, front * 7.94), .26, IVORY)
            b.block((side * 11.94, 4.68, front * 7.02), (.34, 7.86, .32), IVORY)
            for x in (1.6, 3.8, 6, 8.2, 10.4):
                b.block((side * x, 5.12, front * 7.06), (.12, 8.57, .13), OXBLOOD)
            b.beam((side * 7.4, 9.4, front * 7.17), (0, 15.54, front * 7.17), .19, OAK)
        for z in (-4.5, 0, 4.5):
            b.block((side * 12.06, 5.92, z), (.17, 2.08, 3.3), IVORY)
            b.block((side * 12.18, 5.92, z), (.14, 1.7, 2.94), PANES)
            b.block((side * 12.25, 5.92, z), (.16, .1, 3), IVORY)
            for shift in (-.49, .49):
                b.block((side * 12.26, 5.92, z + shift), (.15, 1.76, .1), IVORY)
        b.block((0, 9.36, side * 7.18), (22, .28, .24), OAK)
    b.roof((0, 13.78, 0), 16.34, 15.9, 2.36, SLATE, IVORY)
    for centre, y, z, w, h in [(0, 4.01, 7.18, 8.1, 7.85), (0, 11.65, 7.30, 4.7, 4)]:
        b.block((centre, y, z), (w, h, .24), IRONWORK)
        for side in (-1, 1):
            x = side * (w * .25 + (1.05 if y < 6 else 2.0))
            b.block((x, y, z + .20), (w / 2, h, .21), OXBLOOD)
            for sign in (-1, 1):
                b.block((x + sign * (w / 4 - .1), y, z + .36), (.24, h, .17), IVORY)
                b.block((x, y + sign * (h / 2 - .13), z + .36), (w * .5 - .28, .25, .17), IVORY)
                b.beam((x - w * .23, y + sign * h * .46, z + .35),
                       (x + w * .23, y - sign * h * .46, z + .35), .145, IVORY)
            for offset in (-.17, .17):
                b.block((x + w * offset, y + h * .50, z + .49), (.2, .6, .13), IRONWORK)
        b.block((0, y + h / 2 + .16, z + .36), (w + 4.8, .26, .21), IRONWORK)
    for x in (-8.4, 8.4):
        b.block((x, 5.43, 7.17), (3.32, 2.23, .14), IVORY)
        b.block((x, 5.43, 7.31), (2.96, 1.86, .16), PANES)
        b.block((x, 5.43, 7.42), (3, .14, .12), IVORY)
        for offset in (-.5, .5):
            b.block((x + offset, 5.43, 7.43), (.14, 1.9, .12), IVORY)
    b.block((0, 15.48, 8.32), (.41, .39, 3.08), OAK)
    b.beam((-.19, 15.09, 9.31), (.19, 15.09, 9.31), .36, IRONWORK, 12)
    b.beam((0, 15, 9.58), (0, 10.8, 9.58), .054, OAK, 6)
    # Louvered roof lantern and a forged weather vane.
    b.block((0, 17.28, -1.4), (2.72, 3.32, 2.72), IVORY)
    for k in range(4):
        b.face((0, 0, -1.4), k)
        b.block((0, 17.62, 1.40), (2.11, 1.91, .14), IRONWORK)
        for i in range(5):
            b.block((0, 16.94 + i * .34, 1.52), (2.1, .13, .21), MORTAR)
    b.face()
    b.beam((0, 18.93, -1.4), (0, 20.47, -1.4), 2.61, SLATE, 4, .18)
    b.beam((0, 20.4, -1.4), (0, 21.95, -1.4), .09, IRONWORK, 8)
    b.beam((-1.35, 21.53, -1.4), (1.35, 21.53, -1.4), .074, IRONWORK)
    b.profile([(-1.72, 21.52), (-.95, 21.9), (-.95, 21.14)], -1.4, .09, GOLD)
    b.block((1.05, 21.53, -1.4), (.67, .66, .09), GOLD)
    # Lean-to, hay and a split paddock fence.
    b.profile([(-19.9, 3.65), (-11.88, 5.07), (-11.88, 5.35), (-19.9, 3.93)], 0, 13, SLATE)
    for z in (-6, 0, 6):
        b.block((-19.22, 1.92, z), (.34, 3.84, .34), OAK)
        b.beam((-19.24, 2.51, z), (-17.26, 4.15, z), .18, OAK)
    hay_rick(b, -15.72, 3.93)
    hay_rick(b, 8.94, 9.11)
    fence(b, -22, -6.4, 15)
    fence(b, 8, 21.5, 15)
    return b.finish("RedTimberBarn")


def church_arch(b, x, y, z, radius, spring, material):
    """Round-headed infill, projecting jambs and a ring of cut voussoirs."""
    crown = y + spring
    trim = min(.34, radius * .26)

    def arc(i, r):
        angle = i * math.pi / 12
        return x + math.cos(angle) * r, crown + math.sin(angle) * r

    outline = [(x - radius, y), (x + radius, y)] + [arc(i, radius) for i in range(13)]
    b.profile(outline, z + .08, .20, material)
    for sign in (-1, 1):
        b.block((x + sign * (radius + trim / 2), y + spring / 2, z + .17), (trim, spring, .42), ASHLAR)
        b.block((x + sign * (radius + trim / 2), crown, z + .24), (trim * 1.6, trim, .52), IVORY)
    for i in range(12):
        r = radius + trim * (1.3 if i in (5, 6) else 1)
        b.profile([arc(i, radius), arc(i + 1, radius), arc(i + 1, r), arc(i, r)], z + .18, .45,
                  ASHLAR if i % 3 else MORTAR)
    b.block((x, y, z + .22), (radius * 2 + trim * 3, .25, .66), ASHLAR)
    if material == STAINED:
        b.block((x, y + (spring + radius) / 2, z + .24), (.155, spring + radius, .20), ASHLAR)
        for h in (crown, y + spring / 2):
            b.block((x, h, z + .25), (2 * radius, .13, .16), IRONWORK)
    if material == IRONWORK:
        for i in range(6):
            b.block((x, y + (i + .44) * spring / 6, z + .25), (radius * 2, .19, .22), OAK)


def build_church():
    b = RuralBuilding()
    b.block((0, .44, 0), (17.6, .88, 31.5), FLINT)
    b.profile([(-8, .82), (8, .82), (8, 12.26), (0, 18.03), (-8, 12.26)], 0, 30, ASHLAR)
    b.roof((0, 11.65, 0), 18, 31.76, 6.5, SLATE, MORTAR)
    # Stone nave with stepped buttresses and inset leadlights.
    for side in (-1, 1):
        b.face((side * 8, 0, 0), side)
        b.block((0, 11.72, .16), (30.6, .46, .7), MORTAR)
        for i in range(5):
            x = -14.4 + 7.2 * i
            b.block((x, 5.46, .48), (1.28, 10.9, 1.06), FLINT)
            b.block((x, 2.9, 1.14), (1.5, 5.8, 1.04), FLINT)
            for y, depth in [(5.9, 1.76), (10.98, 1.13)]:
                b.block((x, y, depth / 2), (1.62, .35, depth), ASHLAR)
            if i != 4:
                church_arch(b, x + 3.6, 3.24, 0, 1.44, 5.53, STAINED)
    b.face()
    # Front rose, deeply layered tympanum, porch and wrought strap hinges.
    for z, r, tile in [(15.2, 3.05, FLINT), (15.45, 2.78, IVORY), (15.61, 2.46, STAINED)]:
        b.beam((0, 11.32, 14.96), (0, 11.32, z), r, tile, 32)
    for i in range(12):
        t = i * math.tau / 12
        end = (math.cos(t) * 2.55, 11.32 + math.sin(t) * 2.55, 15.65)
        b.beam((0, 11.32, 15.65), end, .115, ASHLAR, 6)
    b.beam((0, 11.32, 15.59), (0, 11.32, 15.86), .68, IVORY, 16)
    b.beam((0, 11.32, 15.83), (0, 11.32, 15.93), .47, STAINED, 16)
    b.block((0, 3.47, 16.14), (7.52, 5.54, 2.5), FLINT)
    b.profile([(-3.76, 6.22), (3.76, 6.22), (0, 7.92)], 16.14, 2.5, ASHLAR)
    b.roof((0, 6.08, 16.39), 8.33, 3.13, 1.98, SLATE, IVORY)
    church_arch(b, 0, .96, 17.39, 1.79, 3.24, OAK)
    b.block((0, 3.43, 17.66), (.11, 5.05, .18), IRONWORK)
    for step in range(5):
        b.block((0, (step + 1) * .096, 19.2 - step * .24), (6.88 - step * .29, (step + 1) * .192, 3.4 - step * .48), MORTAR)
    for side in (-1, 1):
        b.block((side * 6.95, 5.78, 15.53), (1.39, 11.56, 1.12), FLINT)
        for y in (1, 5.8, 11.55):
            b.block((side * 6.95, y, 15.53), (1.63, .35, 1.41), ASHLAR)
        for y in (1.65, 3.6):
            b.block((side * 1.09, y, 17.71), (1.51, .14, .16), IRONWORK)
            for x in (.54, 1.45):
                b.beam((side * x, y, 17.74), (side * x, y, 17.86), .06, GOLD, 8)
    # Paired bell openings under an octagonal slate spire with a flared base.
    b.block((0, 15.21, -14), (8.5, 30.42, 8.5), ASHLAR)
    for y, width, tile in [(19, 9, MORTAR), (22.9, 9.1, FLINT), (29.66, 9.12, MORTAR), (30.38, 9.44, IVORY)]:
        b.block((0, y, -14), (width, .54, width), tile)
    for side in range(4):
        b.face((0, 0, -14), side)
        for x in (-1.57, 1.57):
            church_arch(b, x, 23.63, 4.25, 1.06, 4.07, IRONWORK)
        b.block((0, 20.9, 4.33), (.74, 2.23, .2), PANES)
        b.block((3.9, 24.64, 3.9), (1.08, 12.7, 1.08), FLINT)
        b.block((3.9, 31.1, 3.9), (1.32, .46, 1.32), ASHLAR)
        b.beam((3.9, 31.33, 3.9), (3.9, 34.21, 3.9), 1.07, SLATE, 4, .10)
    b.face()
    b.beam((0, 30.61, -14), (0, 32.82, -14), 5.26, SLATE, 8, 3.51)
    b.beam((0, 32.82, -14), (0, 44.22, -14), 3.51, SLATE, 8, .22)
    for i in range(8):
        t = (i + .5) * math.tau / 8
        b.beam((3.51 * math.cos(t), 32.82, -14 + 3.51 * math.sin(t)), (0, 44.45, -14), .094, MORTAR)
    b.beam((0, 44.05, -14), (0, 44.81, -14), .39, GOLD, 12, .24)
    b.beam((0, 44.54, -14), (0, 47, -14), .155, IRONWORK, 8)
    b.beam((-1.05, 46, -14), (1.05, 46, -14), .143, IRONWORK, 8)
    # Low capped wall with a break in front of the porch and memorial stones.
    for side in (-1, 1):
        b.block((side * 10.63, .61, 23), (14.74, 1.22, .63), FLINT)
        b.block((side * 10.63, 1.29, 23), (14.74, .22, .79), ASHLAR)
        b.block((side * 18, .61, .15), (.63, 1.22, 46.3), FLINT)
        b.block((side * 18, 1.29, .15), (.79, .22, 46.3), ASHLAR)
        for x in (3.35, 18):
            b.block((side * x, 1.15, 23), (1, 2.3, 1), FLINT)
            b.block((side * x, 2.34, 23), (1.27, .25, 1.27), ASHLAR)
        for i in range(7):
            x, z = side * (12.4 + 2.4 * (i % 2)), -9 + i * 4.5
            b.block((x, .17, z), (1.36, .34, .76), FLINT)
            b.profile([(x - .48, .3), (x + .48, .3), (x + .48, 1.56), (x, 1.83), (x - .48, 1.56)], z, .33, MORTAR)
    b.block((0, .61, -22.7), (35.7, 1.22, .63), FLINT)
    b.block((0, 1.29, -22.7), (35.7, .22, .79), ASHLAR)
    return b.finish("StoneVillageChurch")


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


def farmhouse_window(b, x, y, z, shutters=True):
    b.block((x, y, z + .1), (1.87, 2.47, .24), IVORY)
    b.block((x, y, z + .23), (1.58, 2.11, .16), PANES)
    b.block((x, y, z + .33), (.11, 2.2, .14), IVORY)
    b.block((x, y + .41, z + .33), (1.66, .1, .14), IVORY)
    b.block((x, y - 1.23, z + .23), (2.08, .21, .59), MORTAR)
    if shutters:
        for side in (-1, 1):
            b.block((x + side * 1.41, y, z + .12), (.84, 2.37, .16), VERDIGRIS)
            for h in (-.74, .74):
                b.block((x + side * 1.41, y + h, z + .25), (.82, .12, .11), OAK)


def build_farm():
    b = RuralBuilding()
    b.block((0, .52, 0), (20.41, 1.04, 12.46), FLINT)
    # Long tiled ridge, dormers and paired chimney pots over a limewashed house.
    for side in (-1, 1):
        b.face((0, 0, 0), side)
        for x in (-3.25, 3.25):
            for y in (2.54, 6.17):
                farmhouse_window(b, x, y, 10)
        farmhouse_window(b, 0, 9.11, 10, False)
    b.profile([(-6, .97), (6, .97), (6, 7.88), (0, 11.95), (-6, 7.88)], 0, 20, LIME)
    b.roof((0, 7.54, 0), 13.6, 21.6, 4.58, PANTILE, IVORY)
    b.face()
    for side in (-1, 1):
        for x in (-7.26, -3.64, 0, 3.64, 7.26):
            for y in (2.54, 6.17):
                if x == 0 and y < 4:
                    continue
                b.face((0, 0, 0), 0 if side == 1 else 2)
                farmhouse_window(b, x, y, 6)
        b.face()
        x = side * 7.48
        b.block((x, 11.81, 0), (1.55, 4.78, 1.22), BRICK)
        b.block((x, 14.16, 0), (1.94, .39, 1.53), FLINT)
        for shift in (-.41, .41):
            b.beam((x + shift, 14.27, 0), (x + shift, 15.24, 0), .31, BRICK, 10, .26)
            b.beam((x + shift, 15.14, 0), (x + shift, 15.35, 0), .33, FLINT, 10)
        x = side * 3.98
        b.profile([(x - 1.31, 8.2), (x + 1.31, 8.2), (x + 1.31, 10.46), (x, 11.45), (x - 1.31, 10.46)], 4.03, 3.3, OAK)
        b.roof((x, 10.29, 3.64), 3.29, 4.88, 1.31, SLATE, IVORY)
        farmhouse_window(b, x, 9.39, 5.69, False)
        b.block((side * 9.72, 4.34, 6.05), (.57, 6.66, .23), MORTAR)
        b.block((side * 2.19, 1.96, 8.42), (.28, 3.92, .28), OAK)
        b.beam((side * 2.19, 2.64, 8.42), (side * 1.09, 3.69, 8.42), .15, OAK)
    b.block((0, 1.74, 6.19), (2.02, 3.48, .28), VERDIGRIS)
    b.block((0, 2.57, 6.37), (1.42, .99, .13), PANES)
    b.block((0, .23, 7.47), (5.2, .46, 3.16), FLINT)
    b.roof((0, 3.49, 7.52), 5.64, 3.34, 1.2, PANTILE, OAK)
    # Open-front service shed and drying yard.
    b.profile([(17.5, 0), (28.5, 0), (28.5, 4.65), (23, 7.82), (17.5, 4.65)], 4.5, 8.98, OAK)
    b.roof((23, 4.41, 6.1), 12.36, 13.98, 3.54, SLATE, OAK)
    b.profile([(17.5, 4.65), (28.5, 4.65), (23, 7.82)], 10.74, 3.5, OAK)
    b.block((23, 4.43, 12.41), (11.44, .49, .43), FLINT)
    for x in (17.62, 23, 28.38):
        b.block((x, 2.16, 12.41), (.33, 4.32, .33), OAK)
        if x != 23:
            b.beam((x, 2.88, 12.41), (x + (1.38 if x < 23 else -1.38), 4.28, 12.41), .22, OAK)
    hay_rick(b, 20.28, 10.5)
    hay_rick(b, 25.69, 10.4)
    # Round stone draw-well, coping, timber windlass and a tiled rain hood.
    b.beam((-13, 0, 10), (-13, 1.35, 10), 1.72, FLINT, 16)
    b.beam((-13, 1.35, 10), (-13, 1.67, 10), 1.87, ASHLAR, 16)
    b.beam((-13, 1.65, 10), (-13, 1.69, 10), 1.36, IRONWORK, 16)
    for x in (-14.5, -11.5):
        b.block((x, 2.7, 10), (.24, 2.78, .27), OAK)
    b.beam((-14.84, 2.79, 10), (-11.08, 2.79, 10), .21, OAK, 10)
    b.beam((-13, 1.66, 10.21), (-13, 2.79, 10.21), .044, STRAW, 6)
    b.roof((-13, 3.64, 10), 4.54, 3.96, 1.22, PANTILE, OAK)
    fence(b, -17.7, -3.5, 17.7)
    fence(b, 5.4, 30.9, 17.7)
    b.face((-17.7, 0, 0), 1)
    fence(b, -17.7, 11, 0)
    return b.finish("WhiteFarmstead")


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
    if obj.get("room_plaster"):
        uv = obj.data.uv_layers.active or obj.data.uv_layers.new(name="Room plaster UV")
        uv.name = "UVMap"
        for poly in obj.data.polygons:
            normal = obj.matrix_world.to_3x3() @ poly.normal
            axis = max(range(3), key=lambda i: abs(normal[i]))
            for loop_index in poly.loop_indices:
                co = obj.matrix_world @ obj.data.vertices[obj.data.loops[loop_index].vertex_index].co
                u,v = (co.y,co.z) if axis == 0 else (co.x,co.z) if axis == 1 else (co.x,co.y)
                uv.data[loop_index].uv = (u*.35,v*.35)
            poly.material_index = 0
        obj.data.materials.clear(); obj.data.materials.append(ROOM_PLASTER)
        del obj["atlas_palette"]
        return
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
    obj.data.materials.append(LEVER_ATLAS if obj.get("radio_lever") else RIDGE if obj.get("terrain_surface") else ATLAS)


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


def export_model(name: str, builder, root_name: str | None = None):
    bpy.ops.object.select_all(action="DESELECT")
    root = builder()
    root.name = root_name or name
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


def save_table_source(table):
    """Keep a small, packed, independently editable table scene beside the gallery."""
    position=table.location.copy();table.location=Vector((0,0,0))
    scene=bpy.data.scenes.new("Editable Drafting Table")
    for obj in [table,*descendants(table)]: scene.collection.objects.link(obj)
    bpy.data.libraries.write(str(SOURCE/"map_table.blend"),{scene},path_remap="RELATIVE_ALL",compress=True)
    bpy.data.scenes.remove(scene)
    table.location=position


def refresh_equipment_art(builders, root_names=None):
    """Rebuild named gallery props; keep all other exported files intact."""
    root_names=root_names or {}
    source=SOURCE/"talk_on_workshop.blend"
    bpy.ops.wm.open_mainfile(filepath=str(source))
    positions={}
    for name in builders:
        previous=bpy.data.objects.get(root_names.get(name,name))
        if previous is None: raise RuntimeError("Source gallery has no " + name)
        positions[name]=previous.location.copy()
        for obj in reversed(list(descendants(previous))): bpy.data.objects.remove(obj,do_unlink=True)
        bpy.data.objects.remove(previous,do_unlink=True)
    make_materials()
    for name,builder in builders.items():
        export_model(name,builder,root_names.get(name))
        ROOTS[-1].location=positions[name]
    for image in bpy.data.images:
        if image.filepath and image.source=="FILE": image.pack()
    bpy.context.preferences.filepaths.save_version=0
    bpy.ops.wm.save_as_mainfile(filepath=str(source),compress=True)
    if "map_table" in builders: save_table_source(bpy.data.objects["map_table"])
    print("TARGETED ART UPDATED:",", ".join(builders),"/ all other GLBs unchanged")


def main():
    for directory in (MODELS, TEXTURES, SOURCE):
        directory.mkdir(parents=True, exist_ok=True)
    bpy.ops.object.select_all(action="SELECT")
    bpy.ops.object.delete(use_global=False)
    make_textures()
    make_materials()
    builders = {
        "valley_ridge": build_valley_ridge, "radio": build_radio, "reference_map": build_reference_map, "reference_card": build_reference_card, "field_gate": build_field_gate, "map_table": build_table,
        "portable_rangefinder": build_portable_rangefinder, "rangefinder_tripod": build_rangefinder_tripod, "binoculars": build_binoculars,
        "radio_manual": build_radio_manual, "wall_teleprinter": build_printer, "card_printer": build_card_printer, "wind_instruments": build_wind,
        "compass": build_compass, "handboard": build_handboard,
        "mission_clock": build_clock, "wristwatch": build_wristwatch, "radio_procedure_board": build_board,
        "tower_room": build_room, "barn": build_barn, "church": build_church,
        "bridge": build_bridge, "water_tower": build_water_tower,
        "factory": build_factory, "farm": build_farm, "truck": build_truck,
        "tank": build_tank, "bunker": build_bunker, "infantry": build_infantry,
        "recognition_panel": build_panel, "tree": build_tree, "aircraft": build_aircraft,
    }
    for name, builder in builders.items():
        export_model(name, builder, "Wristwatch" if name == "wristwatch" else "RadioManual" if name == "radio_manual" else None)
    # Save the actual editable workshop as a tidy collection gallery.
    for index, root in enumerate(ROOTS):
        root.location += Vector((12000.0, 0, 0)) if root.name == "valley_ridge" else Vector(((index % 6) * 75.0, (index // 6) * 85.0, 0))
    for image in bpy.data.images:
        if image.filepath and image.source == "FILE":
            image.pack()
    bpy.context.preferences.filepaths.save_version = 0
    bpy.ops.wm.save_as_mainfile(filepath=str(SOURCE / "talk_on_workshop.blend"), compress=True)
    save_table_source(bpy.data.objects["map_table"])
    # Remove only obsolete Godot-extracted copies from previous embedded builds.
    for image in MODELS.glob("*.png"):
        if any(image.stem.endswith("_" + Path(name).stem) for name in SHARED_IMAGES):
            image.unlink()
            image.with_suffix(".png.import").unlink(missing_ok=True)
    print("BLENDER ASSET BUILD COMPLETE")


if __name__ == "__main__":
    if "--refresh-rural" in sys.argv:
        refresh_equipment_art({"barn": build_barn, "church": build_church, "farm": build_farm})
    elif "--refresh-room" in sys.argv:
        refresh_equipment_art({"tower_room": build_room})
    elif "--refresh-radio" in sys.argv:
        refresh_equipment_art({"radio":build_radio})
    elif "--refresh-manual" in sys.argv:
        refresh_equipment_art({"radio_manual":build_radio_manual},{"radio_manual":"RadioManual"})
    elif "--refresh-table" in sys.argv:
        refresh_equipment_art({"map_table":build_table})
    elif "--refresh-radio-and-rangefinder" in sys.argv:
        refresh_equipment_art({"radio":build_radio,"portable_rangefinder":build_portable_rangefinder})
    elif "--refresh-rangefinder" in sys.argv:
        refresh_equipment_art({"portable_rangefinder":build_portable_rangefinder,"rangefinder_tripod":build_rangefinder_tripod})
    elif "--refresh-tripod" in sys.argv:
        refresh_equipment_art({"rangefinder_tripod":build_rangefinder_tripod})
    elif "--refresh-room-and-tripod" in sys.argv:
        refresh_equipment_art({"rangefinder_tripod":build_rangefinder_tripod,"tower_room":build_room})
    elif "--refresh-instruments" in sys.argv:
        refresh_instrument_art()
    else:
        main()
