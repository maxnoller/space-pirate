"""Jackal: 11 m pirate fighter. A freighter engine with a truck cab welded on, and two forward "jaw" prongs that carry
the guns. Nothing on the left matches the right."""

import math
import random

from mathutils import Matrix, Vector

from .kit import (BLACK, DARK, GREY, METAL, MB, MIRROR, PAINT, STEEL, WHITE, col, col_box, col_hull, marker, rx, ry, rz)
from .ship_parts import (bent_pipe, crew_cab, equipment, floodlight, nav_light, nozzle, radiator, rcs, vent_block, whip)

PRIMER = col(0.33, 0.205, 0.165)
SOOT = col(0.19, 0.18, 0.18)
RED = col(0.41, 0.095, 0.08)
OCHRE = col(0.54, 0.38, 0.18)
GREEN = col(0.24, 0.33, 0.27)
BONE = col(0.74, 0.71, 0.62)
EZ = 0.22            # engine axis height


def patch(m, c, s, normal, tint, roll=0.0, bolts=True):
    """Scrap plate bolted over the hull, slightly crooked."""
    q = Vector(normal).normalized().to_track_quat("Z", "Y").to_matrix() @ Matrix.Rotation(math.radians(roll), 3, "Z")
    with m.at(c, q):
        m.box((0, 0, 0.012), (s[0], s[1], 0.035), 0.008, PAINT, tint)
        if bolts:
            for x in (-1, 1):
                for y in (-1, 1):
                    m.box((x * (s[0] / 2 - 0.05), y * (s[1] / 2 - 0.05), 0.035), (0.035, 0.035, 0.02), 0, METAL, GREY)


def weld_strap(m, a, b, w=0.07, tint=STEEL):
    m.beam(a, b, w, 0.03, tint=tint, caps=True)


