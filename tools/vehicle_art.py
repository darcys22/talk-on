"""Blender authoring for the two parked valley vehicles, in Godot metres.

Each disconnected part remains selectable in the gallery. One opaque surface
per vehicle keeps the rendered and optically measured silhouettes identical.
"""

from collections import defaultdict
from functools import cache
from math import cos, pi, radians, sin, sqrt, tan, tau
from pathlib import Path

import bpy
import bmesh
import numpy as np
from mathutils import Euler, Vector
from mathutils.bvhtree import BVHTree
from PIL import Image, ImageDraw, ImageFilter

TEXTURES = Path(__file__).resolve().parents[1] / "assets/textures"
TILE = 256
# Weathered pigment, roughness and exposed metal fraction. Atlas rows are
# numbered from the top left. Even the windscreens are opaque reflection paint.
FINISHES = {
    "green": ("415b50", .51, .14), "sage": ("849078", .58, .12),
    "olive": ("666846", .63, .14), "moss": ("484e37", .68, .09),
    "sand": ("bda075", .70, .08), "umber": ("624633", .74, .05),
    "canvas": ("ae915d", .93, 0), "canvas_dark": ("705a39", .95, 0),
    "canvas_light": ("d1b67e", .90, 0), "wood": ("976339", .81, 0),
    "wood_dark": ("513624", .87, 0), "iron": ("3c3c36", .57, .41),
    "steel": ("888b84", .43, .53), "rim": ("afa992", .48, .36),
    "rubber": ("222120", .84, 0), "tread": ("45413b", .86, .03),
    "black": ("121615", .70, .15), "mud": ("6a5137", .80, .03),
    "dust": ("a7875b", .85, 0), "leather": ("5c3823", .71, .01),
    "glass": ("203847", .19, .32), "glint": ("668da0", .18, .27),
    "cream": ("eee1ba", .68, .04), "red": ("b63723", .35, .15),
    "amber": ("de7925", .36, .18), "lamp": ("ffe5a0", .24, .17),
    "brass": ("b58a4a", .41, .56), "rope": ("c4a879", .90, 0),
}
SLOTS = {key: i for i, key in enumerate(FINISHES)}


def _swatch(name, rng):
    """Paint a cloth weave, reflected sky, timber grain or streaked enamel."""
    base, rough, metal = FINISHES[name]
    size = (TILE, TILE)

    def noise(w, h):
        signal = Image.fromarray(rng.standard_normal((h, w)).astype(np.float32))
        return np.asarray(signal.resize(size, Image.Resampling.BICUBIC))

    y, x = np.mgrid[:TILE, :TILE]
    grain = noise(256, 256)
    weather = 7 * noise(6, 5) + 4 * noise(30, 24) + 4 * grain
    if name.startswith("canvas") or name == "rope":
        weather += 2 * (np.cos(x * 2.1) + np.cos(y * 2.1)) + 3 * noise(125, 7)
    elif name.startswith("wood"):
        weather += 12 * noise(4, 94) + 3 * noise(10, 250)
    elif name in ("glass", "glint"):
        weather = 30 * np.cos(y / TILE * pi) + 2 * grain
        weather += np.maximum(0, np.sin((x + y * .61) * .047)) ** 12 * 15
    else:
        weather += 5 * noise(77, 4)
    pigment = np.array(list(bytes.fromhex(base))) + weather[:, :, None]
    if name in ("olive", "green", "moss", "sage", "sand", "umber", "iron", "steel", "cream"):
        # Islands of primer, oxidised chips with a brighter lower lip, rain trails.
        oxide = (noise(10, 12) * .55 + noise(42, 29) * .6 + grain * .39 > 1.82)
        pigment[oxide] = (91, 58, 35)
        pigment[np.roll(oxide, 1, axis=0) & ~oxide] += 32
        scratches = Image.new("L", size)
        draw = ImageDraw.Draw(scratches)
        for _ in range(55):
            u, v = rng.integers(TILE, size=2)
            draw.line((u, v, u + rng.integers(-9, 9), v + rng.integers(1, 24)), int(rng.integers(10, 56)))
        pigment -= np.asarray(scratches)[:, :, None]
    finish = np.stack((np.full(size, 255), 255 * rough + weather * .6, np.full(size, 255 * metal)), axis=2)
    return [Image.fromarray(np.clip(surface, 0, 255).astype(np.uint8)) for surface in (pigment, finish)]


