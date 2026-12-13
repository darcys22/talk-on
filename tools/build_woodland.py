# /// script
# requires-python = ">=3.13"
# dependencies = ["bpy==5.3.0", "numpy>=2.3", "pillow>=12"]
# ///
"""Build the editable woodland nursery and five opaque, single-surface trees.

Run uv run tools/build_woodland.py from the repository. Model in Blender Z-up
metres, with the root at ground level. Colour in each crown records leaf age
and how much sky the shoot sees, independently of the post's sun direction.
"""

import math
import random
from math import cos, sin, tau

import bpy
import bmesh
import numpy as np
from mathutils import Vector
from PIL import Image, ImageDraw

from build_assets import MODELS, SOURCE, TEXTURES, share_glb_textures

UP = Vector((0, 0, 1))
GOLDEN = math.pi * (3 - math.sqrt(5))
OAK = (118, 135, 71)
POPLAR = (143, 153, 82)
FIR = (75, 104, 78)
HAWTHORN = (106, 123, 60)
BARK = (86, 72, 52)


def foliage_material():
    """One tileable stipple map shared by every species, from sprays to leaves."""
    rng = np.random.default_rng(638)
    field = np.full((512, 512), 231.0)
    for size, contrast in [(6, 10), (18, 36), (43, 44), (115, 36), (260, 41)]:
        # Wrap before interpolation for a continuous seam on all four edges.
        samples = np.pad(rng.normal(size=(size, size)).astype("f"), 1, mode="wrap")
        image = Image.fromarray(samples)
        field += contrast * np.asarray(image.resize((512, 512), Image.Resampling.BICUBIC,
                                                    box=(1, 1, size + 1, size + 1)))
    path = TEXTURES / "woodland_leaves.png"
    grain = Image.fromarray(field.clip(60, 255).astype("uint8"))
    dry = random.Random(771)
    draw = ImageDraw.Draw(grain)
    for _ in range(1400):
        x, y = dry.randrange(512), dry.randrange(512)
        tone = dry.uniform(.68, 1.14) * field[y, x]
        for i in range(13):
            angle = i * GOLDEN
            reach = dry.uniform(1, 14)
            px, py = (x + cos(angle) * reach) % 512, (y + sin(angle) * reach) % 512
            width = dry.uniform(1.5, 4.1)
            leaf = int(min(255, max(64, tone + dry.uniform(-75, 62))))
            draw.ellipse((px - width, py - .59 * width, px + width, py + .59 * width), leaf)
    grain.save(path)
    mat = bpy.data.materials.new("Canopy • mottled leaf and bark")
    mat.use_nodes = True
    graph = mat.node_tree
    stipple = graph.nodes.new("ShaderNodeTexImage")
    stipple.image = bpy.data.images.load(str(path))
    stipple.image.name = path.stem
    stipple.location = (-800, 120)
    pigment = graph.nodes.new("ShaderNodeVertexColor")
    pigment.layer_name = "Pigment"
    pigment.location = (-800, -180)
    shading = graph.nodes.new("ShaderNodeMixRGB")
    shading.blend_type = "MULTIPLY"
    shading.inputs[0].default_value = 1
    shading.location = (-460, 120)
    shader = graph.nodes.get("Principled BSDF")
    shader.inputs["Roughness"].default_value = .98
    graph.links.new(stipple.outputs["Color"], shading.inputs[1])
    graph.links.new(pigment.outputs["Color"], shading.inputs[2])
    graph.links.new(shading.outputs[0], shader.inputs["Base Color"])
    return mat


def radial(angle, radius, height=0):
    return Vector((cos(angle) * radius, sin(angle) * radius, height))


