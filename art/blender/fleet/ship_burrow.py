"""Burrow: 40 m medium miner. Two cutter arms feed a crusher maw; four open ore bins ride on a flat chassis."""

import math
import random

from mathutils import Matrix, Vector

from .kit import (BLACK, DARK, GREY, METAL, MB, MIRROR, PAINT, STEEL, WHITE, Row, col, col_box, col_hull, marker, rx, ry, rz)
from .ship_parts import (bent_pipe, crew_cab, dish, equipment, floodlight, handrail, ladder, nav_light, nozzle, radiator, rcs,
                         vent_block, whip)

YELLOW = col(0.72, 0.50, 0.12)
IRON = col(0.32, 0.33, 0.34)
BONE = col(0.72, 0.70, 0.63)
ORE = (0.20, 0.135, 0.095)
BINS = ((-3.15, 0.9), (3.15, 0.9), (-3.15, -7.0), (3.15, -7.0))


def chassis(m):
    for s in (-1, 1):
        m.box((s * 3.4, -2.4, -2.55), (1.3, 25.0, 1.6), 0.10, PAINT, IRON)
        m.beam((s * 6.45, -10.6, -1.75), (s * 6.45, 5.4, -1.75), 0.34, 0.5, PAINT, YELLOW, caps=True)
    for y in (-11.4, -3.05, 5.0):
        m.box((0, y, -2.35), (13.2, 0.7, 1.3), 0.08, PAINT, IRON)
        for s in (-1, 1):
            m.box((s * 6.5, y, -1.9), (0.7, 1.3, 1.5), 0.08, METAL, DARK)
    m.box((0, -3.0, -3.05), (5.3, 14.5, 0.7), 0.10, METAL, GREY)
    equipment(m, (0, -5.8, -3.42), (4.4, 5.0, 0.8), (0, 0, -1), 31, GREY, 6)
    equipment(m, (0, 0.6, -3.42), (4.4, 4.0, 0.7), (0, 0, -1), 32, YELLOW, 5)
    # folding anchor legs
    for s in (-1, 1):
        for y in (-9.0, 3.2):
            m.cyl((s * 6.2, y - 0.55, -2.6), (s * 6.2, y + 0.55, -2.6), 0.55, n=12, ch=0.06, tint=DARK)
            m.beam((s * 6.2, y, -2.6), (s * 7.5, y, -4.3), 0.55, 0.42, PAINT, YELLOW, caps=True)
            m.beam((s * 5.2, y, -2.9), (s * 6.9, y, -3.7), 0.20, tint=STEEL)
            m.box((s * 7.6, y, -4.55), (1.3, 1.7, 0.3), 0.10, METAL, STEEL, top=(0.75, 0.8))
            for t in (-1, 1):
                m.solid([(s * 7.6 - 0.2, y + t * 0.75, -4.55), (s * 7.6 + 0.2, y + t * 0.75, -4.55), (s * 7.6, y + t * 1.05, -4.5),
                         (s * 7.6, y + t * 1.0, -5.05)], [(0, 1, 2), (0, 1, 3), (1, 2, 3), (2, 0, 3)], 0, METAL, DARK)