def body(m, glass):
    keel = [(3.55, -0.30), (3.25, 0.02), (2.2, 0.10), (-2.3, 0.18), (-2.6, -0.2), (-2.2, -0.80), (1.0, -0.92), (3.1, -0.66)]
    m.prism(keel, -0.72, 0.72, "X", 0.07, PAINT, PRIMER)
    # blunt nose: salvaged bumper, grille and lamps
    m.box((0, 3.48, -0.34), (1.55, 0.22, 0.42), 0.05, METAL, DARK)
    vent_block(m, (0, 3.56, -0.34), (0.8, 0.30, 0.12), (0, 1, 0), 4)
    floodlight(m, (0.60, 3.58, -0.30), (0.05, 1, -0.05), 0.24)
    m.box((-0.60, 3.60, -0.30), (0.20, 0.06, 0.20), 0.03, METAL, BLACK)       # broken lamp
    m.beam((-0.95, 3.66, -0.52), (0.95, 3.66, -0.52), 0.09, tint=STEEL, caps=True)
    for x in (-0.5, 0.5):
        m.beam((x, 3.66, -0.52), (x, 3.3, -0.56), 0.07, caps=True)
    # cab: a shuttle's crew cab at 70 percent scale
    with m.at((0, 0.72, 0.13), None, (0.70, 0.70, 0.70)):
        eye = crew_cab(m, glass, 1.95, 3.5, 2.05, PRIMER, DARK, 1, roof_tint=SOOT)
    marker("Cockpit_Eye", eye, (0, 1, 0), {"forward": "-Z (Godot)"})
    # weld-on cage over the windows
    for s in (-1, 1):
        m.tube([(s * 0.71, 2.00, 0.74), (s * 0.71, 1.98, 0.84), (s * 0.71, 1.33, 1.66), (s * 0.71, -0.42, 1.68), (s * 0.71, -0.55, 1.50)], 0.028, 6, tint=STEEL)
        m.tube([(s * 0.72, 1.28, 0.70), (s * 0.72, 1.30, 1.66)], 0.022, 5, tint=STEEL)
    m.tube([(-0.71, 1.33, 1.67), (0.71, 1.33, 1.67)], 0.028, 6, tint=STEEL)
    m.tube([(-0.71, 1.66, 1.25), (0.71, 1.66, 1.25)], 0.022, 5, tint=STEEL)
    m.tube([(-0.71, 0.4, 1.68), (0.71, 0.4, 1.68)], 0.022, 5, tint=STEEL)
    m.box((0.32, 0.1, 1.70), (0.5, 0.55, 0.10), 0.02, METAL, GREY)
    m.box((-0.3, -0.1, 1.72), (0.34, 0.7, 0.14), 0.03, PAINT, GREEN)
    # flank armour, stepped; left and right differ
    for s in (-1, 1):
        with m.at((0, 0, 0), None if s > 0 else MIRROR):
            fl = [(2.1, -0.55), (2.0, 0.12), (1.3, 0.62), (-1.0, 0.68), (-2.2, 0.45), (-2.4, -0.5), (-0.8, -0.78)]
            m.prism(fl, 0.68, 1.12, "X", 0.06, PAINT, SOOT if s > 0 else PRIMER, inset=(1.0, 0.88), pivot=(-0.2, -0.1))
    patch(m, (1.13, 0.55, 0.02), (0.75, 0.62), (1, 0, 0), RED, 4)
    patch(m, (1.13, -0.45, 0.10), (0.9, 0.5), (1, 0, 0), OCHRE, -3)
    patch(m, (-1.13, 0.2, -0.05), (1.1, 0.55), (-1, 0, 0), GREEN, 2)
    patch(m, (-1.14, 1.05, 0.10), (0.5, 0.42), (-1, 0, 0), BONE, -6)
    m.text("9", (-1.14, 1.05, 0.12), (0, -1, 0), (0, 0, 1), 0.30, BLACK, off=0.05)
    patch(m, (0.28, 2.75, 0.07), (0.55, 0.7), (0, 0.08, 1), OCHRE, 7)
    patch(m, (-0.35, 2.55, 0.075), (0.5, 0.45), (0, 0.04, 1), SOOT, -5)
    for y in (-0.7, 0.4, 1.5):
        weld_strap(m, (1.10, y, 0.60), (1.14, y + 0.05, -0.62))
    # spine hump between cab and engine
    hump = [(-0.62, 0.15), (0.62, 0.15), (0.55, 1.0), (0.30, 1.42), (-0.30, 1.42), (-0.55, 1.0)]
    m.prism(hump, -0.35, -2.1, "Y", 0.06, PAINT, PRIMER, inset=(1.0, 0.94), pivot=(0, 0.4))
    m.box((0.05, -1.1, 1.43), (0.42, 0.9, 0.12), 0.03, PAINT, RED)
    equipment(m, (-0.58, -1.2, 0.72), (0.95, 0.5, 0.22), (-1, 0, 0.12), 7, GREY, 3)
    vent_block(m, (0.58, -1.15, 0.72), (0.9, 0.42, 0.18), (1, 0, 0.12), 5)
    # belly: skid rails, ammunition drum, plumbing
    for s in (-1, 1):
        m.beam((s * 0.5, 2.2, -1.12), (s * 0.5, -1.9, -1.12), 0.09, tint=STEEL, caps=True)
        for y in (1.6, -0.2, -1.5):
            m.beam((s * 0.5, y, -1.12), (s * 0.42, y + 0.1, -0.75), 0.07)
    m.cyl((-0.42, 1.3, -1.02), (0.42, 1.3, -1.02), 0.30, n=14, ch=0.03, tint=OCHRE, mat=PAINT)
    bent_pipe(m, [(0.2, 0.9, -0.98), (0.2, -1.2, -0.98), (0.55, -1.9, -0.75)], 0.045, STEEL)
    bent_pipe(m, [(0.05, 0.9, -0.98), (0.05, -1.6, -0.98), (-0.4, -2.3, -0.6)], 0.035, OCHRE)


