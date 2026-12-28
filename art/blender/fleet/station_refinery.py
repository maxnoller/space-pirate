"""Refinery: ore bins at one end, three glowing blast furnaces, chimneys, sphere tanks under a lattice deck."""

import math
import random

from mathutils import Matrix, Vector

from .kit import MB, SHULL, SMETAL, BLACK, DARK, GREY, STEEL, WHITE, Row, col, col_box, col_cyl, col_hull, rx
from . import station_parts as sp
from .station_parts import (AMBER, ASH, CREAM, RUSTY, SLATE, antenna_farm, beacon, block, chimney, containers, crane, dock_m,
                            dock_s, fin, flood, lattice, pipe, sphere_tank)

ORE = col(0.30, 0.22, 0.17)


def furnace(m, x, y, h, r, i):
    z = 12.0
    p = [(0, 0), (0, r * 1.15), (6, r * 1.15), (9, r), (h * 0.12, r * 0.98), (h * 0.12, r * 0.90), (h * 0.24, r * 0.90), (h * 0.24, r),
         (h * 0.42, r * 1.04), (h * 0.46, r * 0.96), (h * 0.53, r * 0.93), (h * 0.55, r * 0.98), (h * 0.70, r * 0.66), (h * 0.73, r * 0.60),
         (h * 0.79, r * 0.58), (h * 0.80, r * 0.64), (h * 0.92, r * 0.52), (h, r * 0.40), (h, r * 0.30), (h * 0.96, 0)]
    d = (SMETAL, DARK)
    segs = [d, d, d, None, d, Row("furnace", h * 0.12), d, None, d, Row("furnace", h * 0.07), d, None, d, Row("furnace", h * 0.06), d,
            (SMETAL, GREY), (SMETAL, GREY), d, Row("furnace", 10)]
    m.lathe(p, 28, (x, y, z), (0, 0, 1), SHULL, (RUSTY, ASH, RUSTY)[i % 3], segs=segs)
    # gantry floors, buttresses and the hot-blast ring main
    for f, k in ((0.10, 1.35), (0.44, 1.35), (0.76, 1.0)):
        m.lathe([(-0.7, r * 0.6), (-0.7, r * k), (0.7, r * k), (0.7, r * 0.6)], 20, (x, y, z + h * f), (0, 0, 1), SMETAL, GREY, closed=True)
        n = 10
        for j in range(n):
            a = math.tau * j / n
            e = Vector((math.cos(a), math.sin(a), 0)) * r * k * 0.98
            m.beam(Vector((x, y, z + h * f)) + e, Vector((x, y, z + h * f + 4)) + e, 0.5, mat=SMETAL, tint=AMBER)
    for j in range(6):
        a = math.tau * (j + 0.5) / 6
        e = Vector((math.cos(a), math.sin(a), 0))
        m.beam(Vector((x, y, z)) + e * r * 1.25, Vector((x, y, z + h * 0.44)) + e * r * 1.2, 2.2, mat=SMETAL, tint=GREY, caps=True)
        pipe(m, [Vector((x, y, z + h * 0.32)) + e * r * 1.28, Vector((x, y, z + h * 0.32)) + e * r * 0.95], 1.3, STEEL, flanges=False)
    pts = [Vector((x + math.cos(math.tau * j / 20) * r * 1.30, y + math.sin(math.tau * j / 20) * r * 1.30, z + h * 0.32)) for j in range(21)]
    m.tube(pts, 2.0, 7, SMETAL, STEEL)
    beacon(m, (x, y, z + h * 0.99), "red", (0, 0, 1), 2.4, mast=8)
    col_cyl("Col_Furnace_%d" % (i + 1), (x, y, z), (x, y, z + h * 0.62), r * 1.05, 10)
    col_cyl("Col_FurnaceTop_%d" % (i + 1), (x, y, z + h * 0.62), (x, y, z + h), r * 0.62, 8)