@cache
def _material():
    rng = np.random.default_rng(7747)
    atlases = [Image.new("RGB", (8 * TILE, 4 * TILE)) for _ in range(2)]
    for name, index in SLOTS.items():
        for sheet, patch in zip(atlases, _swatch(name, rng)):
            sheet.paste(patch, (index % 8 * TILE, index // 8 * TILE))

    mat = bpy.data.materials.new("Weathered enamel, canvas and running gear")
    mat.use_nodes = True
    nodes, links = mat.node_tree.nodes, mat.node_tree.links
    bsdf = nodes.get("Principled BSDF")

    def source(image, filename, height):
        path = TEXTURES / filename
        image.save(path, optimize=True)
        previous = bpy.data.images.get(path.stem)
        if previous:
            bpy.data.images.remove(previous)
        node = nodes.new("ShaderNodeTexImage")
        node.image = bpy.data.images.load(str(path))
        node.image.name = path.stem
        node.location = (-880, height)
        return node

    dye = source(atlases[0], "vehicle_paint.png", 450)
    links.new(dye.outputs["Color"], bsdf.inputs["Base Color"])
    finish = source(atlases[1], "vehicle_orm.png", 0)
    finish.image.colorspace_settings.name = "Non-Color"
    split = nodes.new("ShaderNodeSeparateColor")
    split.location = (-550, 0)
    links.new(finish.outputs["Color"], split.inputs["Color"])
    links.new(split.outputs["Green"], bsdf.inputs["Roughness"])
    links.new(split.outputs["Blue"], bsdf.inputs["Metallic"])
    return mat


def _section(start, end):
    direction = (Vector(end) - Vector(start)).normalized()
    u = direction.orthogonal().normalized()
    return u, direction.cross(u)


def _strip(index, next_index, size):
    return [(index + i, index + (i + 1) % size, next_index + (i + 1) % size, next_index + i)
            for i in range(size)]


class Vehicle:
    def __init__(self, name):
        self.name = name
        self.points = []
        self.faces = []
        self.slots = []
        self.smoothed = []
        self.groups = defaultdict(list)

    def mesh(self, name, vertices, faces, mat, bevel=0.0, smooth=False):
        """Keep authored seams separate and give folded panels a bright arris."""
        faces = list(faces)
        mats = [mat] * len(faces) if isinstance(mat, str) else mat
        edit = bmesh.new()
        verts = [edit.verts.new((x, -z, y)) for x, y, z in vertices]
        for face, key in zip(faces, mats, strict=True):
            polygon = edit.faces.new([verts[i] for i in face])
            polygon.material_index = SLOTS[key]
        edit.normal_update()
        if all(edge.is_manifold for edge in edit.edges):
            bmesh.ops.recalc_face_normals(edit, faces=list(edit.faces))
        if bevel:
            edges = [edge for edge in edit.edges if edge.is_manifold and edge.calc_face_angle() > .35]
            if edges:
                bmesh.ops.bevel(edit, geom=edges, offset=bevel, segments=1,
                                affect="EDGES", clamp_overlap=True)
        edit.verts.index_update()
        offset = len(self.points)
        self.points.extend(tuple(v.co) for v in edit.verts)
        self.groups[name].extend(range(offset, len(self.points)))
        for f in edit.faces:
            self.faces.append(tuple(offset + v.index for v in f.verts))
            self.slots.append(f.material_index)
            self.smoothed.append(smooth and len(f.verts) <= 4)
        edit.free()

    def box(self, name, size, at, mat, bevel=0.0, rotation=(0, 0, 0)):
        basis = Euler(rotation).to_matrix()
        x, y, z = (d * .5 for d in size)
        points = [basis @ Vector((i, j, k)) + Vector(at) for k in (-z, z)
                  for i, j in ((-x, -y), (x, -y), (x, y), (-x, y))]
        faces = _strip(0, 4, 4) + [(3, 2, 1, 0), (4, 5, 6, 7)]
        self.mesh(name, points, faces, mat, min(bevel, .45 * min(size)))

    def rod(self, name, start, end, radius, mat, sides=12, taper=None):
        u, v = _section(start, end)
        circle = [cos(i * tau / sides) * u + sin(i * tau / sides) * v for i in range(sides)]
        points = [Vector(start) + radius * d for d in circle]
        points += [Vector(end) + (radius if taper is None else taper) * d for d in circle]
        faces = _strip(0, sides, sides) + [tuple(reversed(range(sides))), tuple(range(sides, 2 * sides))]
        self.mesh(name, points, faces, mat, smooth=sides >= 10)

    def tube(self, name, points, radius, mat, sides=7, closed=False):
        line = [Vector(p) for p in points]
        if line[-1] == line[0]:
            closed = True
            line.pop()
        n = len(line)
        verts, faces = [], []
        # Parallel transport avoids twists around elbows and the seam on a rim.
        u, _ = _section(line[0], line[1])
        for i, p in enumerate(line):
            a = line[i - 1] if i or closed else p
            b = line[(i + 1) % n] if i < n - 1 or closed else p
            axis = ((p - a).normalized() + (b - p).normalized()).normalized()
            v = axis.cross(u).normalized()
            u = v.cross(axis)
            verts.extend(p + radius * (u * cos(j * tau / sides) + v * sin(j * tau / sides))
                         for j in range(sides))
            if i or closed:
                faces.extend(_strip(((i - 1) % n) * sides, i * sides, sides))
        if not closed:
            faces.extend([tuple(reversed(range(sides))), tuple(range((n - 1) * sides, n * sides))])
        self.mesh(name, verts, faces, mat, smooth=True)

    def ring(self, name, at, radius, tube_radius, mat, axis="x", sides=24, segments=6):
        normal = Vector(tuple(float(c == axis) for c in "xyz"))
        u, v = _section((0, 0, 0), normal)
        verts, faces = [], []
        for i in range(sides):
            radial = u * cos(i * tau / sides) + v * sin(i * tau / sides)
            for j in range(segments):
                point = Vector(at) + radial * (radius + tube_radius * cos(j * tau / segments))
                verts.append(point + normal * (tube_radius * sin(j * tau / segments)))
            faces.extend(_strip(i * segments, (i + 1) % sides * segments, segments))
        self.mesh(name, verts, faces, mat, smooth=True)

    def ball(self, name, at, radii, mat, sides=14, rings=8):
        x, y, z = radii
        verts = [Vector(at) + Vector((0, -y, 0))]
        faces = []
        for i in range(1, rings):
            a = i * pi / rings
            for j in range(sides):
                b = j * tau / sides
                verts.append(Vector(at) + Vector((x * sin(a) * cos(b), -y * cos(a), z * sin(a) * sin(b))))
            if i > 1:
                faces.extend(_strip(1 + (i - 2) * sides, 1 + (i - 1) * sides, sides))
        top = len(verts)
        verts.append(Vector(at) + Vector((0, y, 0)))
        for i in range(sides):
            j = (i + 1) % sides
            faces += [(0, i + 1, j + 1), (top, top - sides + j, top - sides + i)]
        self.mesh(name, verts, faces, mat, smooth=True)

    def finish(self):
        data = bpy.data.meshes.new(self.name)
        data.from_pydata(self.points, [], self.faces)
        data.update()
        root = bpy.data.objects.new(self.name, None)
        obj = bpy.data.objects.new(self.name + " coachwork", data)
        bpy.context.collection.objects.link(root)
        bpy.context.collection.objects.link(obj)
        obj.parent = root
        for name, indices in self.groups.items():
            obj.vertex_groups.new(name=name).add(indices, 1.0, "REPLACE")
        data.materials.append(_material())
        _project(data, self.slots, self.smoothed)
        _weather(data)
        return root


def _project(data, slots, smoothed):
    """Planar weathering stays continuous across panels, rivets and cloth folds."""
    uvs = data.uv_layers.new(name="UVMap").data
    for poly, slot, smooth in zip(data.polygons, slots, smoothed, strict=True):
        poly.use_smooth = smooth
        axis = max(range(3), key=lambda i: abs(poly.normal[i]))
        for index in poly.loop_indices:
            x, y, z = data.vertices[data.loops[index].vertex_index].co
            u = .5 + (y / 11.6 if axis == 0 else x / 4.4)
            v = .5 + y / 11.6 if axis == 2 else z / 4.8
            u, v = [max(.045, min(.955, t)) for t in (u, v)]
            uvs[index].uv = ((slot % 8 + u) / 8, (3 - slot // 8 + v) / 4)


def _weather(data):
    """Bake self-shading beyond the tower's shadow distance into GLB colour."""
    tree = BVHTree.FromPolygons([v.co for v in data.vertices], [p.vertices[:] for p in data.polygons])
    colors = data.color_attributes.new(name="Patina", type="FLOAT_COLOR", domain="POINT")
    samples = []
    for i in range(20):
        height = (i + .5) / 20
        radius = sqrt(1 - height ** 2)
        samples.append((radius * cos(i * 2.39996), radius * sin(i * 2.39996), height))
    for vertex, tint in zip(data.vertices, colors.data, strict=True):
        normal = vertex.normal
        u = normal.orthogonal().normalized()
        v = normal.cross(u)
        point = vertex.co + normal * .008
        shade = 0
        for a, b, c in samples:
            hit = tree.ray_cast(point, u * a + v * b + normal * c, .85)[3]
            if hit is not None:
                shade += 1 - hit / .85
        x, y, z = point
        soil = max(0, 1 - z / 1.32) * (.91 + .18 * sin(y * 17 + x * 6))
        factor = max(.32, 1 - shade * .035) * (1 - .14 * soil)
        tint.color = (factor, factor * (1 - .10 * soil), factor * (1 - .23 * soil), 1)


def bake_ground(roots):
    """Project the finished meshes at the valley's 25° sun elevation.

    Each model gets 16 directions, with a 24 m square around the parked
    origin. Contact and sun shade can be blended separately in the terrain.
    """
    size = 192
    atlas = Image.new("RGB", (8 * size, 4 * size))
    for row, name in enumerate(("truck", "tank")):
        model = next(obj for obj in roots if obj.name == name)
        mesh = model.children[0].data
        vertices = np.array([v.co[:] for v in mesh.vertices])
        faces = [list(f.vertices) for f in mesh.polygons]
        low = [face for face in faces if min(vertices[i, 2] for i in face) < .26]

        def project(points, polygons):
            mask = Image.new("L", (size, size))
            pen = ImageDraw.Draw(mask)
            xy = [tuple(p) for p in np.rint(size * (.5 + points / 24)).astype(int).tolist()]
            for face in polygons:
                pen.polygon([xy[i] for i in face], fill=255)
            return mask

        plan = vertices[:, :2]
        underneath = project(plan, faces).filter(ImageFilter.GaussianBlur(4.2))
        contact = project(plan, low).filter(ImageFilter.GaussianBlur(1.3))
        for i in range(16):
            a = i * tau / 16
            lean = np.array([cos(a), sin(a)]) / tan(radians(25))
            cast = project(plan + vertices[:, 2:3] * lean, faces)
            tile = Image.merge("RGB", (underneath, contact, cast.filter(ImageFilter.GaussianBlur(1.9))))
            atlas.paste(tile, ((i % 8) * size, (row * 2 + i // 8) * size))
    atlas.save(TEXTURES / "vehicle_ground.png", optimize=True)
