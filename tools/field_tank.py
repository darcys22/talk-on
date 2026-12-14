"""Decorative low-poly tracked vehicle for the valley's mid-century landscape."""

from math import atan2, cos, hypot, pi, sin, tau

from vehicle_art import Vehicle


def _loft(v, name, rows, colours, ends):
    """Join cross sections with a stripe of colour for each step in the profile."""
    n = len(rows[0])
    faces = [tuple(range(n - 1, -1, -1))]
    paint = [ends[0]]
    for row, colour in enumerate(colours):
        for i in range(n):
            a = row * n + i
            b = row * n + (i + 1) % n
            faces.append((a, b, b + n, a + n))
            paint.append(colour if isinstance(colour, str) else colour[i])
    faces.append(tuple(range((len(rows) - 1) * n, len(rows) * n)))
    v.mesh(name, [point for row in rows for point in row], faces, paint + [ends[1]])


def _belt(v, side):
    # Follow the rounded outline at constant spacing so the relief continues
    # through both ends of the silhouette, including the turns under the rims.
    half = 1.88
    tip = 2.65
    rise = .24
    slope = atan2(rise, tip - half)
    radius = .507
    diagonal = hypot(tip - half, rise)
    x = 1.44 * side
    length = 2 * (half + tip + diagonal + pi * radius)

    def outline(d):
        flip = d > length / 2
        d = length - d if flip else d
        if d < half:
            z, y, angle = d, .58, 0
        elif d < half + radius * slope:
            z, y, angle = half, .58, (d - half) / radius
        elif d < half + radius * slope + diagonal:
            along = d - half - radius * slope
            z, y, angle = half + along * cos(slope), .58 + along * sin(slope), slope
        elif d < half + diagonal + radius * pi:
            z, y, angle = tip, .58 + rise, (d - half - diagonal) / radius
        else:
            z, y, angle = length / 2 - d, .58 + rise, pi
        z += radius * sin(angle)
        y -= radius * cos(angle)
        return (-z, y, -angle) if flip else (z, y, angle)

    count = 72
    pitch = length / count
    vertices, faces = [], []
    for i in range(count):
        z, y, angle = outline((i - .5) * pitch)
        for dx, out in ((-.30, -.05), (.30, -.05), (.30, .023), (-.30, .023)):
            vertices.append((x + dx, y - out * cos(angle), z + out * sin(angle)))
        for j in range(4):
            a = 4 * i + j
            b = 4 * i + (j + 1) % 4
            faces.append((a, b, (b + 4) % (4 * count), (a + 4) % (4 * count)))
    v.mesh("Continuous recessed belt", vertices, faces, "black")

    for i in range(count):
        z, y, angle = outline(i * pitch)

        def on_pad(dx, out, along=0):
            return (x + side * dx,
                    y - out * cos(angle) + along * sin(angle),
                    z + out * sin(angle) + along * cos(angle))

        shade = ("iron", "tread", "tread", "mud", "iron", "tread", "iron")[i % 7]
        tilt = (-angle, 0, 0)
        v.box("Stamped shoe", (.667, .075, pitch * .91), on_pad(0, .016), shade, rotation=tilt)
        v.box("Abraded ridge", (.59, .032, .049), on_pad(0, .057, -.018),
              "dust" if i % 5 == 3 else "rim", rotation=tilt)
        v.box("Outer notch", (.095, .085, .11), on_pad(.306, .005, .038), "iron", rotation=tilt)
        v.rod("Rusty pin", on_pad(.345, .005, .038), on_pad(.369, .005, .038),
              .033, "mud" if i % 3 else "steel", 6)


def _wheel(v, side, y, z, end=False):
    def at(x, dy=0, dz=0):
        return (side * x, y + dy, z + dz)

    # A turned profile gives each wheel a dish, rolled rim and stepped hub.
    profile = [(1.18, .405), (1.218, .459), (1.63, .459), (1.665, .427),
               (1.665, .39), (1.68, .373), (1.68, .343), (1.628, .314),
               (1.615, .218), (1.699, .17), (1.699, .13), (1.73, .109)]
    shade = "sand" if end else "olive"
    rows = [[at(x, r * cos(i * tau / 20), r * sin(i * tau / 20))
             for i in range(20)] for x, r in profile]
    _loft(v, "Cast wheel dish", rows,
          ["iron", "tread" if end else "rubber", "mud", "rubber", "rim", "dust", "umber",
           "iron" if end else "olive", shade, "sage", "iron"], ("iron", shade))
    # A dark scallop and a bolt alternate around each hub.
    phase = .41 * sin(17.3 * z + side)
    for i in range(7):
        a = i * tau / 7 + phase
        r = .269
        v.rod("Stamped recess", at(1.61, r * cos(a), r * sin(a)),
              at(1.637, r * cos(a), r * sin(a)), .059 if end else .045, "black", 7)
        a += pi / 7
        r = .15
        v.rod("Hex head", at(1.69, r * cos(a), r * sin(a)),
              at(1.72, r * cos(a), r * sin(a)), .022, "rim", 6)
    v.rod("Hub cap", at(1.721), at(1.758), .078, "dust" if end else "olive", 10, .057)