def engine(m):
    r = 1.08
    prof = [(0.0, 0), (0.0, 0.70 * r), (0.25, 0.96 * r), (0.45, r), (1.05, r), (1.10, 0.90 * r), (1.42, 0.90 * r), (1.47, r),
            (2.10, r), (2.22, 0.92 * r), (2.22, 0.0)]
    m.lathe(prof, 26, (0, -1.85, EZ), (0, -1, 0), METAL, col(0.62, 0.60, 0.58),
            segs=[None, None, (METAL, DARK), (PAINT, SOOT), None, (METAL, DARK), None, (PAINT, PRIMER), None, (METAL, DARK)])
    # exposed ring of injectors in the gap, missing cowl panel with ribs on the left
    for i in range(14):
        a = math.tau * i / 14
        d = Vector((math.cos(a), 0, math.sin(a)))
        c = Vector((0, -3.11, EZ)) + d * 0.99
        m.box(c, (0.16, 0.26, 0.10), 0.02, METAL, STEEL if i % 3 else OCHRE, d.to_track_quat("Z", "Y").to_matrix())
    for k in range(5):
        a = math.radians(140 + k * 17)
        d = Vector((math.cos(a), 0, math.sin(a)))
        m.beam(Vector((0, -2.32, EZ)) + d * 1.10, Vector((0, -2.88, EZ)) + d * 1.10, 0.05, 0.05, tint=STEEL, up=d)
    nozzle(m, (0, -5.35, EZ), 0.88, 1.35, "Thruster_Main", 24)
    # clamps holding the engine to the body
    for a in (35, 145, 215, 325):
        d = Vector((math.cos(math.radians(a)), 0, math.sin(math.radians(a))))
        p = Vector((0, 0, EZ)) + d * 1.10
        m.beam(p + Vector((0, -2.35, 0)), Vector((d.x * 0.80, -1.55, EZ + d.z * 0.62)), 0.13, 0.10, tint=STEEL, up=d, caps=True)
        m.box(p + Vector((0, -2.45, 0)), (0.24, 0.30, 0.10), 0.02, METAL, DARK, d.to_track_quat("Z", "Y").to_matrix())
    bent_pipe(m, [(0.45, -1.7, 1.22), (0.45, -2.6, 1.42), (0.30, -3.7, 1.36), (0.28, -4.05, 1.10)], 0.075, STEEL, clamps=1)
    bent_pipe(m, [(0.25, -1.9, 1.32), (0.25, -2.7, 1.52), (0.10, -3.9, 1.40), (0.10, -4.2, 1.05)], 0.05, OCHRE)
    bent_pipe(m, [(-0.8, -1.7, -0.45), (-0.95, -2.6, -0.52), (-0.80, -3.8, -0.52), (-0.65, -4.2, -0.35)], 0.07, STEEL, clamps=1)
    # one tall fin, bent, and the stump of the other
    with m.at((-0.55, -3.0, 1.15), ry(-14)):
        m.prism([(0.55, 0.0), (-0.95, 0.0), (-1.55, 1.55), (-1.05, 1.75), (-0.45, 1.20)], -0.05, 0.05, "X", 0.02, PAINT, RED)
        m.prism([(0.25, 0.25), (-0.75, 0.25), (-0.95, 0.70), (-0.05, 0.70)], -0.075, 0.075, "X", 0.01, PAINT, SOOT)
        m.beam((0, 0.3, 0.1), (0, -0.55, 1.35), 0.06, tint=STEEL)
        nav_light(m, (0, -1.32, 1.68), (0, -0.2, 1), "white", None, 0.09)
        tail = m.M @ Vector((0, -1.32, 1.80))
    marker("NavLight_Tail", tail, (0, 0, 1), {"color": "white"})
    with m.at((0.55, -3.0, 1.12), ry(16)):
        m.prism([(0.45, 0.0), (-0.75, 0.0), (-0.85, 0.32), (-0.50, 0.24), (-0.25, 0.50), (0.05, 0.42)], -0.045, 0.045, "X", 0.015, PAINT, PRIMER)
        whip(m, (0, -0.5, 0.2), (0.1, -0.35, 1), 1.5, 0.018)
        whip(m, (0, -0.25, 0.35), (0.25, -0.2, 1), 0.9, 0.015)


