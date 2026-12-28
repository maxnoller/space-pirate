"""Warden: 38 m patrol corvette. A dark core hull wearing separate armour plates, three twin turrets, an armoured bridge
and two outboard engine nacelles."""

import math

from mathutils import Matrix, Vector

from .kit import (BLACK, DARK, GREY, METAL, MB, MIRROR, PAINT, STEEL, Row, col, col_box, col_hull, marker, rx, ry)
from .ship_parts import (crew_cab, dish, equipment, floodlight, handrail, nav_light, nozzle, radiator, rcs, vent_block, whip)

SLATE = col(0.34, 0.39, 0.45)
SLATE2 = col(0.27, 0.31, 0.37)
PALE = col(0.62, 0.65, 0.67)
AMBER = col(0.80, 0.47, 0.10)
CORE = col(0.20, 0.21, 0.23)

# y, half widths (top, waist, bottom), heights (top, waist upper, waist lower, bottom)
HULL = [(19.0, 0.55, 1.25, 0.50, 0.10, -0.40, -0.85, -1.25),
        (10.0, 1.75, 3.70, 1.45, 1.45, 0.15, -0.90, -2.10),
        (0.0, 2.60, 5.20, 2.20, 2.30, 0.50, -1.10, -2.70),
        (-9.0, 2.80, 5.00, 2.40, 2.50, 0.70, -1.10, -2.70),
        (-14.6, 2.30, 3.90, 2.00, 2.00, 0.60, -0.90, -2.10)]


def section(y):
    """Eight points, counted from the starboard deck edge downwards."""
    for a, b in zip(HULL, HULL[1:]):
        if b[0] <= y <= a[0]:
            k = (y - a[0]) / (b[0] - a[0])
            wt, wm, wb, zt, zu, zl, zb = (p + (q - p) * k for p, q in zip(a[1:], b[1:]))
            return [Vector(p) for p in ((wt, y, zt), (wm, y, zu), (wm, y, zl), (wb, y, zb), (-wb, y, zb), (-wm, y, zl), (-wm, y, zu), (-wt, y, zt))]
    raise ValueError(y)


def plate(m, side, y0, y1, u0=0.0, u1=1.0, t=0.22, tint=SLATE, gap=0.06, skew=0.0, mat=PAINT):
    """Armour slab floating on facet `side` (0 = shoulder, 1 = belt, 2 = bilge, 7 = deck, 3 = keel); y0 > y1."""
    def at(y, u):
        s = section(y)
        return s[side].lerp(s[(side + 1) % 8], u)
    c = [at(y0 - skew * u0, u0), at(y0 - skew * u1, u1), at(y1 - skew * u1, u1), at(y1 - skew * u0, u0)]
    mid = sum(c, Vector()) / 4
    n = (c[1] - c[0]).cross(c[3] - c[0]).normalized()
    if n.dot(mid - Vector((0, mid.y, -0.2))) < 0:
        n = -n
    low = [p + (mid - p).normalized() * gap - n * 0.05 for p in c]
    up = [p + (mid - p).normalized() * (gap + t * 0.35) + n * t for p in c]
    m.solid(low + up, [(3, 2, 1, 0), (4, 5, 6, 7), (0, 1, 5, 4), (1, 2, 6, 5), (2, 3, 7, 6), (3, 0, 4, 7)], 0.045, mat, tint)
    return mid + n * t, n