def _chassis(v):
    def outline(y, w, front, back, cut):
        return [(-w + cut, y, front), (w - cut, y, front), (w, y, front + cut),
                (w, y, back - cut), (w - cut, y, back), (-w + cut, y, back),
                (-w, y, back - cut), (-w, y, front + cut)]

    _loft(v, "Lower casting", [outline(.33, .91, -2.4, 2.46, .21),
                                outline(.55, 1.09, -2.73, 2.68, .14),
                                outline(1.07, 1.115, -3.07, 3.02, .12),
                                outline(1.27, 1.115, -3.07, 3.02, .12)],
          ["mud", "iron", "umber"], ("black", "olive"))
    _loft(v, "Raked coachwork", [outline(1.15, 1.11, -3.12, 3.06, .20),
                                  outline(1.35, 1.18, -3.13, 3.07, .18),
                                  outline(1.49, 1.5, -2.87, 2.93, .22),
                                  outline(1.792, 1.30, -2.11, 2.65, .29),
                                  outline(1.82, 1.27, -2.07, 2.61, .27)],
          ["moss", "olive", ["olive", "sage", "moss", "olive", "green", "sand", "olive", "sage"],
           "sage"], ("iron", "olive"))
    for side in (-1, 1):
        _belt(v, side)
        for j in range(-2, 3):
            _wheel(v, side, .58, j * .94)
        for j in (-1, 1):
            _wheel(v, side, .82, j * 2.65, True)
        for j in range(4):
            z = -1.41 + j * .94
            v.rod("Upper shadow roller", (side * 1.09, 1.095, z), (side * 1.55, 1.095, z),
                  .176, "black", 12)
            v.rod("Roller centre", (side * 1.55, 1.095, z), (side * 1.59, 1.095, z),
                  .084, "iron", 10)
        _guard(v, side)


def _guard(v, side):
    # Folded sheet edges, staggered colours and curled undersides.
    x = side * 1.463
    v.box("Guard shelf", (.78, .083, 5.57), (x, 1.454, 0), "iron", .019)
    for i, colour in enumerate(("olive", "sand", "umber", "moss", "olive", "sage", "moss")):
        z = .79 * (i - 3)
        v.box("Rolled wing", (.79, .075, .774), (x, 1.501, z), colour, .012)
        v.box("Wing edge", (.069, .166, .761), (side * 1.84, 1.46, z), colour, .012)
        v.box("Lipped rim", (.033, .035, .76), (side * 1.874, 1.543, z), "dust")
        for d in (-.298, .298):
            v.rod("Round rivet", (side * 1.868, 1.449, z + d), (side * 1.89, 1.449, z + d),
                  .027, "steel", 7)
    for end in (-1, 1):
        v.box("Bent apron", (.802, .083, .38), (x, 1.43, end * 2.93),
              "olive", .015, (end * .378, 0, 0))
        v.box("Curved tip", (.804, .072, .28), (x, 1.288, end * 3.181),
              "moss", .01, (end * .823, 0, 0))
        v.box("Mudflap", (.744, .42, .055), (x, .99, end * 3.30),
              "rubber", .009, (-end * .13, 0, 0))
        v.box("Fastening strip", (.79, .092, .071), (x, 1.19, end * 3.28),
              "dust", .009)
        for dx in (-.29, -.18, .18, .29):
            v.rod("Apron studs", (x + dx, 1.19, end * 3.30),
                  (x + dx, 1.19, end * 3.33), .022, "iron", 6)