def prong(m, s, long):
    """Forward jaw: tapered beam that hooks inward at the tip."""
    tipy = 5.45 if long else 4.75
    path = [((1.42, -1.75, -0.22), 0.62, 0.42), ((1.62, 0.0, -0.24), 0.86, 0.46), ((1.80, 1.9, -0.28), 0.70, 0.38),
            ((1.66, 3.6, -0.34), 0.50, 0.28), ((1.18, tipy, -0.42), 0.13, 0.10)]
    secs = []
    for (c, h, w) in path:
        x, y, z = c
        c4 = min(h, w) * 0.28
        pts = [(-w / 2, -h / 2 + c4), (-w / 2 + c4, -h / 2), (w / 2 - c4, -h / 2), (w / 2, -h / 2 + c4), (w / 2, h / 2 - c4),
               (w / 2 - c4, h / 2), (-w / 2 + c4, h / 2), (-w / 2, h / 2 - c4)]
        secs.append([Vector((x + a, y, z + b)) for a, b in pts])
    m.loft(secs, PAINT, RED if long else PRIMER)
    # riveted cheek plates and the painted teeth
    for (y, x, h, t, r) in ((0.9, 1.955, 0.62, SOOT, 0), (2.7, 1.915, 0.42, PRIMER if long else OCHRE, 3), (-0.8, 1.755, 0.55, BONE if long else GREEN, -2)):
        patch(m, (x, y, -0.26), (1.25, h), (1, 0.06 if y > 2 else -0.08, 0), t, r)
    n = 7 if long else 5
    for i in range(n):
        y0 = 1.75 + i * 0.42
        f = (y0 - 1.75) / 3.2
        x0, x1 = 1.80 - 0.16 * f ** 1.6 * 1.6, 1.80 - 0.16 * ((y0 + 0.36 - 1.75) / 3.2) ** 1.6 * 1.6
        h = 0.32 - 0.17 * f
        for zs, z in ((-1, -0.28 - 0.32 + 0.21 * f),):
            m.solid([(x0 - 0.05, y0, z), (x0 + 0.05, y0, z), (x1 + 0.05, y0 + 0.36, z + 0.03), (x1 - 0.05, y0 + 0.36, z + 0.03),
                     ((x0 + x1) / 2 - 0.06, y0 + 0.30, z + zs * h)],
                    [(0, 1, 2, 3), (0, 1, 4), (1, 2, 4), (2, 3, 4), (3, 0, 4)], 0.0, PAINT, BONE)
    bent_pipe(m, [(1.50, -1.5, 0.14), (1.62, 0.1, 0.24), (1.74, 1.7, 0.12), (1.66, 2.9, -0.02), (1.55, 3.3, -0.2)], 0.035, OCHRE)
    bent_pipe(m, [(1.42, -1.5, 0.12), (1.52, 0.1, 0.23), (1.62, 1.5, 0.12), (1.50, 2.3, -0.1)], 0.028, STEEL)
    for y in (-0.9, 0.3, 1.4):
        m.box((1.58 + 0.05 * y, y, 0.20 - 0.03 * abs(y)), (0.28, 0.07, 0.07), 0.01, METAL, DARK)
    # brace back to the body
    m.beam((1.55, 1.25, -0.05), (0.75, 2.25, -0.20), 0.11, tint=STEEL, caps=True)
    m.beam((1.55, 0.85, -0.45), (0.70, 1.75, -0.60), 0.09, tint=STEEL, caps=True)
    m.box((1.72, 1.1, -0.02), (0.30, 0.5, 0.35), 0.04, METAL, DARK)