def hull(m):
    m.loft([section(y) for y in (19.0, 10.0, 0.0, -9.0, -14.6)], METAL, CORE, 0.0)
    for s in (1, -1):
        with m.at((0, 0, 0), None if s > 0 else MIRROR):
            # shoulder: long raked plates; the amber band marks the patrol
            for y0, y1, tint in ((18.9, 14.4, SLATE), (14.3, 10.0, SLATE), (9.9, 8.5, AMBER), (8.4, 3.4, SLATE), (3.3, -1.6, SLATE2), (-1.7, -8.9, SLATE)):
                plate(m, 0, y0, y1, 0.02, 0.98, 0.24, tint)
            plate(m, 0, -9.1, -14.4, 0.05, 0.95, 0.20, SLATE2)
            for y0, y1, tint in ((18.8, 11.5, PALE), (11.4, 5.0, PALE), (4.9, -2.4, SLATE2)):
                plate(m, 1, y0, y1, 0.04, 0.96, 0.30, tint)
            for y0, y1, tint in ((18.6, 12.8, SLATE2), (12.7, 7.0, SLATE), (6.9, 0.2, SLATE2), (-3.6, -8.9, SLATE)):
                plate(m, 2, y0, y1, 0.03, 0.97, 0.20, tint)
            # open bay in the bilge between two plates: pipes and boxes
            a, b = section(-1.7)[2], section(-1.7)[3]
            equipment(m, a.lerp(b, 0.5), (3.2, 2.6, 0.5), (1.6, 0, -3.0), 21, GREY, 5)
            # deck edge strips
            for y0, y1 in ((18.0, 11.2), (6.0, 2.0)):
                p0, p1 = section(y0)[0], section(y1)[0]
                m.beam(p0 + Vector((-0.05, 0, 0.10)), p1 + Vector((-0.05, 0, 0.10)), 0.16, 0.12, tint=STEEL, caps=True)
    for y0, y1, tint in ((18.8, 15.0, SLATE2), (14.9, 11.9, SLATE), (6.3, 5.4, AMBER), (0.0, -1.5, SLATE), (-9.4, -12.0, SLATE), (-12.1, -14.3, SLATE2)):
        plate(m, 7, y0, y1, 0.04, 0.96, 0.16, tint)
    for y0, y1, tint in ((18.4, 11.0, SLATE2), (10.9, 7.2, SLATE), (0.6, -5.0, SLATE), (-5.1, -8.9, SLATE2), (-9.1, -14.2, SLATE)):
        plate(m, 3, y0, y1, 0.03, 0.97, 0.18, tint)
    # prow: ram block, sensor slot, two lamps
    m.box((0, 19.15, -0.56), (1.9, 0.7, 0.72), 0.12, METAL, DARK, top=(0.8, 0.9))
    m.quad((0.62, 19.52, -0.60), (-0.62, 19.52, -0.60), (-0.62, 19.52, -0.48), (0.62, 19.52, -0.48), row=Row("dash", 0.12))
    for s in (-1, 1):
        floodlight(m, (s * 0.98, 19.1, -0.95), (s * 0.1, 1, -0.1), 0.3)
    # missile cells on the foredeck
    with m.at((0, 13.4, section(13.4)[0].z + 0.16), rx(math.degrees(math.atan2(-1.35, 9)))):
        m.box((0, 0, 0.06), (1.9, 2.5, 0.16), 0.03, METAL, DARK)
        for i in range(2):
            for k in range(3):
                x, y = (i - 0.5) * 0.86, (k - 1) * 0.78
                m.box((x, y, 0.17), (0.72, 0.64, 0.12), 0.03, PAINT, PALE)
                m.box((x, y - 0.33, 0.19), (0.4, 0.06, 0.12), 0.01, METAL, STEEL)
    for s in (-1, 1):       # hull number on the shoulders
        p0, p1 = section(5.9)[0 if s > 0 else 7], section(5.9)[1 if s > 0 else 6]
        c = p0.lerp(p1, 0.52)
        down = (p1 - p0).normalized()
        fore = (section(4.9)[0 if s > 0 else 7].lerp(section(4.9)[1 if s > 0 else 6], 0.52) - c).normalized() * -1
        n = fore.cross(down) if s > 0 else down.cross(fore)
        n = n if n.z > 0 else -n
        m.text("W-17", c + n * 0.31, -fore if s < 0 else fore, -down, 1.25, PALE)


