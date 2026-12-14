"""The valley's six-wheel hauler. Dimensions are metres with the cab facing -Z."""

from math import cos, pi, sin, tau

from vehicle_art import Vehicle


def _loft(v, label, sections, paint, smooth=False):
    """Close a sequence of stamped cross sections, preserving their corner lines."""
    n = len(sections[0])
    vertices = [p for section in sections for p in section]
    faces = [tuple(reversed(range(n)))]
    for i in range(len(sections) - 1):
        for j in range(n):
            a = i * n + j
            b = i * n + (j + 1) % n
            faces.append((a, b, b + n, a + n))
    faces.append(tuple(range(len(vertices) - n, len(vertices))))
    v.mesh(label, vertices, faces, paint, smooth=smooth)


def _wheel(v, side, z, spare=False):
    # The spare sits transversely between cab and tilt. All seven tyres use
    # the same turned section and directional lugs, including the inner bead.
    def point(axial, y, length):
        if spare:
            return .555 + length, 1.835 + y, z - axial
        return side * (1.043 + axial), .568 + y, z + length

    def lathe(label, profile, paint, smooth=False):
        vertices, faces = [], []
        n = len(profile)
        for i in range(32):
            t = tau * i / 32
            vertices.extend(point(x, r * cos(t), r * sin(t)) for x, r in profile)
            for j in range(n):
                k = (i + 1) % 32
                l = (j + 1) % n
                faces.append((i * n + j, k * n + j, k * n + l, i * n + l))
        v.mesh(label, vertices, faces, paint, smooth=smooth)

    def boss(label, a, b, radius, paint, sides=16, taper=None):
        v.rod(label, point(a, 0, 0), point(b, 0, 0), radius, paint, sides, taper)

    lathe("Pneumatic casing", [
        (-.166, .269), (-.192, .34), (-.208, .406), (-.18, .502), (-.131, .534),
        (.131, .534), (.18, .502), (.208, .406), (.192, .34), (.166, .269),
    ], "rubber", True)
    for i in range(28):
        # Two banks of interlocking cleats wrap over the shoulders.
        for half in (-1, 1):
            def cleat(x, r, offset):
                t = (i + offset + (.26 if half > 0 else 0)) * tau / 28
                return [point(x * half, radius * cos(t + a), radius * sin(t + a))
                        for radius, a in ((r - .042, -.072), (r, -.065), (r, .065), (r - .042, .072))]
            _loft(v, "Herringbone tread", [cleat(0, .568, -.18), cleat(.139, .565, .12),
                                             cleat(.196, .504, .17)], "tread")

    lathe("Rolled rim", [
        (-.178, .276), (.172, .276), (.208, .316), (.223, .308), (.221, .275),
        (.14, .232), (.097, .221), (-.178, .226),
    ], "sage")
    boss("Recessed rim bed", -.176, .115, .24, "iron", 24)
    boss("Pressed wheel dish", .104, .165, .226, "green", 24, .187)
    boss("Weathered bearing cover", .157, .222, .119, "rim", 16, .096)
    boss("Hub cap", .215, .242, .087, "green", 16, .076)
    for i in range(8):
        t = tau * i / 8
        y, l = .145 * cos(t), .145 * sin(t)
        v.rod("Wheel nut", point(.159, y, l), point(.193, y, l), .023, "rim", 6)
        y, l = .199 * cos(t + .2), .199 * sin(t + .2)
        v.rod("Wheel dish recess", point(.134, y, l), point(.163, y, l), .026, "black", 8)