def cannon(m, p, L, r, name):
    """Gun with cooling jacket; p = rear of the receiver."""
    x, y, z = p
    m.box((x, y + 0.35, z), (r * 5, 0.8, r * 5.4), 0.03, METAL, DARK)
    m.cyl((x, y + 0.7, z), (x, y + L, z), r, n=10, tint=STEEL)
    m.cyl((x, y + 0.75, z), (x, y + 0.75 + L * 0.35, z), r * 1.7, n=10, ch=0.01, tint=DARK)
    for i in range(4):
        yy = y + 0.85 + L * 0.35 * (i + 0.2) / 4
        m.lathe([(0, r * 1.7), (0, r * 2.05), (0.05, r * 2.05), (0.05, r * 1.7)], 10, (x, yy, z), (0, 1, 0), METAL, GREY, plain=True)
    m.lathe([(-0.26, r), (-0.26, r * 1.75), (0, r * 1.75), (0, r * 0.7), (-0.2, r * 0.6), (-0.2, 0)], 10, (x, y + L, z), (0, 1, 0), METAL, DARK, plain=True)
    marker(name, (x, y + L + 0.02, z), (0, 1, 0), {"points": "forward"})


def wing(m, s, whole):
    with m.at((1.0, -0.85, -0.10), ry(11)):
        L = 3.35 if whole else 2.95
        pl = [(0, 1.05), (L, 1.55), (L + 0.18, 1.15), (L, 0.25), (1.5, -0.75), (0, -1.15)]
        m.prism(pl, -0.085, 0.085, "Z", 0.035, PAINT, PRIMER if whole else SOOT)
        # uneven doubler plates
        m.prism([(0.35, 0.85), (1.6, 1.05), (1.45, -0.45), (0.35, -0.8)], 0.07, 0.125, "Z", 0.012, PAINT, SOOT if whole else RED)
        m.prism([(1.8, 1.12), (2.75, 1.28), (2.65, 0.15), (1.9, -0.25)], 0.07, 0.115, "Z", 0.012, PAINT, RED if whole else PRIMER)
        m.prism([(0.5, 0.7), (2.4, 1.0), (2.2, 0.0), (0.5, -0.5)], -0.13, -0.07, "Z", 0.012, METAL, GREY)
        for x in (0.95, 2.2):
            m.beam((x, -0.75 + 0.18 * x, 0.12), (x, 1.05 + 0.13 * x, 0.12), 0.05, 0.06, tint=STEEL)
        # tip blade
        with m.at((L + 0.10, 0.75, 0.0), ry(-11)):
            m.prism([(1.75, -0.02), (0.55, 0.36), (-0.75, 0.52), (-1.0, 0.30), (-0.75, -0.55), (0.45, -0.42)], -0.05, 0.05, "X", 0.02,
                    PAINT, RED)
            m.box((0.06, -0.15, 0.0), (0.06, 0.9, 0.30), 0.02, METAL, DARK)
            nav_light(m, (0, -0.86, 0.40), (0, -0.3, 1), "green" if s > 0 else "red", None, 0.085)
            nav = m.M @ Vector((0, -0.88, 0.50))
            rc = m.M @ Vector((0.0, -0.45, 0))
        m.box((0.2, -0.1, -0.02), (0.55, 1.7, 0.32), 0.05, METAL, DARK)
    marker("NavLight_" + ("R" if s > 0 else "L"), nav, (0, 0, 1), {"color": "green" if s > 0 else "red"})
    return rc