def bridge(m, glass):
    z = 2.35
    # stepped armoured citadel
    m.prism([(-0.9, z), (-0.9, z + 0.5), (-2.0, z + 1.35), (-8.4, z + 1.35), (-9.2, z + 0.5), (-9.2, z)], -2.55, 2.55, "X", 0.10, PAINT, SLATE)
    m.box((0, -5.2, z + 1.42), (4.2, 5.8, 0.16), 0.04, METAL, DARK)
    with m.at((0, -4.1, z + 1.50)):
        eye = crew_cab(m, glass, 3.0, 3.6, 2.05, SLATE, DARK, 2, roof_tint=SLATE2)
        m.box((0, -0.55, 2.24), (3.35, 2.9, 0.24), 0.08, PAINT, SLATE2, top=(0.92, 0.9))            # roof armour
        m.prism([(0.72, 2.12), (0.72, 2.34), (1.45, 2.22), (1.45, 2.14)], -1.55, 1.55, "X", 0.03, PAINT, AMBER)
        for s in (-1, 1):
            m.box((s * 1.62, -0.1, 0.42), (0.26, 3.5, 0.92), 0.06, PAINT, SLATE2)                  # cheek armour
            m.box((s * 1.60, -1.25, 1.45), (0.22, 1.1, 1.2), 0.05, PAINT, SLATE2)
    marker("Cockpit_Eye", eye, (0, 1, 0), {"forward": "-Z (Godot)"})
    m.box((0, -7.4, z + 2.35), (2.9, 2.6, 2.0), 0.14, PAINT, SLATE2, top=(0.84, 0.8))
    for s in (-1, 1):
        m.quad(*[(s * 1.47, -7.4 + s * a, z + 1.8 + b) for a, b in ((-0.9, 0), (0.9, 0), (0.9, 0.26), (-0.9, 0.26))], row=Row("win_warm", 0.26))
        vent_block(m, (s * 2.56, -5.4, z + 0.62), (3.6, 0.8, 0.22), (s, 0, 0), 4)
        # flat phased-array panels on the mast base
        m.box((s * 1.36, -7.4, z + 2.75), (0.14, 1.3, 0.85), 0.04, METAL, PALE, ry(s * 7))
        whip(m, (s * 1.1, -8.4, z + 3.3), (s * 0.18, -0.3, 1), 2.6)
        handrail(m, [(s * 2.05, -2.1, z + 1.45), (s * 2.05, -5.0, z + 1.45), (s * 2.05, -8.0, z + 1.45)], (0, 0, 1), 0.8, 0.03)
    # mast
    m.prism([(-7.0, z + 3.3), (-8.1, z + 3.3), (-8.3, z + 5.0), (-7.75, z + 5.0)], -0.28, 0.28, "X", 0.05, PAINT, SLATE)
    m.beam((-1.5, -8.0, z + 4.6), (1.5, -8.0, z + 4.6), 0.14, 0.12, tint=STEEL, caps=True)
    for s in (-1, 1):
        m.box((s * 1.45, -8.0, z + 4.72), (0.34, 0.34, 0.34), 0.06, METAL, DARK)
        m.cyl((s * 0.85, -8.0, z + 4.6), (s * 0.85, -8.0, z + 5.2), 0.05, n=6)
    m.sphere((0, -8.02, z + 5.28), 0.42, 16, 8, mat=PAINT, tint=PALE)
    dish(m, (0, -7.05, z + 4.05), (0, 0.95, 0.25), 0.62, PALE)
    nav_light(m, (0, -8.02, z + 5.70), (0, 0, 1), "white", None, 0.12)