def _roof(v):
    # Soft-cornered, slightly asymmetric silhouette. Pigment changes wrap the
    # corners of the casting so that the break-up reads from every viewpoint.
    v.rod("Shoulder shadow", (0, 1.80, -.15), (0, 1.924, -.15), 1.13, "iron", 32)
    v.rod("Upper lip", (0, 1.914, -.15), (0, 1.965, -.15), 1.15, "rim", 32)

    def outline(y, w, nose, tail):
        half = [(.49, y, nose), (.75, y, nose + .102), (w - .09, y, -.99),
                (w, y, -.71), (w, y, .566), (w - .10, y, .80),
                (.655, y, tail - .068), (.45, y, tail)]
        return half + [(-x, y, z) for x, y, z in reversed(half)]

    _loft(v, "Faceted upper casting", [outline(1.922, 1.11, -1.53, 1.16),
                                       outline(2.035, 1.19, -1.625, 1.265),
                                       outline(2.625, 1.035, -1.45, 1.153),
                                       outline(2.704, .953, -1.35, 1.047),
                                       outline(2.73, .905, -1.312, .995)],
          ["olive", ["moss", "sand", "umber", "moss", "olive", "sage", "moss", "olive",
                     "sage", "umber", "sand", "olive", "moss", "sage", "olive", "moss"],
           "sage", "olive"], ("iron", "moss"))
    for side in (-1, 1):
        # Raised-paint broken lozenge. Project the border onto the sloping side.
        for direction in (-1, 1):
            path = [(.19, -.062), (0, -.32), (-.19, -.062),
                    (-.114, -.062), (0, -.206), (.114, -.062)]
            rows = [[(side * (1.19 - (.294 + h) * .155 / .59 + off),
                      2.329 + h, -.117 + dz * direction) for h, dz in path]
                    for off in (-.012, .018)]
            _loft(v, "Broken lozenge", rows, ["cream"], ("cream", "cream"))
        for z in (-.63, .442):
            v.tube("Rounded hand loop", [(side * 1.076, 2.44, z), (side * 1.185, 2.47, z),
                                         (side * 1.196, 2.575, z), (side * 1.03, 2.575, z)],
                   .021, "rim", 7)
        for z in (-.695, -.47, -.24, -.01, .22, .45):
            v.rod("Weathered join", (side * 1.154, 2.091, z),
                  (side * 1.197, 2.097, z), .023, "dust", 6)
        v.tube("Luggage rail", [(side * .97, 2.213, .862), (side * 1.15, 2.205, .905),
                                (side * 1.097, 2.208, 1.51), (side * .841, 2.208, 1.585),
                                (0, 2.208, 1.585)], .028, "iron", 7)
    # Retain the simple, solid silhouette of the original valley miniature.
    v.rod("Front casting", (0, 2.272, -1.38), (0, 2.272, -1.782), .365, "olive", 16, .284)
    v.rod("Long silhouette", (0, 2.272, -1.74), (0, 2.272, -5.372), .127, "moss", 12, .086)

    for x, z, r, high in ((.365, .159, .368, .155), (-.414, -.338, .316, .065)):
        v.rod("Roof collar", (x, 2.717, z), (x, 2.73 + high, z), r, "iron", 20)
        v.rod("Pressed lid", (x, 2.73 + high, z), (x, 2.79 + high, z), r + .033, "sage", 20, r)
        v.rod("Inset cover", (x, 2.79 + high, z), (x, 2.813 + high, z), r * .79, "moss", 20)
        v.tube("Cap handle", [(x + u, 2.807 + high + h, z) for u, h in
                              ((-.102, 0), (-.09, .059), (.09, .059), (.102, 0))], .017, "rim")
        for i in range(8):
            a = tau * i / 8
            v.rod("Rim stud", (x + .89 * r * cos(a), 2.785 + high, z + .89 * r * sin(a)),
                  (x + .89 * r * cos(a), 2.805 + high, z + .89 * r * sin(a)), .017, "steel", 6)
    v.rod("Aerial foot", (-.63, 2.716, .52), (-.63, 2.862, .52), .065, "iron", 10)
    v.tube("Whip aerial", [(-.63, 2.843, .52), (-.654, 3.57, .595),
                           (-.71, 4.264, .729)], .014, "iron", 6)
    for x in (-.586, .586):
        v.box("Upper seam", (.445, .024, .104), (x, 2.734, -.925), "iron", .007)
        for end in (-1, 1):
            v.rod("Upper panel rivet", (x + end * .17, 2.74, -.925),
                  (x + end * .17, 2.761, -.925), .024, "rim", 6)
    v.box("Folded oilcloth", (.419, .155, .375), (.469, 2.795, -.641), "canvas_dark", .065)
    for x in (.375, .59):
        v.box("Oilcloth strap", (.044, .026, .309), (x, 2.872, -.641), "leather")
        for end in (-1, 1):
            v.box("Folded strap", (.044, .137, .039), (x, 2.793, -.641 + end * .161),
                  "leather", .006, (end * .296, 0, 0))