class Tree:
    def __init__(self, seed):
        self.rng = random.Random(seed)
        self.vertices = []
        self.colors = []
        self.faces = []
        self.fringe_rng = random.Random(seed + 973)
        self.normals = {}

    def point(self, co, color, tone):
        self.vertices.append(co)
        self.colors.append(tuple((value * tone / 255) ** 2.2 for value in color) + (1,))
        return len(self.vertices) - 1

    def link(self, lower, upper):
        """Bridge successive counterclockwise rings, including pointed tips."""
        for i in range(max(len(lower), len(upper))):
            a, b = lower[(i - 1) % len(lower)], upper[(i - 1) % len(upper)]
            face = [a]
            if len(lower) > 1:
                face.append(lower[i])
            if len(upper) > 1:
                face.append(upper[i])
            self.faces.append((*face, b))

    def branch(self, path, radii, sides=4):
        path = list(map(Vector, path))
        direction = (path[-1] - path[0]).normalized()
        across = direction.orthogonal().normalized()
        along = direction.cross(across)
        ring = []
        for origin, radius in zip(path, radii, strict=True):
            previous, ring = ring, []
            for i in range(sides):
                a = tau * i / sides
                offset = radius * (across * cos(a) + along * sin(a))
                tone = self.rng.uniform(.74, 1.16) if origin.z else .56
                ring.append(self.point(origin + offset, BARK, tone))
            if previous:
                self.link(previous, ring)
            else:
                self.faces.append(tuple(reversed(ring)))
        self.faces.append(tuple(ring))

    def fringe(self, a, b, out, color, exposure):
        """Fine scalloped fringes grow from the branches in the exposed crown."""
        p, q = self.vertices[a], self.vertices[b]
        rand = self.fringe_rng.uniform

        def tuft(t, length):
            offset = out * length + UP * rand(-.4, .35)
            return self.point(p.lerp(q, t) + offset, color, exposure * rand(.85, 1.18))

        left = tuft(.25, rand(.5, 1.18))
        mid = tuft(.5, rand(.23, .60))
        right = tuft(.75, rand(.5, 1.18))
        self.faces.extend([(a, left, mid), (a, mid, b), (mid, right, b)])

    def shoots(self, start, count, size, color):
        """Scatter small rounded sprays of young leaves over the lit crown."""
        rand = self.fringe_rng.uniform
        surface = list(range(start, len(self.vertices)))
        for idx in self.fringe_rng.sample(surface, count):
            normal = self.normals[idx]
            if abs(normal.z) > .94:
                continue
            tangent = normal.cross(UP).normalized()
            along = normal.cross(tangent)
            width = size * rand(.48, 1.0)
            phase = rand(0, tau)
            origin = self.vertices[idx] - normal * (.27 * width)
            tone = rand(.81, 1.16) + normal.z * .13
            edge = []
            for i in range(6):
                a = phase + i * tau / 6
                offset = (cos(a) * tangent + sin(a) * along) * width * rand(.57, 1.13)
                p = origin + offset + normal * width * rand(.28, .77)
                j = self.point(p, color, tone * rand(.85, 1.10))
                self.normals[j] = (normal + offset * .38).normalized()
                edge.append(j)
            self.link(edge, [idx])

    def canopy(self, centre, radii, color, subdivisions, shoots=0, size=.8):
        """Grow a continuous envelope around leaf clusters in different directions."""
        mesh = bmesh.new()
        bmesh.ops.create_icosphere(mesh, subdivisions=subdivisions, radius=1)
        mesh.verts.index_update()
        rand = self.rng.uniform
        buds = []
        count = 22 if subdivisions <= 3 else 44
        for i in range(count):
            z = (i + .5) * 2 / count - 1
            direction = radial(i * GOLDEN, math.sqrt(1 - z * z), z)
            buds.append((direction, rand(.63, .81), rand(.35, .43) * (24 / count) ** .33))
        start = len(self.vertices)
        for vert in mesh.verts:
            u = vert.co
            spread = .77
            for axis, reach, radius in buds:
                along = reach * u.dot(axis)
                rest = radius * radius - reach * reach + along * along
                if rest > 0:
                    spread = max(spread, along + math.sqrt(rest))
            spread += rand(-.05, .05)
            h = u.z
            scale = 1 - .11 * h + .06 * sin(4.5 * u.y - 2.3 * u.x)
            offset = Vector((u.x * radii[0] * scale, u.y * radii[1] * scale, h * radii[2]))
            vert_color = (.90 + .25 * h + (spread - 1) * .79) * rand(.87, 1.13)
            idx = self.point(centre + offset * spread, color, vert_color)
            self.normals[idx] = (u + .18 * UP).normalized()
        for face in mesh.faces:
            self.faces.append(tuple(start + v.index for v in face.verts))
        mesh.free()
        if shoots:
            self.shoots(start, shoots, size, color)

    def mesh(self, name, material):
        mesh = bpy.data.meshes.new(name)
        mesh.from_pydata(self.vertices, [], self.faces, shade_flat=False)
        if mesh.validate():
            raise ValueError(f"Invalid {name} geometry")
        mesh.update()
        normals = [self.normals[v.index].lerp(v.normal, .31).normalized()
                   if v.index in self.normals else v.normal for v in mesh.vertices]
        mesh.normals_split_custom_set_from_vertices(normals)
        pigment = mesh.color_attributes.new(name="Pigment", type="FLOAT_COLOR", domain="POINT")
        for vertex, value in zip(pigment.data, self.colors, strict=True):
            vertex.color = value
        uv = mesh.uv_layers.new(name="Leaf grain")
        for face in mesh.polygons:
            axis = max(range(3), key=lambda i: abs(face.normal[i]))
            for loop in face.loop_indices:
                co = mesh.vertices[mesh.loops[loop].vertex_index].co
                uv.data[loop].uv = (co[(axis + 1) % 3] / 9, co[(axis + 2) % 3] / 9)
        mesh.materials.append(material)
        obj = bpy.data.objects.new(name, mesh)
        bpy.context.collection.objects.link(obj)
        return obj