def turret(i, origin, flip, first):
    """Twin mount. Turret_<i> yaws about its local up axis, Barrel_<i> pitches about its local X axis at the trunnion."""
    q = ry(180) if flip else None
    t = MB("Turret_%d" % i, origin, None, q.to_3x3() if flip else None, props={"yaw_axis": "local +Y (Godot)"})
    t.cyl((0, 0, -0.3), (0, 0, 0.22), 1.32, n=24, tint=DARK)
    t.lathe([(0.10, 1.20), (0.30, 1.42), (0.42, 1.42), (0.42, 0)], 24, axis=(0, 0, 1), mat=METAL, tint=STEEL, plain=True)
    side = [(1.55, 0.44), (1.75, 0.70), (0.75, 1.42), (-1.35, 1.42), (-1.85, 1.05), (-1.70, 0.44)]
    for s in (-1, 1):
        t.prism(side, s * 0.86 - 0.42, s * 0.86 + 0.42, "X", 0.07, PAINT, SLATE)
        t.box((s * 1.34, -0.45, 0.92), (0.18, 1.7, 0.72), 0.05, PAINT, SLATE2)
        t.stripes((s * 1.43, -0.45, 0.92), (0, s, 0), (0, 0, 1), 0.7, 0.5, 2, AMBER, off=0.01)
    t.prism([(0.15, 0.44), (0.15, 1.30), (-1.45, 1.30), (-1.65, 0.44)], -0.46, 0.46, "X", 0.04, PAINT, SLATE2)
    t.box((0, -1.05, 1.52), (0.9, 0.7, 0.22), 0.05, METAL, DARK)
    t.lathe([(0, 0), (0, 0.17), (0.32, 0.19), (0.32, 0.13), (0.24, 0)], 12, (0.62, 0.05, 1.56), mat=METAL, tint=DARK, plain=True)      # sight
    b = MB("Barrel_%d" % i, (0, 0.55, 0.92), "Turret_%d" % i, props={"pitch_axis": "local +X (Godot)"})
    b.cyl((-0.44, 0, 0), (0.44, 0, 0), 0.34, n=14, tint=GREY)
    b.box((0, 0.35, 0), (0.86, 0.9, 0.56), 0.08, METAL, DARK, top=(0.95, 0.9))
    full = Matrix.Translation(Vector(origin)) @ (q if flip else Matrix.Identity(4))
    for k, s in enumerate((-1, 1)):
        x = s * 0.24
        b.lathe([(0.6, 0.19), (1.5, 0.17), (1.55, 0.125), (3.3, 0.105), (3.3, 0.17), (3.95, 0.17), (3.95, 0.075), (3.6, 0.0)], 12, (x, 0, 0),
                mat=METAL, tint=STEEL, segs=[(METAL, DARK), None, None, (METAL, GREY), (METAL, GREY), None, (METAL, BLACK)], plain=True)
        n = first + k
        marker("Gun_Muzzle" + ("" if n == 1 else "_%d" % n), full @ Vector((x, 4.5, 0.92)), (0, 1, 0), {"points": "forward", "turret": i}, "Barrel_%d" % i)


def barbette(m, y, top, z, r=1.75):
    s = 1 if top else -1
    m.lathe([(-0.6, r + 0.25), (0.0, r), (0.0, 0)], 24, (0, y, z), (0, 0, s), PAINT, SLATE2)
    for i in range(12):
        a = math.tau * (i + 0.5) / 12
        m.box((math.cos(a) * (r - 0.12), y + math.sin(a) * (r - 0.12), z + s * 0.02), (0.12, 0.12, 0.06), 0, METAL, STEEL)