def hopper(m, x, y, i):
    w, z0, z1 = 27.0, 34.0, 78.0
    rnd = random.Random(i)
    with m.at((x, y, 0)):
        def sq(s, z):
            return [Vector((-s, -s, z)), Vector((s, -s, z)), Vector((s, s, z)), Vector((-s, s, z))]
        rings = [sq(7, z0 - 6), sq(7, z0), sq(w, z0 + 26), sq(w, z1), sq(w - 2.2, z1), sq(w - 2.2, z1 - 9)]
        m.loft(rings, SHULL, (AMBER, RUSTY)[i % 2], 0.0, caps=(True, False))
        for s in (-1, 1):                              # stiffeners and rim
            for t in (-13, 0, 13):
                m.box((s * (w + 0.6), t, (z0 + 26 + z1) / 2), (1.6, 2.2, z1 - z0 - 26), 0, SMETAL, DARK)
                m.box((t, s * (w + 0.6), (z0 + 26 + z1) / 2), (2.2, 1.6, z1 - z0 - 26), 0, SMETAL, DARK)
            m.box((s * w, 0, z1 + 0.6), (3.4, 2 * w + 3.4, 2.2), 0.4, SMETAL, AMBER)
            m.box((0, s * w, z1 + 0.6), (2 * w - 3.4, 3.4, 2.2), 0.4, SMETAL, AMBER)
            for t in (-1, 1):
                m.beam((s * (w - 1), t * (w - 1), z0 + 26), (s * (w - 5), t * (w - 5), 11), 2.4, mat=SMETAL, tint=GREY, caps=True)
        # ore heap: jittered height field
        n = 7
        g = [[(-w + 2.2 + (2 * w - 4.4) * a / n, -w + 2.2 + (2 * w - 4.4) * b / n,
               z1 - 9 + (0 if a in (0, n) or b in (0, n) else 15 * (1 - math.hypot(a / n - .5, b / n - .5) * 1.5) + rnd.uniform(-2.2, 2.2)))
              for a in range(n + 1)] for b in range(n + 1)]
        for b in range(n):
            for a in range(n):
                k = rnd.uniform(0.7, 1.15)
                t = tuple(c * k for c in ORE)
                m.emit([g[b][a], g[b][a + 1], g[b + 1][a + 1], g[b + 1][a]], [(0, 1, 2), (0, 2, 3)], mat=SHULL, tint=t, smooth=False)
        m.cyl((0, 0, z0 - 6), (0, 0, 14), 5, 6, 10, mat=SMETAL, tint=DARK)
    col_hull("Col_Hopper_%d" % (i + 1), [(x + a * s, y + b * s, z) for a in (-1, 1) for b in (-1, 1) for s, z in ((8, 24), (w + 1, z0 + 26), (w + 1, z1 + 2))])