def bin_node(i, x, y):
    """Tapered open skip; the ore heap is its own Cargo_ node so the game can show the load."""
    b = MB("Bin_%d" % i, (x, y, 0))
    X, Y = 2.95, 3.7

    def sq(kx, ky, z):
        return [Vector((-kx, -ky, z)), Vector((kx, -ky, z)), Vector((kx, ky, z)), Vector((-kx, ky, z))]
    b.loft([sq(2.0, 2.7, -1.75), sq(X, Y, 0.3), sq(X, Y, 3.0), sq(X - 0.22, Y - 0.22, 3.0), sq(X - 0.22, Y - 0.22, 0.6), sq(2.0, 2.7, -0.9)],
           PAINT, YELLOW, 0.0)
    for s in (-1, 1):
        b.beam((s * X, -Y - 0.1, 3.02), (s * X, Y + 0.1, 3.02), 0.42, 0.30, METAL, IRON, caps=True)
        b.beam((-X, s * Y, 3.02), (X, s * Y, 3.02), 0.42, 0.30, METAL, IRON, caps=True)
        for t in (-2.6, -0.87, 0.87, 2.6):
            b.beam((s * (X + 0.08), t, 0.3), (s * (X + 0.08), t, 2.9), 0.30, 0.24, PAINT, YELLOW, up=(s, 0, 0), caps=True)
            b.beam((s * (X + 0.05), t, 0.32), (s * 2.02, t * 0.8, -1.7), 0.24, 0.20, PAINT, YELLOW, up=(s, 0, 0))
        for t in (-1.7, 0, 1.7):
            b.beam((t, s * (Y + 0.08), 0.3), (t, s * (Y + 0.08), 2.9), 0.24, 0.24, PAINT, YELLOW, up=(0, s, 0))
    o = 1 if x > 0 else -1
    b.text("%d" % i, (o * X, 1.73, 1.7), (0, o, 0), (0, 0, 1), 1.0, BLACK)
    b.stripes((o * X, -1.73, 1.7), (0, o, 0), (0, 0, 1), 1.3, 1.6, 3, BLACK)
    b.cyl((o * (X + 0.05), -Y + 0.2, -0.3), (o * (X + 0.05), -Y + 0.2, 2.7), 0.11, n=8, tint=STEEL)
    c = MB("Cargo_%02d" % i, (x, y, 0))
    rnd = random.Random(40 + i)
    n = 8
    g = [[Vector((-X + 0.22 + (2 * X - 0.44) * a / n, -Y + 0.22 + (2 * Y - 0.44) * q / n,
                  2.15 + (0 if a in (0, n) or q in (0, n) else 1.15 * (1 - math.hypot(a / n - .5, q / n - .5) * 1.7) + rnd.uniform(-0.18, 0.2))))
          for a in range(n + 1)] for q in range(n + 1)]
    with c.plain():
        for q in range(n):
            for a in range(n):
                k = rnd.uniform(0.6, 1.3)
                c.emit([g[q][a], g[q][a + 1], g[q + 1][a + 1], g[q + 1][a]], [(0, 1, 2), (0, 2, 3)] if (a + q) % 2 else [(0, 1, 3), (1, 2, 3)],
                       mat=PAINT, tint=tuple(v * k for v in ORE), smooth=False)
        for _ in range(34):
            x, y = rnd.uniform(-2.15, 2.15), rnd.uniform(-2.85, 2.85)
            r = rnd.uniform(0.28, 0.72)
            z = 2.25 + 1.15 * (1 - math.hypot(x / 5.5, y / 7) * 1.7) + r * 0.15
            k = rnd.uniform(0.7, 1.6)
            rock(c, rnd, Vector((x, y, z)), r, tuple(v * k for v in ORE) if rnd.random() < 0.88 else (0.13, 0.17, 0.19))


PHI = (1 + 5 ** 0.5) / 2
ICO = [Vector(v).normalized() for v in ((-1, PHI, 0), (1, PHI, 0), (-1, -PHI, 0), (1, -PHI, 0), (0, -1, PHI), (0, 1, PHI),
                                        (0, -1, -PHI), (0, 1, -PHI), (PHI, 0, -1), (PHI, 0, 1), (-PHI, 0, -1), (-PHI, 0, 1))]
ICO_F = [(0, 11, 5), (0, 5, 1), (0, 1, 7), (0, 7, 10), (0, 10, 11), (1, 5, 9), (5, 11, 4), (11, 10, 2), (10, 7, 6), (7, 1, 8),
         (3, 9, 4), (3, 4, 2), (3, 2, 6), (3, 6, 8), (3, 8, 9), (4, 9, 5), (2, 4, 11), (6, 2, 10), (8, 6, 7), (9, 8, 1)]


