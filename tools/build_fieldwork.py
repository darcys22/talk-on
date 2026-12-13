# /// script
# requires-python = ">=3.13"
# dependencies = ["bpy==5.3.0", "numpy>=2.3", "pillow>=12"]
# ///
"""Bake seamless landscape noise and author the roadside set in Blender."""

import math
import random

import bpy
import numpy as np
from PIL import Image

import build_assets as art


def landscape_noise():
    """Three independent periodic signals for sky, crop and river materials."""
    rng = np.random.default_rng(565)
    y, x = np.mgrid[0:512, 0:512]
    channels = []
    for roughness in (.59, .76, .92):
        result = np.zeros_like(x, dtype=float)
        for level in range(7):
            count = 4 << level
            u, v = x * count / 512, y * count / 512
            ix, iy = u.astype(int), v.astype(int)
            fx, fy = u - ix, v - iy
            fx, fy = fx * fx * (3 - 2 * fx), fy * fy * (3 - 2 * fy)
            data = rng.normal(size=(count, count))
            a = data[iy, ix] * (1 - fx) + data[iy, (ix + 1) % count] * fx
            b = data[(iy + 1) % count, ix] * (1 - fx) + data[(iy + 1) % count, (ix + 1) % count] * fx
            result += ((1 - fy) * a + fy * b) * roughness ** level
        channels.append((result - result.mean()) / result.std())
    texture = np.clip(128 + 43 * np.stack(channels, axis=-1), 0, 255).astype(np.uint8)
    Image.fromarray(texture).save(art.TEXTURES / "valley_noise.png")


def fence():
    """Ten metre sheep hurdle with three rails and pegged braces."""
    root = art.group("Pasture boundary")
    rng = random.Random(222)
    for i in range(4):
        x = i * 2.5 - 5
        h = rng.uniform(1.34, 1.51)
        art.box(root, "Weathered oak post", (.19, h, .19), (x, h / 2, 0), art.WOOD, .008)
        art.box(root, "Split cap", (.22, .06, .22), (x, h, 0), art.FLOOR, 0, (.17, 0, 0))
        for j in range(3):
            y = .36 + j * .405
            z = .132 * (-1 if i % 2 else 1)
            art.box(root, "Adzed rail", (2.66, .145, .065), (x + 1.25, y, z),
                    art.WOOD if (i + j) % 4 else art.RUST, 0, (0, 0, rng.uniform(-.024, .024)))
            art.box(root, "Square iron peg", (.06, .055, .37), (x, y, 0), art.IRON, 0)
        if i % 2 == 0:
            art.box(root, "Diagonal stay", (2.46, .125, .06), (x + 1.25, .77, .064),
                    art.WOOD, 0, (0, 0, .33))
    return root


def telegraph():
    root = art.group("Creosoted telephone pole")
    art.rod(root, "Tapered larch", (0, 0, 0), (0, 9.8, 0), .23, art.WOOD, 8, .135)
    art.rod(root, "Tarred foot", (0, 0, 0), (0, 1.4, 0), .25, art.BAKELITE, 8, .225)
    art.box(root, "Pitch cap", (.33, .105, .36), (0, 9.8, 0), art.IRON, .012, (.26, 0, 0))
    for y in (8.2, 9.25):
        art.box(root, "Crossarm", (.18, .19, 3.5), (.22, y, 0), art.WOOD, .012)
        art.box(root, "Hoop iron", (.51, .12, .34), (.075, y, 0), art.FLOOR, .015)
        for side in (-1, 1):
            art.box(root, "Stay", (.075, .075, 1.28), (.137, y - .39, .56 * side),
                    art.IRON, 0, (-.58 * side, 0, 0))
            for z in (.75 * side, 1.46 * side):
                art.box(root, "Spindle", (.068, .34, .068), (.22, y + .14, z), art.IRON, 0)
                for h, r in ((.22, .115), (.31, .093)):
                    art.rod(root, "Glazed insulator", (.22, y + h, z), (.22, y + h + .098, z),
                            r, art.CREAM, 6, r * .63).modifiers.clear()
    return root


def wires():
    root = art.group("Forty metre copper span")
    for cord, (z, y) in enumerate(((-1.46, 9.56), (1.46, 9.56), (-.75, 8.51), (.75, 8.51))):
        points = [(40 * i / 12 + .22, y - (.76 + .07 * cord) * (1 - (i / 6 - 1)**2), z)
                  for i in range(13)]
        art.tube(root, "Sagging wire", points, .028, art.IRON)
    return root


def hayrick():
    """Hand-stacked hay, irregular layers with a peaked rain-shedding cap."""
    root = art.group("Stacked hay")
    rng = random.Random(29)
    for n, (x, z) in enumerate(((0, 0), (-2.7, .9), (2.2, 1.64))):
        h = (1.2, .85, .93)[n]
        for y, a, b, height, pigment in [
            (.02, .96, 1.31, .6, art.CANVAS), (.53, 1.38, 1.25, 1.05, art.CREAM),
            (1.49, 1.31, 1.25, .39, art.CANVAS), (1.78, 1.45, .38, 1.27, art.CREAM),
            (2.94, .41, .12, .21, art.CANVAS)
        ]:
            obj = art.rod(root, "Raked layer", (x, y*h, z), (x, (y+height)*h, z),
                          a*h, pigment, 13, b*h)
            obj.modifiers.clear()
            for vertex in obj.data.vertices:
                vertex.co.x *= rng.uniform(.94, 1.06)
                vertex.co.y *= rng.uniform(.94, 1.06)
                vertex.co.z += rng.uniform(-.065, .065)
        art.rod(root, "Willow stake", (x, 2.9*h, z), (x-.1, 3.54*h, z), .06, art.WOOD, 5)
        for j in range(6):
            theta = j * math.tau / 6 + .24
            points = [(x+r*h*math.cos(theta), y*h, z+r*h*math.sin(theta))
                      for r, y in ((1.28,.31),(1.46,1.84),(.39,3.07),(.06,3.21))]
            art.tube(root, "Sisal tie", points, .025, art.WOOD)
    return root


def main():
    landscape_noise()
    bpy.ops.wm.read_factory_settings(use_empty=True)
    art.make_materials()
    for i, builder in enumerate((fence, telegraph, wires, hayrick)):
        art.export_model("field_" + builder.__name__, builder)
        art.ROOTS[-1].location.y = i * 14
    for image in bpy.data.images:
        if image.filepath and image.source == "FILE" and image.users:
            image.pack()
    bpy.context.preferences.filepaths.save_version = 0
    bpy.ops.wm.save_as_mainfile(filepath=str(art.SOURCE / "fieldwork.blend"), compress=True)


if __name__ == "__main__":
    main()