def _frame(v):
    for z in (-2.43, 1.07, 2.46):
        v.rod("Axle", (-1.0, .568, z), (1.0, .568, z), .115, "iron")
        v.ball("Differential", (0, .56, z), (.275, .239, .224), "iron", 10, 6)
        for side in (-1, 1):
            _wheel(v, side, z)
            x = side * .624
            for j in range(3):
                d = .59 - j * .11
                y = .731 - j * .039
                _loft(v, "Leaf spring", [
                    [(x + u, y + h + w, z + k) for u, w in
                     ((-.07, 0), (.07, 0), (.07, .045), (-.07, .045))]
                    for k, h in ((-d, .105), (-d / 2, .03), (0, 0), (d / 2, .03), (d, .105))
                ], "iron")
            v.box("Axle shackle", (.19, .27, .16), (x, .677, z), "mud")
    v.rod("Propeller shaft", (0, .56, -2.43), (0, .56, 2.46), .072, "iron")
    for side in (-1, 1):
        v.box("Ladder rail", (.19, .241, 6.87), (side * .622, .921, .035), "iron", .023)
        v.box("Cab step", (.49, .093, 1.118), (side * 1.023, .649, -1.197), "green", .025)
        for i in range(3):
            v.box("Shoe grip", (.038, .016, .9), (side * (1.06 + .077 * i), .695, -1.18), "rim")
        v.box("Running board bracket", (.406, .35, .103), (side * .796, .782, -.815), "iron")
        v.box("Rubber splash apron", (.533, .796, .045), (side * 1.032, .693, 3.109), "rubber",
              rotation=(.084, 0, 0))
        v.box("Mudflap keeper", (.562, .083, .037), (side * 1.032, 1.044, 3.16), "steel")
        for i in range(3):
            x = side * (.84 + .19 * i)
            v.rod("Keeper bolt", (x, 1.04, 3.16), (x, 1.04, 3.19), .021, "iron", 6)
    v.box("Crossmember", (2.276, .24, .18), (0, .96, 3.327), "iron", .027)
    v.box("Slatted tool locker", (.501, .54, .893), (-.973, .78, -.052), "green", .05)
    v.box("Hinged locker front", (.05, .436, .802), (-1.23, .78, -.052), "sage", .021)
    for z in (-.31, .203):
        v.box("Locker clasp", (.058, .19, .072), (-1.257, .943, z), "steel", .01)
    v.box("Pressed tank", (.565, .534, .91), (.928, .781, -.035), "olive", .124)
    for z in (-.321, .255):
        _loft(v, "Keeper strap", [[(.928 + x, .781 + y, z + dz) for x, y in [
            (-.294, -.15), (-.16, -.284), (.16, -.284), (.294, -.15),
            (.294, .15), (.16, .284), (-.16, .284), (-.294, .15),
        ]] for dz in (-.042, .042)], "iron")
    v.rod("Filler cap", (1.08, 1.01, -.18), (1.08, 1.105, -.18), .089, "steel")
    for z in (.231, 1.823, 2.846):
        v.box("Body bearer", (2.313, .14, .154), (0, 1.112, z), "wood_dark", .015)
    for z in (-3.089, -1.61, -.735):
        v.box("Cab bearer", (1.835, .14, .154), (0, 1.068, z), "iron", .015)


def _wings(v, side):
    arc = [-1.16, -.92, -.68, -.43, -.21, 0, .22, .45, .72, 1., 1.36]
    flare = [(.632, .678), (.68, .724), (1.217, .73), (1.29, .712),
             (1.338, .665), (1.339, .586), (1.285, .597), (1.265, .645), (.632, .638)]

    def station(t, x, r):
        return side * x, .568 + r * cos(t), -2.43 + r * sin(t)

    _loft(v, "Rolled front wing", [[station(t, x, r) for x, r in flare] for t in arc], "green")
    v.tube("Fender welt", [station(t, 1.334, .63) for t in arc], .017, "sage", 6)
    v.box("Wing step", (.53, .083, .37), (side * 1.038, .856, -1.672), "green", .023)
    v.box("Front splash apron", (.422, .506, .046), (side * 1.081, .598, -1.778), "rubber",
          rotation=(.137, 0, 0))