def build():
    m = MB("Hull", uv_scale=1.8)
    glass = MB("Canopy")
    body(m, glass)
    engine(m)
    for s, long in ((-1, True), (1, False)):
        with m.at((0, 0, 0), None if s > 0 else MIRROR):
            prong(m, s, long)
            rc = wing(m, s, s > 0)
        rcs(m, rc + Vector((0, 0, 0.44)), (0, 0, 1), "RCS_Wing_%s_U" % ("R" if s > 0 else "L"), 0.17)
        rcs(m, rc + Vector((0, 0, -0.44)), (0, 0, -1), "RCS_Wing_%s_D" % ("R" if s > 0 else "L"), 0.17)
        rcs(m, (s * 0.72, 2.75, -0.42), (s, 0, 0), "RCS_Nose_" + ("R" if s > 0 else "L"), 0.2)
        rcs(m, (s * 1.06, -3.75, EZ), (s, 0, 0), "RCS_Tail_" + ("R" if s > 0 else "L"), 0.22)
    rcs(m, (-0.02, 3.12, 0.05), (0, 0.1, 1), "RCS_Nose_U", 0.2, {"": (0, 0, 1)})
    rcs(m, (0, 2.7, -0.72), (0, 0, -1), "RCS_Nose_D", 0.2)
    rcs(m, (0, -3.75, EZ + 1.06), (0, 0, 1), "RCS_Tail_U", 0.22)
    rcs(m, (0, -3.75, EZ - 1.06), (0, 0, -1), "RCS_Tail_D", 0.22)
    # left: one heavy cannon in the jaw; right: twin light guns
    cannon(m, (-1.42, 1.0, -0.62), 3.7, 0.075, "Gun_Muzzle")
    cannon(m, (1.30, 1.3, -0.30), 2.9, 0.045, "Gun_Muzzle_2")
    cannon(m, (1.30, 1.3, -0.62), 2.9, 0.045, "Gun_Muzzle_3")
    # strapped-on fuel drum on the right, salvaged radiator on the left
    m.capsule((2.05, -2.5, -0.72), (2.05, -0.2, -0.72), 0.34, 16, 3, PAINT, OCHRE)
    for y in (-1.9, -0.8):
        m.lathe([(-0.04, 0.34), (-0.04, 0.37), (0.04, 0.37), (0.04, 0.34)], 16, (2.05, y, -0.72), mat=METAL, tint=DARK)
        m.beam((2.05, y, -0.42), (2.05, y, -0.12), 0.08, tint=STEEL)
    bent_pipe(m, [(2.05, -2.45, -0.72), (2.0, -2.85, -0.6), (1.0, -2.95, -0.3)], 0.04, STEEL)
    radiator(m, (-2.0, -1.1, -0.38), (-0.15, -0.25, -1), (0, 1, 0), 1.35, 1.15, WHITE, 5, 0.05)
    # scattered trophy plate and hull number
    m.text("RED WAKE", (0.0, -1.1, 1.49), (0, -1, 0), (1, 0, 0), 0.13, BONE, off=0.012)
    rnd = random.Random(5)
    for i in range(7):
        a = rnd.uniform(0.2, 2.9)
        d = Vector((math.cos(a), 0, math.sin(a)))
        patch(m, Vector((0, rnd.choice((-2.55, -3.65)), EZ)) + d * 1.075, (rnd.uniform(0.25, 0.4), rnd.uniform(0.25, 0.42)), d,
              rnd.choice((SOOT, RED, GREEN, OCHRE)), rnd.uniform(-8, 8), False)
    col_box("Col_Body", (0, 0.5, 0.15), (2.3, 6.2, 2.4))
    col_box("Col_Engine", (0, -3.6, EZ), (2.2, 3.4, 2.2))
    for s, n in ((-1, "L"), (1, "R")):
        col_hull("Col_Jaw_" + n, [(s * x, y, z) for x, y, z in ((1.2, -1.7, 0.1), (1.9, -1.7, 0.1), (2.05, 1.9, 0.1), (1.4, 1.9, 0.1),
                                  (1.2, 4.8, -0.2), (1.2, -1.7, -0.7), (1.9, -1.7, -0.7), (2.05, 1.9, -0.8), (1.4, 1.9, -0.8), (1.2, 4.8, -0.7))])
        col_hull("Col_Wing_" + n, [(s * x, y, z) for x, y, z in ((1.0, 0.2, 0.05), (1.0, -2.0, 0.05), (4.45, 1.2, -0.3), (4.45, -0.6, -0.3),
                                   (1.0, 0.2, -0.3), (1.0, -2.0, -0.3), (4.45, 1.2, -1.1), (4.45, -0.6, -1.1))])
    _ = (rx, rz)


META = {"ao": 0.9, "budget": 25000}