def rock(m, rnd, p, r, tint):
    """Broken lump: a stretched icosahedron with uneven corners."""
    turn = rz(rnd.uniform(0, 360)) @ rx(rnd.uniform(-40, 40))
    size = Vector((rnd.uniform(0.8, 1.3), rnd.uniform(0.7, 1.0), rnd.uniform(0.55, 0.9))) * r
    m.emit([p + turn @ (v * size * rnd.uniform(0.75, 1.15)) for v in ICO], ICO_F, mat=PAINT, tint=tint, smooth=False)


def front(m, glass):
    # processing block with the crusher maw
    m.box((0, 7.7, 2.2), (11.6, 5.2, 2.2), 0.16, PAINT, YELLOW)
    for s in (-1, 1):
        m.box((s * 4.55, 7.7, -1.0), (2.5, 5.2, 4.4), 0.14, PAINT, YELLOW)
        m.prism([(10.1, -3.1), (10.1, 1.0), (11.5, 1.0), (13.6, -1.6), (13.6, -3.1)], s * 3.4 - 0.14, s * 3.4 + 0.14, "X", 0.05, PAINT, IRON)      # cheek plates
        m.stripes((s * 4.55, 10.30, -1.0), (-1, 0, 0), (0, 0, 1), 1.9, 3.6, 3, BLACK, slant=0.4)
    m.box((0, 7.0, -3.0), (6.6, 3.8, 0.7), 0.08, METAL, DARK)
    m.box((0, 5.5, -1.0), (6.6, 0.6, 4.2), 0.05, METAL, BLACK)
    m.prism([(8.0, -3.2), (13.4, -3.2), (13.4, -3.0), (8.0, -2.7)], -3.3, 3.3, "X", 0.03, METAL, STEEL)                   # apron
    for i in range(9):
        x = -3.0 + 6.0 * i / 8
        m.solid([(x - 0.16, 13.3, -3.2), (x + 0.16, 13.3, -3.2), (x + 0.16, 13.3, -2.95), (x - 0.16, 13.3, -2.95), (x, 14.1, -3.12)],
                [(0, 1, 2, 3), (0, 1, 4), (1, 2, 4), (2, 3, 4), (3, 0, 4)], 0, METAL, STEEL)
    for (y, z, r) in ((9.3, -1.75, 0.85), (9.0, 0.10, 0.80)):       # toothed crusher rollers
        m.cyl((-3.3, y, z), (3.3, y, z), r * 0.72, n=14, tint=GREY)
        for k in range(9):
            for q in range(6):
                a = math.tau * q / 6 + k * 0.5
                d = Vector((0, math.cos(a), math.sin(a)))
                p = Vector((-2.9 + k * 0.725, y, z)) + d * r * 0.68
                e = d.cross(Vector((1, 0, 0))) * 0.17
                m.emit([p - e + Vector((-0.2, 0, 0)), p + e + Vector((-0.2, 0, 0)), p + e + Vector((0.2, 0, 0)), p - e + Vector((0.2, 0, 0)), p + d * r * 0.42],
                       [(0, 1, 4), (1, 2, 4), (2, 3, 4), (3, 0, 4)], mat=METAL, tint=STEEL)
    m.quad((3.2, 10.35, 0.98), (-3.2, 10.35, 0.98), (-3.2, 10.35, 1.28), (3.2, 10.35, 1.28), row=Row("dash", 0.3))
    # offset cab, starboard; sensor deck to port
    with m.at((3.3, 8.3, 3.36)):
        eye = crew_cab(m, glass, 3.6, 3.7, 2.35, YELLOW, DARK, 2, roof_tint=BONE)
    marker("Cockpit_Eye", eye, (0, 1, 0), {"forward": "-Z (glTF)"})
    for x in (1.7, 4.9):                                             # rollover bar
        m.tube([(x, 10.0, 3.4), (x, 9.95, 4.3), (x, 9.0, 5.98), (x, 6.6, 6.02), (x, 6.45, 5.0)], 0.075, 6, tint=STEEL)
    for i in range(4):
        floodlight(m, (2.1 + i * 0.8, 8.85, 6.12), (0, 1, -0.25), 0.42)
    m.tube([(1.7, 8.95, 6.0), (4.9, 8.95, 6.0)], 0.07, 6, tint=STEEL)
    m.box((-3.0, 7.6, 3.9), (4.6, 4.2, 1.3), 0.12, PAINT, IRON, top=(0.92, 0.9))
    equipment(m, (-3.6, 6.7, 4.55), (2.6, 1.7, 0.6), (0, 0, 1), 12, GREY, 4)
    dish(m, (-1.9, 8.6, 5.1), (-0.15, 0.8, 0.5), 0.95, BONE)
    m.beam((-1.9, 8.55, 4.5), (-1.9, 8.55, 5.1), 0.2)
    m.box((-4.2, 8.7, 4.95), (1.3, 1.3, 0.85), 0.14, METAL, DARK)
    m.lathe([(0, 0), (0, 0.42), (0.35, 0.48), (0.35, 0.36), (0.25, 0)], 14, (-4.2, 9.3, 4.95), (0, 1, 0), METAL, STEEL, segs=[None, None, None, (METAL, BLACK)], plain=True)
    whip(m, (-5.0, 6.0, 4.5), (-0.15, -0.25, 1), 3.0)
    whip(m, (-4.6, 5.9, 4.5), (0, -0.2, 1), 1.9)
    for s in (-1, 1):
        x = s * 5.8
        m.text("BR-44", (s * 5.8, 7.7, 2.3), (0, s, 0), (0, 0, 1), 0.95, BLACK)
        vent_block(m, (x, 7.7, -0.6), (3.2, 1.4, 0.36), (s, 0, 0), 7)
        ladder(m, (x + s * 0.08, 5.6, -3.0), (x + s * 0.08, 5.6, 3.3), (0, 1, 0))
        handrail(m, [(s * 5.6, 5.4, 3.3), (s * 5.6, 7.6, 3.3), (s * 5.6, 10.0, 3.3)], (0, 0, 1), 0.9, 0.035)
        floodlight(m, (s * 5.2, 10.45, 2.3), (s * 0.05, 1, -0.2), 0.55)