def _bonnet(v):
    # A narrow radiator shell opens into a higher cowl at the windscreen.
    def station(z, w, h):
        shape = [(0, 1.028), (w - .104, 1.028), (w, 1.124), (w, h - .208),
                 (w - .034, h - .119), (w - .122, h - .045), (w - .25, h - .012), (0, h)]
        return [(x, y, z) for x, y in shape] + [(-x, y, z) for x, y in reversed(shape[1:-1])]

    _loft(v, "Pressed bonnet", [station(-3.338, .741, 1.84), station(-3.259, .794, 1.886),
                               station(-2.157, .799, 1.925), station(-1.91, .923, 1.936)], "green")
    v.tube("Centre bonnet hinge", [(0, 1.854, -3.306), (0, 1.889, -3.25),
                                    (0, 1.939, -1.899)], .022, "sage")
    v.box("Grille shell", (1.332, .876, .126), (0, 1.349, -3.321), "sage", .049)
    v.box("Radiator shadow", (1.189, .767, .088), (0, 1.334, -3.363), "black", .023)
    for i in range(13):
        v.box("Grille fin", (.037, .749, .054), ((i - 6) * .089, 1.336, -3.407), "sage", .014)
    for y in (1.116, 1.545):
        v.box("Grille rail", (1.184, .031, .032), (0, y, -3.395), "steel")
    v.box("Maker's lozenge", (.172, .172, .037), (0, 1.619, -3.439), "brass",
          rotation=(0, 0, pi / 4))
    v.rod("Enamel medallion", (0, 1.619, -3.45), (0, 1.619, -3.473), .067, "green")
    v.box("Front bumper", (2.598, .263, .224), (0, .836, -3.451), "iron", .049)
    v.box("Bumper wear lip", (2.545, .046, .09), (0, .943, -3.514), "rim", .013)
    for side in (-1, 1):
        _wings(v, side)
        x = side * .802
        for i in range(9):
            z = -3.083 + .074 * i
            v.box("Cooling slot", (.016, .254, .037), (x, 1.506, z), "black",
                  rotation=(.148, 0, 0))
            v.box("Louvre", (.036, .252, .024), (x, 1.514, z - .026), "sage",
                  rotation=(.148, 0, 0))
        v.box("Bonnet catch", (.052, .195, .045), (x, 1.493, -2.244), "steel", .011)
        v.rod("Hinge pin", (x, 1.654, -3.202), (x, 1.69, -2.181), .017, "rim", 6)
        x = side * 1.009
        v.rod("Lamp pedestal", (x, 1.034, -2.948), (x, 1.407, -3.077), .064, "iron")
        v.ball("Lamp bucket", (x, 1.435, -3.052), (.219, .222, .235), "green")
        for a, b, r, mat in ((-3.115, -3.202, .221, "iron"), (-3.198, -3.248, .215, "rim"),
                             (-3.241, -3.275, .175, "lamp")):
            v.rod("Headlight", (x, 1.435, a), (x, 1.435, b), r, mat, 20)
        for dx in (-.084, .084):
            v.rod("Lens guard", (x + dx, 1.226, -3.284), (x + dx, 1.642, -3.284),
                  .014, "iron", 6)
        v.box("Bumper marking", (.323, .188, .018), (side * 1.076, .831, -3.562), "cream")
        v.ring("Tow eye", (side * .66, .719, -3.543), .098, .027, "steel", axis="z", sides=12)