def nacelle(m):
    """Starboard nacelle in local coordinates; mirrored for port."""
    c = Vector((7.15, 0, -0.25))
    def ring(y, w, h, k=0.42, dz=0.0):
        a, b = w / 2, h / 2
        return [c + Vector(p) for p in ((a * k, y, b + dz), (a, y, b * k + dz), (a, y, -b * k + dz), (a * k, y, -b + dz), (-a * k, y, -b + dz),
                                        (-a, y, -b * k + dz), (-a, y, b * k + dz), (-a * k, y, b + dz))]
    m.loft([ring(-2.2, 1.5, 1.6), ring(-3.4, 2.5, 2.7), ring(-7.2, 2.9, 3.2), ring(-13.6, 2.9, 3.2), ring(-15.4, 2.35, 2.5)], PAINT, SLATE, 0.10)
    m.loft([ring(-15.3, 2.2, 2.35), ring(-16.4, 2.2, 2.35)], METAL, DARK, 0.05)
    m.loft([ring(-9.0, 3.06, 3.36), ring(-10.0, 3.06, 3.36)], PAINT, AMBER, 0.05)
    m.loft([ring(-10.15, 3.10, 3.40), ring(-10.75, 3.10, 3.40)], METAL, DARK, 0.05)
    m.lathe([(0, 0), (0, 0.42), (0.5, 0.62), (0.5, 0.50), (0.15, 0)], 16, c + Vector((0, -2.35, 0)), mat=METAL, tint=DARK, segs=[None, None, (METAL, STEEL), (METAL, BLACK)], plain=True)
    # pylon: two armoured arms with structure and pipes between
    for y0, y1 in ((-4.6, -7.2), (-10.6, -13.2)):
        m.prism([(3.6, -0.95), (3.6, 0.65), (6.2, 0.45), (6.2, -0.85)], y1, y0, "Y", 0.10, PAINT, SLATE2)
    m.box((5.2, -8.9, -0.2), (2.4, 3.4, 0.55), 0.06, METAL, CORE)
    for i in range(3):
        m.tube([(4.6, -8.0 - i * 0.7, 0.35), (5.4, -8.0 - i * 0.7, 0.62), (6.2, -8.0 - i * 0.7, 0.35)], 0.11, 7, tint=STEEL if i % 2 else GREY)
    # outer armour
    for y0, y1 in ((-4.6, -8.7), (-11.0, -13.5)):
        m.box((c.x + 1.52, (y0 + y1) / 2, c.z), (0.26, y0 - y1, 1.35), 0.07, PAINT, PALE)
    vent_block(m, (c.x, -12.2, c.z + 1.62), (1.0, 2.0, 0.22), (0, 0, 1), 7)
    vent_block(m, (c.x, -6.6, c.z - 1.62), (1.0, 2.4, 0.22), (0, 0, -1), 8)
    # canted fins, the lower one shorter
    for (z0, dz, h, ch) in ((1.45, 1.0, 3.5, 3.6), (-1.45, -1.0, 2.1, 2.9)):
        out = Vector((0.42, 0, dz)).normalized()
        q = Matrix((Vector((0, 1, 0)), out, Vector((0, 1, 0)).cross(out))).transposed()
        with m.at(c + Vector((0.25, -13.0, z0)), q):
            m.prism([(-ch * 0.55, 0), (ch * 0.45, 0), (-ch * 0.12, h), (-ch * 0.62, h)], -0.12, 0.12, "Z", 0.04, PAINT, SLATE2, inset=(1, 1))
            m.prism([(-ch * 0.62, h), (-ch * 0.12, h), (-ch * 0.20, h + 0.28), (-ch * 0.62, h + 0.28)], -0.14, 0.14, "Z", 0.03, PAINT, AMBER)
            m.box((-ch * 0.62, h * 0.45, 0), (0.24, h * 0.7, 0.34), 0.03, METAL, DARK)