def oak(t):
    """Old pasture oak with a crooked pollard head, elbows and forked limbs."""
    t.branch([(0, 0, 0), (-.18, .19, .6), (.24, .25, 3), (-.2, .13, 4.5),
              (.18, -.28, 6.2), (-.36, .04, 11)], [.83, .61, .51, .48, .35, .16], 7)
    rand = t.rng.uniform
    for i in range(11):
        a = i * GOLDEN
        reach = rand(3.5, 4.7) if i < 7 else rand(2.1, 3.3)
        fork = Vector((0, .15, 3.1 + i * .34))
        elbow = fork + radial(a - .22, reach * .46, rand(.65, 1.98))
        tip = radial(a, reach, 6.2 + i * .52 + rand(-.52, .58))
        t.branch([fork, elbow, tip], [.30 - .012 * i, .16, .05], 3)
        twin = tip + radial(a + 1.5, rand(1.2, 2.1), rand(-.82, .48))
        t.branch([elbow, twin], [.16, .04], 3)
    t.canopy(UP * 9.31, (5.84, 5.76, 4.57), OAK, 4, 70, .68)


def poplar(t):
    """Ascending branches cling to a narrow leader. Fine shoots break the edge."""
    t.branch([(0, 0, 0), (.07, -.14, 1), (-.1, 0, 6), (.24, .22, 16.8)],
             [.56, .34, .29, .09], 6)
    for i in range(7):
        a = i * GOLDEN
        lift = i / 7
        width = 1 - (1.58 * (lift - .40)) ** 2
        radius = 1.65 * width * t.rng.uniform(.78, 1.18)
        tip = radial(a, radius, 4.1 + lift * 12.8)
        t.branch([UP * (tip.z - 3.5), tip], [.093, .05], 3)
    t.canopy(UP * 10.55, (2.76, 2.82, 8.49), POPLAR, 4, 106, .53)


def fir(t):
    """Irregular tiers of long drooping fronds taper to a broken spire."""
    t.branch([(0, 0, 0), (0, 0, .75), (.12, .1, 12.9), (.24, 0, 16.8)],
             [.49, .34, .16, .03], 6)
    rand = t.rng.uniform
    for tier in range(16):
        level = tier / 16
        origin = Vector((.2 * level, .1 * level, 3.8 + 12.42 * level))
        width = (1 - level) ** .77 * rand(3.15, 3.90)
        sides = 24 if tier < 10 else 16
        underside = [t.point(origin - UP * .35, FIR, .49)]
        edge, fold = [], []
        for i in range(sides):
            angle = tier * GOLDEN + tau * (i + rand(-.26, .26)) / sides
            tip = i % 2 == 0
            length = width * rand(.91, 1.18) * (1 if tip else .61)
            droop = length * rand(.29, .53) + .25
            edge.append(t.point(origin + radial(angle, length, -droop), FIR,
                                rand(.73, 1.19) if tip else rand(.61, .90)))
            fold.append(t.point(origin + radial(angle, length * .61, .42 - droop * .23),
                                FIR, rand(.84, 1.29)))
            t.normals[edge[-1]] = radial(angle, .95, .31)
            t.normals[fold[-1]] = radial(angle, .82, .57)
        t.link(underside, edge)
        t.link(edge, fold)
        t.link(fold, [t.point(origin + UP * 1.39, FIR, .90 + level * .29)])
        for i in range(0, sides, 2):
            out = (t.vertices[edge[i]] - origin).normalized()
            t.fringe(edge[i - 1], edge[i], out * min(.60, width * .39), FIR, .85)


def hedge(t):
    """Overlapping hawthorn stools for irregular field boundaries."""
    t.canopy(Vector((.11, -.66, .84)), (1.73, 1.25, 1.29), HAWTHORN, 2, 3, .28)
    t.canopy(Vector((-.08, .66, 1.0)), (1.67, 1.29, 1.22), HAWTHORN, 2, 3, .26)


def copse(t):
    """Lightweight canopy tree for the far side of the valley."""
    t.branch([(0, 0, 0), (.29, -.21, 3.4), (-.14, .17, 7.8)], [.53, .32, .22], 5)
    for i in range(4):
        t.branch([(.26, -.2, 3.2 + i * .3), radial(i * GOLDEN, 2.75, 6.52)], [.21, .09], 3)
    t.canopy(UP * 9.30, (4.79, 4.89, 4.06), OAK, 3)


def main():
    bpy.ops.wm.read_factory_settings(use_empty=True)
    material = foliage_material()
    for i, builder in enumerate((oak, poplar, fir, hedge, copse)):
        tree = Tree(751 + i)
        builder(tree)
        name = "woodland_" + builder.__name__
        bpy.ops.object.select_all(action="DESELECT")
        obj = tree.mesh(name, material)
        obj.select_set(True)
        bpy.context.view_layer.objects.active = obj
        path = MODELS / (name + ".glb")
        bpy.ops.export_scene.gltf(filepath=str(path), export_format="GLB", use_selection=True,
                                  export_yup=True, export_animations=False, export_vertex_color="ACTIVE")
        share_glb_textures(path)
        print(name, len(obj.data.loop_triangles), "triangles", tuple(round(v, 2) for v in obj.dimensions))
        obj.location.x = (i - 2) * 16
    for image in bpy.data.images:
        if image.source == "FILE" and image.filepath:
            image.pack()
    bpy.context.preferences.filepaths.save_version = 0
    bpy.ops.wm.save_as_mainfile(filepath=str(SOURCE / "woodland.blend"), compress=True)


if __name__ == "__main__":
    main()