def _cab(v):
    def section(y, w, nose, tail, corner):
        return [(x, y, z) for x, z in [
            (-w + corner, nose), (w - corner, nose), (w, nose + corner), (w, tail - corner),
            (w - corner, tail), (-w + corner, tail), (-w, tail - corner), (-w, nose + corner)
        ]]

    _loft(v, "Cab", [section(.914, 1.012, -1.875, -.596, .146),
                     section(1.256, 1.024, -2.031, -.596, .116),
                     section(1.84, 1.024, -2.017, -.596, .116),
                     section(2.585, 1.024, -1.827, -.596, .116)], "green")
    _loft(v, "Drip gutter", [section(2.552, 1.084, -1.967, -.535, .171),
                             section(2.601, 1.084, -1.967, -.535, .171)], "iron")
    _loft(v, "Crowned roof", [section(2.586, 1.081, -1.971, -.53, .173),
                              section(2.663, 1.037, -1.891, -.558, .21),
                              section(2.722, .892, -1.799, -.664, .23),
                              section(2.743, .683, -1.608, -.845, .151)], "sage")
    for side in (-1, 1):
        # Split windscreen. The opaque glass includes a cool reflection of the sky.
        x = side * .444
        for y, width, height, z, mat in [
            (2.233, .881, .625, -1.926, "rubber"),
            (2.233, .797, .543, -1.946, "glass"),
            (2.414, .788, .129, -1.913, "glint"),
        ]:
            v.box("Split windscreen", (width, height, .042), (x, y, z), mat, .009, (.25, 0, 0))
        v.rod("Wiper lever", (x + .229, 2.525, -1.924), (x - .053, 2.103, -2.027),
              .019, "iron", 6)
        v.rod("Blade", (x - .267, 2.064, -2.043), (x + .232, 2.155, -2.02), .022, "rubber", 6)
        for width, height, x1, z, mat in [
            (1.025, 1.006, 1.024, -1.244, "iron"),
            (.986, .942, 1.044, -1.246, "green"),
        ]:
            v.box("Door", (.056, height, width), (x1 * side, 1.472, z), mat, .021)
        for x1, low, high, back, front, mat in [
            (1.028, 1.938, 2.528, -.704, -1.847, "rubber"),
            (1.048, 1.976, 2.485, -.75, -1.796, "glass"),
            (1.061, 2.343, 2.483, -.758, -1.697, "glint"),
        ]:
            _loft(v, "Side window", [
                [(side * x, low, back), (side * x, low, front), (side * x, high, front + (high - low) * .25),
                 (side * x, high, back)] for x in (x1 - .024, x1 + .017)
            ], mat)
        v.box("Quarter light", (.044, .574, .043), (side * 1.075, 2.231, -1.46), "green")
        v.box("Belt line", (.07, .065, 1.136), (side * 1.066, 1.918, -1.279), "sage", .013)
        v.box("Door handle", (.073, .052, .204), (side * 1.097, 1.786, -.931), "rim", .018)
        for y in (1.176, 1.724):
            v.box("Strap hinge", (.054, .115, .084), (side * 1.085, y, -1.716), "rim", .011)
        # Faded winged wheel insignia on the door.
        for y, w in ((1.451, .477), (1.526, .66)):
            v.box("Coach line", (.016, .044, w), (side * 1.076, y, -1.222), "cream")
        for x1, r, mat in ((1.084, .177, "cream"), (1.097, .124, "green"), (1.105, .043, "cream")):
            v.rod("Fleet roundel", (side * 1.068, 1.461, -1.222), (side * (x1 + .012), 1.461, -1.222),
                  r, mat, 20)
        for y in (1.844, 2.173):
            v.rod("Mirror brace", (side * 1.01, y, -1.811), (side * 1.345, 2.289, -1.902),
                  .021, "iron", 6)
        v.box("Mirror surround", (.187, .283, .057), (side * 1.358, 2.332, -1.898), "green", .024)
        v.box("Mirror", (.15, .232, .014), (side * 1.358, 2.332, -1.865), "glint")
        v.rod("Indicator", (side * .842, 1.854, -1.984), (side * .842, 1.854, -2.062),
              .066, "amber")
    _wheel(v, 1, -.316, True)
    v.box("Spare bracket", (1.143, .225, .287), (.442, 1.338, -.369), "iron")
    v.tube("Exhaust", [(-.576, .697, -1.81), (-.869, .69, -.554), (-.872, 1.297, -.385),
                       (-.872, 2.826, -.385), (-.9, 2.976, -.332)], .073, "iron", 10)
    v.rod("Exhaust heat shield", (-.872, 1.395, -.385), (-.872, 2.468, -.385),
          .114, "steel", 14)
    for y in (1.506, 2.35):
        v.rod("Exhaust clamp", (-.872, y, -.385), (-.872, y + .058, -.385), .121, "iron", 14)