def _bedroll(v):
    # One gathered roll folded across the back rail, cinched at two points.
    # The colour and light/shadow bands stay visible at field scale.
    y, z = 2.338, 1.383
    rings, colours = [], []
    sections = [(-.948, .149), (-.907, .21), (-.714, .208), (-.65, .179), (-.559, .179),
                (-.483, .217), (-.26, .211), (.018, .231), (.342, .212), (.545, .216),
                (.615, .18), (.704, .18), (.786, .217), (.906, .204), (.958, .136)]
    for index, (x, radius) in enumerate(sections):
        ring = []
        for i in range(18):
            a = tau * i / 18
            r = radius * (1 + .052 * sin(5 * a + x) + .019 * cos(8 * a + 3 * x))
            ring.append((x, y + r * cos(a) + .029 * x, z + r * sin(a) + .03 * cos(6 * x)))
        rings.append(ring)
        if index:
            colours.append("leather" if index in (4, 11) else "canvas_dark" if index in (1, 14) else "canvas")
    _loft(v, "Gathered canvas roll", rings, colours, ("canvas_dark", "canvas"))
    for x in (-.607, .659):
        v.box("Roll buckle", (.101, .089, .035), (x, y + .029 * x, z + .165), "brass", .007)
        v.box("Leather clasp", (.061, .047, .021), (x, y + .029 * x, z + .186), "leather")
    for side in (-1, 1):
        v.tube("Rolled textile seam",
               [(side * (.952 if side < 0 else .962), y + .028 * side + (.014 + .003 * i) * cos(i * .4),
                 z + .027 + (.014 + .003 * i) * sin(i * .4)) for i in range(35)],
               .009, "canvas_light", 5)
    v.box("Rear basket", (1.99, .075, .489), (0, 2.088, 1.339), "olive", .018)
    for x in (-.898, -.513, .513, .898):
        v.tube("Cradle tie", [(x, 2.20, 1.577), (x, 2.062, 1.577), (x, 1.966, .97)],
               .027, "iron", 6)


def _luggage(v):
    for side in (-1, 1):
        for i, z in enumerate((-1.799, 1.468, 2.257)):
            x = 1.59 * side
            colour = ("moss", "sand", "olive")[(i + side) % 3]
            v.box("Tin locker", (.426, .343, .719), (x, 1.708, z), colour, .034)
            v.box("Dark seal", (.447, .03, .731), (x, 1.839, z), "iron", .01)
            v.box("Box lid", (.457, .055, .744), (x, 1.884, z), "sage", .012)
            for d in (-.236, .236):
                v.box("Tin clasp", (.044, .114, .067), (side * 1.81, 1.828, z + d), "rim", .006)
                v.box("Draw latch", (.03, .049, .043), (side * 1.838, 1.819, z + d), "iron")
            v.tube("Pull", [(x, 1.901, z - .08), (x, 1.946, z - .06),
                            (x, 1.946, z + .06), (x, 1.901, z + .08)], .015, "iron", 6)

    # A fruitwood slat box on one wing and an old pair of soft panniers on the other.
    v.box("Wood chest interior", (.359, .303, .876), (-1.608, 1.695, .519), "wood_dark", .008)
    for i in range(3):
        v.box("Slats", (.083, .089, .889), (-1.782, 1.596 + i * .098, .519), "wood", .008)
    v.box("Chest lid", (.441, .064, .903), (-1.613, 1.873, .519), "wood", .008)
    for z in (.176, .862):
        v.box("Wood bracing", (.044, .382, .071), (-1.83, 1.723, z), "umber")
        v.box("Chest band", (.444, .028, .071), (-1.62, 1.913, z), "umber")
        for y in (1.583, 1.838):
            v.rod("Nail", (-1.84, y, z), (-1.869, y, z), .018, "rim", 6)
    for z, cloth in ((.172, "canvas_dark"), (.695, "canvas")):
        v.box("Webbing bag", (.41, .395, .481), (1.606, 1.727, z), cloth, .079)
        v.box("Satchel flap", (.107, .202, .457), (1.793, 1.82, z), "canvas_light", .049)
        for d in (-.111, .111):
            v.box("Strap", (.041, .246, .042), (1.841, 1.77, z + d), "leather", .01)
            v.box("Small buckle", (.032, .053, .082), (1.87, 1.713, z + d), "brass")
    for side in (-1, 1):
        v.tube("Guard rail", [(side * 1.769, 1.529, -1.34), (side * 1.805, 1.718, -1.231),
                              (side * 1.805, 1.718, -.211), (side * 1.769, 1.529, -.137)], .024, "iron", 7)
        for z in (-1.244, -.943, -.642, -.341):
            v.box("Recessed grip", (.243, .034, .207), (side * 1.668, 1.541, z), "dust", .006)