def build():
    sp.reset()
    m = MB("Core")
    for s in (-1, 1):
        lattice(m, (s * 58, -152, 0), (s * 58, 150, 0), 17, 21, 1.4, GREY, col_name="Col_Deck_%s" % ("L" if s < 0 else "R"))
    for y in (-143, -72, 0, 72, 141):
        lattice(m, (-50, y, 0), (50, y, 0), 15, 20, 1.2, GREY, h=15)
    for y0, y1 in ((-140, -76), (-66, -4), (6, 68), (76, 138)):
        m.box((0, (y0 + y1) / 2, 10.5), (118, y1 - y0, 3.6), 0.8, SHULL, SLATE)
        for s in (-1, 1):
            for i in range(4):
                yy = y0 + (y1 - y0) * (i + 0.5) / 4
                m.beam((s * 59, yy, 12), (s * 59, yy, 16.4), 0.5, mat=SMETAL, tint=AMBER)
            m.beam((s * 59, y0 + 2, 16.4), (s * 59, y1 - 2, 16.4), 0.5, mat=SMETAL, tint=AMBER)
    col_box("Col_Deck", (0, -1, 5), (118, 290, 16))
    # process line
    for i, (y, h, r) in enumerate(((-2, 128, 21), (54, 158, 24), (112, 138, 22))):
        furnace(m, 14, y, h, r, i)
    k = 0
    for y in (-122, -64):
        for x in (-30, 30):
            hopper(m, x, y, k)
            k += 1
    # skip hoist from the bins to the furnace tops
    m.truss((14, -88, 30), (14, -9, 132), 8, 10, 0.7, SMETAL, AMBER)
    m.beam((14, -88, 30), (14, -9, 132), 5.4, 4.0, SHULL, RUSTY)
    lattice(m, (14, -9, 136), (14, 112, 158), 7, 10, 0.6, AMBER)
    # gas mains between the furnaces and the scrubbers
    for i, (y, h) in enumerate(((-2, 128), (54, 158), (112, 138))):
        pipe(m, [(14, y, 12 + h * 0.93), (-14, y, 12 + h * 0.90), (-34, y, 70), (-34, y, 40)], 3.0, RUSTY)
        m.capsule((-36, y, 14), (-36, y, 58), 9.5, 14, 3, SHULL, CREAM)
        pipe(m, [(-36, y, 22), (-36, y + 26, 22), (-36, y + 34, 14)], 1.8, GREY)
    for x, y, h in ((-52, 32, 168), (-52, 82, 190), (-52, 132, 150)):
        chimney(m, (x, y, 12), 5.6, h)
        col_cyl("Col_Stack_%d" % int(y), (x, y, 12), (x, y, 12 + h), 6.4, 6)
    # sphere tanks and pipe runs under the deck
    n = 0
    for y in (-104, -48, 8, 64, 116):
        for x in (-31, 31):
            n += 1
            sphere_tank(m, (x, y, -38), 22, (CREAM, ASH, RUSTY)[(n * 7) % 3], 22, "Col_Tank_%02d" % n, True, (0, 0, 1))
    for i, x in enumerate((-9, -3, 3, 9)):
        pipe(m, [(x, -135, -14), (x, 135, -14)], 1.6, (STEEL, RUSTY, AMBER, GREY)[i])
        for y in (-104, -48, 8, 64, 116):
            s = -1 if x < 0 else 1
            if abs(x) > 5:
                pipe(m, [(x, y + 3 * s, -14), (s * 26, y + 3 * s, -16)], 1.1, GREY, flanges=False)
    for s in (-1, 1):
        for y in (-60, 40):
            fin(m, (s * 66, y, -4), (s, 0, -0.55), (0, 1, 0), 62, 52, WHITE, 9)
    # crusher drum: turns between the bins and furnace 1
    c = Vector((62, -36, 32))
    spin = MB("Spin_Crusher", c, None, rx(90))
    spin.lathe([(-20, 0), (-20, 11), (-17, 13.5), (-8, 13.5), (-7, 12), (7, 12), (8, 13.5), (17, 13.5), (20, 11), (20, 0)], 20, axis=(0, 0, 1),
               mat=SMETAL, tint=RUSTY)
    for i in range(10):
        a = math.tau * i / 10
        spin.box((13.6 * math.cos(a), 13.6 * math.sin(a), 0), (2.6, 3.0, 32), 0.4, SMETAL, DARK, Matrix.Rotation(a, 3, "Z"))
    for dy in (-23, 23):
        m.box(c + Vector((0, dy, -8)), (14, 4, 28), 1.0, SHULL, AMBER)
        m.cyl(c + Vector((0, dy - 3, 0)), c + Vector((0, dy + 3, 0)), 5, n=12, mat=SMETAL, tint=DARK)
    col_box("Col_Crusher", c, (30, 48, 32), None, "Spin_Crusher")
    pipe(m, [(36, -40, 30), (54, -40, 46), (60, -40, 45)], 3.0, RUSTY, flanges=False)
    # offices, crane, slag containers
    block(m, (-40, -12, 42), (30, 40, 58), CREAM, 1.8, ("-x", "+y", "-y"), 4, "win_deck", 11)
    m.box((-40, -12, 73), (22, 30, 6), 1.2, SMETAL, DARK)
    antenna_farm(m, (-40, -12, 77), 10, 6, 34)
    col_box("Col_Office", (-40, -12, 44), (30, 40, 62))
    crane(m, (50, 22, 12), 46, 40, 200, AMBER, 20)
    crane(m, (46, 138, 12), 40, 34, 60, AMBER, 14)
    containers(m, (48, 78, 12.4), 2, 3, 3, 5)
    for x, y, d in ((0, -96, (0.1, 0.4, -1)), (56, 0, (-0.5, 0.2, -0.6)), (-30, 60, (0.8, 0, -0.5)), (40, 100, (-0.8, 0, -0.4))):
        m.beam((x, y, 12), (x, y, 60), 0.9, mat=SMETAL, tint=GREY)
        flood(m, (x, y, 60), d, 4.0)
    # docks
    dock_m(m, (0, -160, 0), (0, -1, 0), ASH, AMBER)
    m.box((0, -156, 0), (60, 12, 26), 1.0, SMETAL, DARK)
    for x in (-27, 27):
        m.box((x, 153, 0), (30, 12, 18), 1.0, SMETAL, DARK)
        dock_s(m, (x, 160, 0), (0, 1, 0), ASH, AMBER)
    for s in (-1, 1):
        beacon(m, (s * 67, -140, 0), "white", (s, 0, 0), 2.4)
        beacon(m, (s * 67, 140, 0), "white", (s, 0, 0), 2.4)
    m.text("CINDER WORKS", (66.8, 60, 0), (0, 1, 0), (0, 0, 1), 9, lit="orange", off=0.6)
    m.box((66.4, 60, 0), (1.4, 84, 13), 0.3, SMETAL, BLACK)


META = {"ao": 24.0, "budget": 60000}