BOWS = (-.042, .822, 1.686, 2.55, 3.414)


def _bed(v):
    v.box("Flatbed frame", (2.432, .18, 3.614), (0, 1.245, 1.683), "green", .022)
    v.box("Oak deck", (2.355, .083, 3.549), (0, 1.34, 1.686), "wood_dark")
    for i in range(4):
        y = 1.445 + i * .161
        v.box("Tailboard", (2.368, .15, .103), (0, y, 3.42), "wood", .009)
        v.box("Front board", (2.368, .15, .094), (0, y, -.053), "wood_dark")
        for side in (-1, 1):
            v.box("Side board", (.066, .15, 3.526), (1.188 * side, y, 1.686), "wood", .009)
    for side in (-1, 1):
        v.box("Lower capping", (.119, .076, 3.587), (1.209 * side, 1.32, 1.686), "sage", .012)
        v.box("Top rail", (.077, .076, 3.52), (1.148 * side, 2.038, 1.686), "green", .012)
        for z in BOWS:
            v.box("Stake", (.108, .833, .113), (side * 1.241, 1.622, z), "green", .013)
            v.box("Stake socket", (.153, .252, .164), (side * 1.245, 1.337, z), "iron", .014)
            for y in (1.361, 1.641, 1.804):
                v.rod("Coach bolt", (side * 1.285, y, z), (side * 1.334, y, z), .024, "steel", 6)
        for x in (.662, 1.122):
            v.box("Tailgate strap", (.107, .789, .092), (side * x, 1.652, 3.496), "green", .019)
            v.rod("Hinge", (side * (x - .098), 1.33, 3.511), (side * (x + .098), 1.33, 3.511),
                  .061, "steel", 10)
            for y in (1.506, 1.867):
                v.rod("Hinge pin", (side * x, y, 3.53), (side * x, y, 3.56), .023, "rim", 6)
        for y in (1.54, 1.804):
            v.box("Reflector slash", (.104, .359, .029), (side * .893, y, 3.482), "cream",
                  rotation=(0, 0, side * .65))
        v.box("Lamp tray", (.397, .19, .146), (side * .916, 1.037, 3.428), "iron", .024)
        for x, color in ((1.0, "red"), (.839, "amber")):
            v.rod("Stop lamp", (x * side, 1.036, 3.484), (x * side, 1.036, 3.53), .067, color)
    v.box("Rear coping", (2.454, .092, .105), (0, 2.033, 3.474), "sage", .016)
    v.box("Rear step", (1.265, .114, .287), (0, .8, 3.427), "steel", .036)
    v.box("Cargo in shade", (2.25, 1.401, 2.181), (0, 2.092, 1.165), "black")
    for x, y in ((-.551, 2.132), (.42, 2.027), (.56, 2.489)):
        v.box("Freight case", (.849, .441, .721), (x, y, 2.757), "wood_dark", .024)
        for dx in (-.309, .309):
            v.box("Packing band", (.073, .451, .743), (x + dx, y, 2.757), "wood", .012)
        v.box("Crate label", (.188, .126, .016), (x - .091, y, 3.125), "sand")
    v.rod("Canvas parcel", (-.915, 2.545, 2.86), (-.181, 2.545, 2.86), .208, "olive", 14)
    for x in (-.738, -.393):
        v.rod("Parcel cord", (x, 2.545, 2.86), (x + .054, 2.545, 2.86), .217, "rope", 14)