def engine(m):
    m.box((0, -15.0, -0.05), (6.4, 1.5, 3.5), 0.20, METAL, DARK, None)
    m.box((0, -15.6, -0.05), (5.2, 0.9, 2.9), 0.16, METAL, GREY)
    nozzle(m, (0, -18.0, 0.0), 1.35, 2.3, "Thruster_Main", 24)
    for s in (-1, 1):
        d = "R" if s > 0 else "L"
        with m.at((0, 0, 0), None if s > 0 else MIRROR):
            nacelle(m)
            nozzle(m, (2.05, -17.0, 0.0), 0.62, 1.2, None, 14)
            radiator(m, (1.75, -11.4, 2.45), (0.55, -0.2, 1), (0, 1, 0), 3.4, 2.1, PALE, 5, 0.10)
        nozzle(m, (s * 7.15, -18.2, -0.25), 1.05, 1.95, "Thruster_" + d, 20)
        rcs(m, (s * 8.85, -11.9, 0.55), (s, 0, 0), "RCS_Tail_" + d, 0.5)
        rcs(m, (s * 8.72, -3.9, -0.25), (s, 0, 0), "RCS_Tail_" + d + "2", 0.45)
        e = section(12.2)[1 if s > 0 else 6]
        rcs(m, (e.x + s * 0.30, 12.2, -0.36), (s, 0, 0), "RCS_Nose_" + d, 0.5)
        o = Vector((s * 0.42, 0, 1.0)).normalized()
        nav_light(m, Vector((s * 7.40, -13.0 - 3.6 * 0.4, 1.2)) + o * 3.78, (s * 0.4, 0, 1), "green" if s > 0 else "red", "NavLight_" + d, 0.13)
        floodlight(m, (s * 2.3, -1.2, 3.1), (s * 0.15, 1, -0.3), 0.32)
    rcs(m, (0, -10.6, 2.65), (0, 0, 1), "RCS_Tail_U", 0.55)
    rcs(m, (0, -14.8, -1.95), (0, 0, -1), "RCS_Tail_D", 0.55)
    rcs(m, (0, 15.9, 0.72), (0, 0, 1), "RCS_Nose_U", 0.42)
    rcs(m, (0, 15.9, -1.72), (0, 0, -1), "RCS_Nose_D", 0.42)
    nav_light(m, (0, -14.8, 1.75), (0, 0, 1), "white", "NavLight_Tail", 0.16)


def build():
    m = MB("Hull")
    glass = MB("Canopy")
    hull(m)
    bridge(m, glass)
    engine(m)
    barbette(m, 9.0, True, 1.85)
    barbette(m, 2.4, True, 3.05, 1.8)
    m.cyl((0, 2.4, 1.9), (0, 2.4, 2.5), 2.05, n=24, mat=PAINT, tint=SLATE, ch=0.06)
    barbette(m, 3.9, False, -2.75)
    turret(1, (0, 9.0, 1.90), False, 1)
    turret(2, (0, 2.4, 3.10), False, 3)
    turret(3, (0, 3.9, -2.80), True, 5)
    col_hull("Col_Fore", section(19.0) + section(9.0) + [Vector((x, 19.5, z)) for x in (-0.8, 0.8) for z in (-0.9, -0.2)])
    col_hull("Col_Mid", section(9.0) + section(-3.0))
    col_hull("Col_Aft", section(-3.0) + section(-14.6))
    col_box("Col_Citadel", (0, -5.05, 3.05), (5.1, 8.3, 1.5))
    col_box("Col_Bridge", (0, -5.5, 4.9), (3.4, 6.2, 2.4))
    col_box("Col_Nozzle", (0, -16.3, 0), (5.4, 3.4, 2.8))
    for s, n in ((-1, "L"), (1, "R")):
        col_box("Col_Nacelle_" + n, (s * 7.15, -10.2, -0.25), (3.2, 16.0, 3.3))
        col_box("Col_Pylon_" + n, (s * 4.9, -8.9, -0.15), (2.8, 8.6, 1.5))
    col_box("Col_Guns_1", (0, 9.0, 2.6), (2.9, 3.7, 1.7))
    col_box("Col_Guns_2", (0, 2.4, 3.6), (3.0, 3.7, 2.0))
    col_box("Col_Guns_3", (0, 3.9, -3.5), (2.9, 3.7, 1.7))


META = {"ao": 2.4, "budget": 40000}