def arm(m, s):
    """Boom, forearm and wrist; the rotating head is a separate Cutter_ node."""
    sh, el, wr = Vector((6.9, 6.6, -0.6)), Vector((7.7, 12.2, 1.5)), Vector((5.7, 15.4, -0.9))
    tip = Vector((4.9, 16.9, -1.7))
    m.cyl(sh - Vector((1.4, 0, 0)), sh + Vector((0.75, 0, 0)), 1.15, n=18, ch=0.10, tint=DARK)
    m.cyl(sh + Vector((0.7, 0, 0)), sh + Vector((0.95, 0, 0)), 0.62, n=12, ch=0.05, tint=STEEL)
    for a, b, w, h in ((sh, el, 1.05, 1.5), (el, wr, 0.9, 1.15)):
        d = (b - a).normalized()
        L = (b - a).length
        x = d.cross(Vector((0, 0, 1))).normalized()
        q = Matrix((x, d, x.cross(d))).transposed()
        with m.at(a, q):
            m.prism([(-w / 2, 0.0), (w / 2, 0.0), (w / 2 * 0.72, L), (-w / 2 * 0.72, L)], -h / 2, h / 2, "Z", 0.09, PAINT, YELLOW)
            m.box((0, L * 0.45, h / 2 + 0.05), (w * 0.5, L * 0.55, 0.16), 0.04, METAL, DARK)
            m.stripes((0, L * 0.78, h / 2), (1, 0, 0), (0, 1, 0), w * 0.62, L * 0.13, 3, BLACK, off=0.03)
            m.cyl((0, L * 0.16, h / 2 + 0.42), (0, L * 0.55, h / 2 + 0.50), 0.20, n=10, tint=IRON)
            m.cyl((0, L * 0.55, h / 2 + 0.50), (0, L * 0.90, h / 2 + 0.42), 0.11, n=8, tint=STEEL)
            for t in (0.16, 0.90):
                m.box((0, L * t, h / 2 + 0.25), (0.34, 0.34, 0.55), 0.05, METAL, DARK)
            for t in (-1, 1):
                m.tube([(t * w * 0.42, 0.3, h * 0.35), (t * w * 0.5, L * 0.5, h * 0.30), (t * w * 0.3, L - 0.2, h * 0.35)], 0.055, 6, tint=BLACK)
    m.cyl(el - Vector((0.75, 0, 0)), el + Vector((0.75, 0, 0)), 0.78, n=16, ch=0.08, tint=DARK)
    m.sphere(wr, 0.72, 14, 8, mat=METAL, tint=DARK)
    ax = (tip - wr).normalized()
    m.cyl(wr, tip - ax * 0.1, 0.62, 0.95, 16, ch=0.08, tint=IRON)
    m.lathe([(-0.35, 0.9), (-0.35, 1.18), (0.05, 1.18), (0.05, 0.9)], 18, tip, ax, METAL, YELLOW, plain=True)
    m.beam(sh + Vector((-0.2, 0.4, -1.0)), sh.lerp(el, 0.55) + Vector((0, 0, -0.7)), 0.26, tint=STEEL)
    for t in (0.0, 1.0):
        floodlight(m, sh.lerp(el, 0.93) + Vector((0.55 * (1 if t else -1), 0.5, 0.75)), (-0.25, 1, -0.55), 0.34)
    return tip, ax