def _ends(v):
    # Shadow reveals, grille slats, dropped cable and inset lamp beads.
    v.box("Recess behind grille", (1.76, .27, .069), (0, 1.395, 3.053), "black", .023)
    for i in range(16):
        v.box("Grille bar", (.044, .256, .041), ((i - 7.5) * .106, 1.393, 3.092), "sage")
    for y in (1.251, 1.536):
        v.box("Grille frame", (1.834, .046, .077), (0, y, 3.061), "olive", .008)
    for side in (-1, 1):
        x = side * .497
        v.box("Louvre panel", (.897, .045, .829), (x, 1.827, 2.053), "iron", .012)
        for j in range(9):
            v.box("Sunlit slat", (.843, .032, .058), (x, 1.868, 1.703 + .087 * j),
                  "olive", .007, (.26, 0, 0))
        x = side * 1.142
        v.box("Rear light backing", (.266, .215, .18), (x, 1.402, 2.936), "iron", .039)
        v.rod("Tail lens bezel", (x, 1.404, 3.015), (x, 1.404, 3.055), .094, "rim", 12)
        v.rod("Red lens", (x, 1.404, 3.049), (x, 1.404, 3.096), .074, "red", 12, .06)
        x = side * 1.46
        v.box("Light bracket", (.238, .185, .198), (x, 1.576, -2.595), "iron", .023)
        v.rod("Headlight pod", (x, 1.762, -2.441), (x, 1.762, -2.768), .181, "olive", 16)
        v.rod("Light bezel", (x, 1.762, -2.744), (x, 1.762, -2.801), .183, "iron", 16, .163)
        v.rod("Old lamp", (x, 1.762, -2.795), (x, 1.762, -2.821), .135, "lamp", 16, .119)
        v.tube("Bent light cage",
               [(x + u, 1.762 + h, -2.685) for u, h in
                ((-.229, -.24), (-.229, .154), (-.17, .224), (.17, .224), (.229, .154), (.229, -.24))],
               .023, "rim", 6)
        for end in (-1, 1):
            v.box("Cable mount", (.234, .167, .138), (side * .817, 1.055, end * 3.029), "olive", .029)
            v.ring("Drop loop", (side * .817, .978, end * 3.124), .091, .024, "dust",
                   axis="z", sides=12, segments=5)
    for end in (-1, 1):
        v.tube("Draped cable", [(x, .918 - .206 * (1 - (x / .817) ** 2), end * 3.118)
                                for x in (.817 * (i / 8 - 1) for i in range(17))], .033, "steel")
    for x in (-.692, .692):
        v.box("Nose seam", (.638, .047, .687), (x, 1.658, -2.468), "moss", .019, (-.377, 0, 0))
        for dx in (-.185, .185):
            v.rod("Hinge", (x + dx - .09, 1.789, -2.158),
                  (x + dx + .09, 1.789, -2.158), .039, "iron", 10)
        for dx in (-.253, .253):
            for dz in (-.235, .02, .212):
                h = 1.676 + .397 * dz
                v.rod("Flush stud", (x + dx, h, -2.468 + dz),
                      (x + dx, h + .025, -2.478 + dz), .023, "rim", 6)
        v.tube("Cast pull", [(x + u, 1.679 + h, -2.485) for u, h in
                             ((-.108, 0), (-.097, .076), (.097, .076), (.108, 0))], .024, "rim", 7)
    v.box("Front panel seam", (1.989, .048, .036), (0, 1.33, -3.133), "iron")
    for i in range(12):
        x = (i - 5.5) * .164
        v.rod("Front stud", (x, 1.33, -3.145), (x, 1.33, -3.172), .024, "dust", 6)
    v.box("Front plate", (.456, .191, .037), (-.362, 1.19, -3.137), "iron", .009)
    for i, width in enumerate((.109, .061, .027)):
        v.box("Paint dash", (width, .112, .019), (-.509 + i * .133, 1.193, -3.162), "cream")


def build_tank():
    v = Vehicle("Crawler")
    _chassis(v)
    _roof(v)
    _bedroll(v)
    _luggage(v)
    _ends(v)
    return v.finish()