def _tilt(v):
    # A single hollow sheet draped over five bent bows. The cloth sags
    # between supports and puckers towards the tie-downs at the lower seam.
    edge = [(1.348, 1.843), (1.329, 1.927), (1.317, 2.099), (1.303, 2.283),
            (1.289, 2.466), (1.249, 2.727), (1.202, 2.882), (1.104, 3.013),
            (.892, 3.123), (.625, 3.171), (.303, 3.207)]

    def outside(z, sag):
        def fold(side):
            for x, y in edge:
                pinch = sin(12 * z + y * 6 + side * .74) + .64 * sin(17 * z - y * 9 + side)
                crease = .031 * pinch * max(0, 2.87 - y)
                dx = sag * (crease - .05 * min(1., x))
                dy = sag * (.041 * sin(z * 6.4 - side) * max(0, 2.224 - y)
                            - .095 * max(0, y - 2.4))
                yield (side * (x + dx), y + dy, z)
        return list(fold(-1)) + [(0, 3.222 - sag * .078, z)] + list(fold(1))[::-1]

    arcs = []
    for start, end in zip(BOWS, BOWS[1:]):
        tension = .91 + .13 * cos(start * 5.44)
        for i in range(10):
            t = i / 10
            arcs.append(outside(start + t * (end - start), tension * sin(pi * t)))
    arcs.append(outside(BOWS[-1], 0))
    sections = [arc + [(x * .974, y - .035 * max(0, y - 2.1), z)
                       for x, y, z in reversed(arc)] for arc in arcs]
    _loft(v, "Waxed cotton tilt", sections, "canvas", smooth=True)
    _loft(v, "Front curtain", [outside(z, 0) for z in (-.057, -.023)], "canvas_dark")
    for z in BOWS:
        v.tube("Stitched bow seam", outside(z, 0), .024, "canvas_dark", 6)
    for side in (-1, 1):
        i = 0 if side < 0 else -1
        v.tube("Bound hem", [arc[i] for arc in arcs], .031, "canvas_dark", 6)
        for j in range(9):
            x, y, z = arcs[j * 5][i]
            v.ring("Brass eyelet", (x + side * .017, y + .055, z), .042, .012,
                   "brass", sides=8, segments=4)
            v.tube("Tie-down", [(x + side * .052, y + .056, z),
                                (side * 1.396, y - .043, z + .022),
                                (side * 1.342, 1.385, z + .071), (side * 1.239, 1.302, z + .071)],
                   .019, "rope", 6)
        v.tube("Corner piping", [(side * 1.137, 1.979, 3.45), (side * 1.056, 2.531, 3.45),
                                 (side * .904, 2.92, 3.45)], .047, "canvas_light")
        _loft(v, "Draped corner", [[(side * x, y, z) for x, y in [
            (1.137, 1.954), (1.056, 2.531), (.904, 2.92), (1.04, 3.01), (1.187, 2.885),
            (1.238, 2.708), (1.312, 1.954),
        ]] for z in (3.379, 3.44)], "canvas")
    _loft(v, "Rear canopy brow", [[(x, y, z) for x, y, _ in arcs[-1][7:-7]]
                                  for z in (3.39, 3.435)], "canvas_dark")
    v.rod("Rolled curtain", (-1.139, 2.943, 3.443), (1.139, 2.943, 3.443), .143, "canvas_light", 16)
    for x in (-.867, -.32, .32, .867):
        v.rod("Roll strap", (x - .036, 2.943, 3.443), (x + .036, 2.943, 3.443), .151, "leather")
        v.box("Strap buckle", (.095, .076, .042), (x, 2.885, 3.576), "brass", .011)


def build_truck():
    v = Vehicle("Hauler")
    _frame(v)
    _bonnet(v)
    _cab(v)
    _bed(v)
    _tilt(v)
    return v.finish()