def cutter(name, tip, ax):
    """Roadheader-style cone: local +Z (in the game: local +Y) is the drill axis."""
    c = MB(name, tip, None, ax.to_track_quat("Z", "Y").to_matrix(), props={"spin_axis": "local +Y (glTF)"})
    c.lathe([(0.02, 0), (0.02, 1.05), (0.35, 1.75), (1.1, 1.95), (1.9, 1.55), (2.7, 0.95), (3.15, 0.45), (3.25, 0)], 18, axis=(0, 0, 1), mat=METAL, tint=GREY, plain=True)
    n = 54
    for i in range(n):                    # picks on three spiral ridges
        f = (i // 3) / (n / 3 - 1)
        a = f * math.tau * 1.15 + (i % 3) * math.tau / 3
        z = 0.35 + f * 2.65
        r = 1.75 + 0.2 * (z - 0.35) / 0.75 if z < 1.1 else (1.95 - 0.5 * (z - 1.1) if z < 1.9 else 1.55 - 0.75 * (z - 1.9))
        r = max(r, 0.4)
        d = Vector((math.cos(a), math.sin(a), 0.25 + f * 0.6)).normalized()
        t = Vector((-math.sin(a), math.cos(a), 0))
        p = Vector((r * math.cos(a), r * math.sin(a), z)) - d * 0.08
        u = d.cross(t)
        b = 0.19 - 0.06 * f
        c.emit([p - t * b - u * b, p + t * b - u * b, p + t * b + u * b, p - t * b + u * b, p + d * 0.24 - t * b * 0.7 - u * b * 0.7, p + d * 0.24 + t * b * 0.7 - u * b * 0.7,
                p + d * 0.24 + t * b * 0.7 + u * b * 0.7, p + d * 0.24 - t * b * 0.7 + u * b * 0.7, p + d * 0.58 + t * 0.20],
               [(0, 1, 5, 4), (1, 2, 6, 5), (2, 3, 7, 6), (3, 0, 4, 7), (4, 5, 8), (5, 6, 8), (6, 7, 8), (7, 4, 8)], mat=METAL, tint=STEEL if i % 4 else YELLOW)
    for k in range(3):
        pts = []
        for i in range(12):
            f = i / 11
            a = f * math.tau * 1.15 + k * math.tau / 3
            z = 0.35 + f * 2.65
            r = 1.75 + 0.2 * (z - 0.35) / 0.75 if z < 1.1 else (1.95 - 0.5 * (z - 1.1) if z < 1.9 else 1.55 - 0.75 * (z - 1.9))
            pts.append((max(r, 0.35) * math.cos(a), max(r, 0.35) * math.sin(a), z))
        c.tube(pts, 0.17, 5, METAL, DARK)


def conveyor(m):
    m.box((0, -2.9, 3.75), (1.35, 17.0, 0.9), 0.10, PAINT, IRON)
    m.beam((0, 5.8, 2.6), (0, 4.2, 3.7), 1.2, 0.8, PAINT, IRON, caps=True)
    for i in range(8):
        m.box((0, 4.0 - i * 2.0, 4.25), (1.5, 0.28, 0.16), 0.03, METAL, STEEL)
    for y in (0.9, -7.0):
        for s in (-1, 1):
            m.box((s * 1.0, y, 3.6), (0.95, 1.2, 0.5), 0.05, METAL, DARK, ry(s * 28))
    for y in (-3.05, -10.9, 4.8):
        m.beam((0, y, -1.8), (0, y, 3.4), 0.5, mat=PAINT, tint=IRON)
    handrail(m, [(0.62, 4.6, 4.2), (0.62, 0.6, 4.2), (0.62, -4.0, 4.2), (0.62, -8.0, 4.2), (0.62, -11.0, 4.2)], (0, 0, 1), 0.85, 0.035)


def engine(m):
    m.box((0, -13.6, 0.4), (11.8, 4.6, 6.4), 0.35, PAINT, YELLOW)
    m.box((0, -16.4, 0.4), (10.4, 1.6, 5.4), 0.28, METAL, GREY)
    m.box((0, -13.6, 0.4), (12.05, 1.0, 6.65), 0.12, METAL, DARK)
    m.box((0, -13.2, 3.9), (6.6, 3.0, 0.9), 0.14, METAL, GREY, top=(0.9, 0.85))
    nozzle(m, (0, -19.6, 0.5), 1.55, 2.6, "Thruster_Main", 24)
    for s in (-1, 1):
        d = "R" if s > 0 else "L"
        nozzle(m, (s * 3.55, -19.0, 0.4), 1.15, 2.1, "Thruster_" + d, 20)
        with m.at((0, 0, 0), None if s > 0 else MIRROR):
            for x in (1.4, 2.5):                                  # exhaust stacks
                m.cyl((x, -13.3, 4.2), (x, -13.3, 6.0), 0.34, n=12, tint=DARK)
                m.cyl((x, -13.3, 6.0), (x, -13.9, 6.7), 0.34, 0.38, 12, tint=STEEL)
            vent_block(m, (5.92, -15.0, 1.2), (1.3, 2.6, 0.35), (1, 0, 0), 8)
            m.capsule((6.7, -15.6, -1.2), (6.7, -11.8, -1.2), 0.95, 16, 3, PAINT, BONE)
            for y in (-14.7, -12.7):
                m.lathe([(-0.09, 0.95), (-0.09, 1.02), (0.09, 1.02), (0.09, 0.95)], 16, (6.7, y, -1.2), mat=METAL, tint=DARK)
            bent_pipe(m, [(6.7, -15.6, -1.2), (6.7, -16.6, -1.0), (5.0, -16.9, -0.4)], 0.13, STEEL)
            radiator(m, (4.6, -14.0, 3.5), (0.65, -0.15, 1), (0, 1, 0), 3.4, 3.2, WHITE, 6, 0.12)
            m.stripes((5.9, -12.3, 1.2), (0, 1, 0), (0, 0, 1), 1.5, 2.6, 2, BLACK, slant=0.3)
        rcs(m, (s * 5.95, -12.0, 2.9), (s, 0, 0), "RCS_Tail_" + d, 0.6)
        rcs(m, (s * 6.75, -11.4, -1.75), (s, 0, 0), "RCS_Tail_" + d + "2", 0.55)
        rcs(m, (s * 5.8, 9.8, 0.75), (s, 0, 0), "RCS_Nose_" + d, 0.6)
        rcs(m, (s * 5.8, 5.5, 2.75), (s, 0, 0), "RCS_Nose_" + d + "2", 0.5)
        tip = Vector((s * 4.6, -14.0, 3.5)) + Vector((s * 0.65, -0.15, 1)).normalized() * 3.25
        nav_light(m, tip, (s * 0.65, 0, 1), "green" if s > 0 else "red", "NavLight_" + d, 0.16)
        nav_light(m, (s * 6.82, 5.0, -1.4), (s, 0, 0), "amber", None, 0.16)
    rcs(m, (0, -11.9, 3.65), (0, 0, 1), "RCS_Tail_U", 0.6)
    rcs(m, (0, -13.0, -2.85), (0, 0, -1), "RCS_Tail_D", 0.6)
    rcs(m, (0.2, 9.4, 3.32), (0, 0, 1), "RCS_Nose_U", 0.55)
    rcs(m, (0, 7.6, -3.42), (0, 0, -1), "RCS_Nose_D", 0.55)
    nav_light(m, (0, -15.6, 3.15), (0, 0, 1), "white", "NavLight_Tail", 0.18)


def build():
    m = MB("Hull")
    glass = MB("Canopy")
    chassis(m)
    front(m, glass)
    for s in (-1, 1):
        with m.at((0, 0, 0), None if s > 0 else MIRROR):
            tip, ax = arm(m, s)
        cutter("Cutter_" + ("R" if s > 0 else "L"), Vector((tip.x * s, tip.y, tip.z)), Vector((ax.x * s, ax.y, ax.z)))
    conveyor(m)
    engine(m)
    for i, (x, y) in enumerate(BINS):
        bin_node(i + 1, x, y)
    # mining laser between the arms doubles as the gun marker
    m.box((0, 10.9, 1.75), (1.1, 1.8, 0.8), 0.10, METAL, DARK)
    m.cyl((0, 11.7, 1.75), (0, 13.6, 1.75), 0.20, 0.16, 12, tint=STEEL)
    m.lathe([(0, 0.16), (0, 0.30), (0.5, 0.26), (0.5, 0.15), (0.2, 0)], 12, (0, 13.4, 1.75), mat=METAL, tint=DARK, plain=True)
    marker("Gun_Muzzle", (0, 13.95, 1.75), (0, 1, 0), {"points": "forward"})
    col_box("Col_Front", (0, 7.7, 0.1), (11.8, 5.4, 6.6))
    col_box("Col_Apron", (0, 11.8, -1.6), (7.2, 3.8, 3.4))
    col_box("Col_Cab", (3.3, 8.0, 4.6), (3.9, 4.0, 2.9))
    col_box("Col_Bins", (0, -3.0, 0.0), (13.4, 16.8, 7.2))
    col_box("Col_Engine", (0, -14.2, 0.4), (13.6, 6.2, 6.8))
    col_box("Col_Nozzles", (0, -18.2, 0.4), (9.4, 2.8, 3.2))
    for s, n in ((-1, "L"), (1, "R")):
        col_hull("Col_Boom_" + n, [(s * x, y, z) for x, y, z in ((5.8, 6.0, -1.8), (8.0, 6.0, -1.8), (5.8, 6.0, 0.8), (8.0, 6.0, 0.8), (7.0, 13.0, 0.4),
                                                                 (8.5, 13.0, 0.4), (7.0, 12.0, 2.8), (8.5, 12.0, 2.8))])
        col_hull("Col_Cutter_" + n, [(s * x, y, z) for x, y, z in ((7.0, 12.5, 2.4), (8.4, 12.5, 2.4), (7.0, 12.5, 0.2), (8.4, 12.5, 0.2), (2.9, 17.4, -1.4), (6.9, 17.4, -0.2),
                                                                   (4.8, 17.4, -4.0), (3.4, 19.8, -3.3), (5.0, 16.5, 0.5))])


META = {"ao": 2.6, "budget": 40000}
