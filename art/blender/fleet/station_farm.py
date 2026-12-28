"""Hydroponics farm: a daisy of eight lit greenhouse cylinders round a hub, garden dome on top, spinning habitat."""

import math

from mathutils import Matrix, Vector

from .kit import MB, SHULL, SMETAL, DARK, GREY, STEEL, WHITE, Row, col, col_box, col_cyl, rz
from . import station_parts as sp
from .station_parts import (ASH, CREAM, MOSS, antenna_farm, beacon, big_dish, block, dock_m, dock_s, drum, fin, pipe,
                            ring, ring_modules, tank)

ICE = col(0.66, 0.78, 0.86)


def greenhouse(m, r0, r1, R, facets=12, bays=4):
    """Glazed cylinder along local +Y with a solid keel; plants glow through the panes."""
    keel = 3                                     # facets without glass at the bottom
    for i in range(facets):
        a0 = -math.pi / 2 + math.tau * (i - keel / 2) / facets
        a1 = a0 + math.tau / facets
        p = [Vector((R * math.cos(a), 0, R * math.sin(a))) for a in (a0, a1)]
        for b in range(bays):
            y0 = r0 + (r1 - r0) * b / bays
            y1 = r0 + (r1 - r0) * (b + 1) / bays
            q = [Vector((p[0].x, y0, p[0].z)), Vector((p[0].x, y1, p[0].z)), Vector((p[1].x, y1, p[1].z)), Vector((p[1].x, y0, p[1].z))]
            if i < keel:
                m.quad(*q, mat=SHULL, tint=CREAM)
            else:
                m.quad(*q, row=Row("green", (p[1] - p[0]).length))
        if i >= keel - 1:                        # mullion
            e = p[1].normalized() * (R + 0.35)
            m.beam((e.x, r0, e.z), (e.x, r1, e.z), 0.9, 1.0, SMETAL, CREAM, up=e)
    prof = [(-1.2, R - 0.6), (-1.2, R + 1.3), (1.2, R + 1.3), (1.2, R - 0.6)]
    for b in range(bays * 2 + 1):
        big = b % 2 == 0
        k = 1.0 if big else 0.45
        y = r0 + (r1 - r0) * b / (bays * 2)
        m.lathe([(t * k, rr if rr < R else R + (rr - R) * k) for t, rr in prof], facets * 2, (0, y, 0), (0, 1, 0), SHULL,
                MOSS if big else CREAM)
    # tip: service cap; root: collar into the hub
    m.lathe([(0, R), (3, R + 1.6), (9, R + 1.6), (14, R * 0.66), (20, R * 0.5), (20, 0)], facets * 2, (0, r1, 0), (0, 1, 0), SHULL, CREAM)
    m.lathe([(-34, 8), (-22, 9), (-8, R * 0.8), (0, R + 1.6), (3, R + 1.6), (3, R)], facets * 2, (0, r0, 0), (0, 1, 0), SHULL, CREAM)
    # irrigation main and pump boxes on the keel
    m.box((0, (r0 + r1) / 2, -R - 1.2), (12, r1 - r0 - 6, 3.6), 0.6, SMETAL, GREY)
    for b in range(bays):
        m.box((0, r0 + (r1 - r0) * (b + 0.5) / bays, -R - 4), (8, 12, 4), 0.6, SHULL, MOSS)
    pipe(m, [(5.5, r0 - 10, -R - 0.5), (7.5, r0 + 8, -R - 2.6), (7.5, r1 - 4, -R - 2.6)], 0.9, STEEL, flanges=False)


def dome(m, c, R, n=20):
    """Garden dome: glazed cap with ribs."""
    levels = 5
    rows = [[Vector(c) + Vector((R * math.cos(math.pi / 2 * k / levels) * math.cos(math.tau * i / n),
                                 R * math.cos(math.pi / 2 * k / levels) * math.sin(math.tau * i / n),
                                 R * 0.8 * math.sin(math.pi / 2 * k / levels))) for i in range(n + 1)] for k in range(levels)]
    for k in range(levels - 1):
        for i in range(n):
            a, b, d, e = rows[k][i], rows[k][i + 1], rows[k + 1][i + 1], rows[k + 1][i]
            m.quad(a, b, d, e, row=Row("green", (e - a).length))
    for i in range(0, n, 2):
        for k in range(levels - 1):
            m.beam(rows[k][i], rows[k + 1][i], 1.0, mat=SMETAL, tint=CREAM)
    for k in range(1, levels - 1):
        for i in range(n):
            m.beam(rows[k][i], rows[k][i + 1], 0.8, mat=SMETAL, tint=CREAM)
    r = R * math.cos(math.pi / 2 * (levels - 1) / levels)
    z = c[2] + R * 0.8 * math.sin(math.pi / 2 * (levels - 1) / levels)
    m.lathe([(-1, r + 1), (1, r + 1), (4, r * 0.6), (9, r * 0.5), (9, 0)], n, (c[0], c[1], z), (0, 0, 1), SHULL, MOSS)


def build():
    sp.reset()
    m = MB("Core")
    drum(m, (0, 0, 0), (0, 0, 1), 46, 52, CREAM, ("win_warm", "win_warm"), 40, 9)
    for i in range(8):
        a = math.tau * (i + 0.5) / 8
        with m.at((0, 0, 0), Matrix.Rotation(a, 3, "Z")):
            greenhouse(m, 78, 226, 21)
            beacon(m, (0, 246, 0), ("green", "white")[i % 2], (0, 1, 0), 2.4)
        d = Vector((-math.sin(a), math.cos(a), 0))
        col_cyl("Col_Greenhouse_%d" % (i + 1), d * 44, d * 246, 22.5, 8)
    # neck, garden dome and mast on top
    m.lathe([(26, 0), (26, 34), (32, 30), (90, 24), (96, 44), (104, 50), (108, 50), (108, 0)], 28, axis=(0, 0, 1), mat=SHULL, tint=CREAM,
            segs=[None, None, None, None, None, (SMETAL, DARK), None])
    dome(m, (0, 0, 108), 47)
    beacon(m, (0, 0, 155), "red", (0, 0, 1), 2.4, mast=14)
    hub = MB("Spin_Habitat", (0, 0, 62))
    ring(hub, 78, 20, 22, 44, CREAM, "win_warm", "win_cool", None)
    ring_modules(hub, 78, 22.4, 24.2, 11, MOSS, 7.0)
    hub.lathe([(-9, 27), (-9, 34), (9, 34), (9, 27)], 28, axis=(0, 0, 1), mat=SMETAL, tint=GREY, closed=True)
    for i in range(4):
        with hub.at((0, 0, 0), rz(90 * i)):
            hub.box((51, 0, 0), (38, 8, 8), 1.0, SHULL, CREAM)
            hub.beam((32, 7, 0), (68, 7, 0), 1.4, mat=SMETAL)
            hub.beam((32, -7, 0), (68, -7, 0), 1.4, mat=SMETAL)
    for i in range(16):
        a = math.tau * (i + 0.5) / 16
        col_box("Col_Habitat_%02d" % i, (78 * math.cos(a), 78 * math.sin(a), 62), (23, 36, 24), Matrix.Rotation(a, 3, "Z").to_4x4(), "Spin_Habitat")
    # below: water tanks, plant rooms, docks
    m.lathe([(-150, 0), (-150, 22), (-144, 26), (-34, 26), (-26, 34), (-26, 0)], 24, axis=(0, 0, 1), mat=SHULL, tint=ASH)
    for i in range(6):
        a = math.tau * i / 6 + math.pi / 6
        c = Vector((math.cos(a) * 38, math.sin(a) * 38, 0))
        tank(m, c + Vector((0, 0, -68)), c + Vector((0, 0, -30)), 11, ICE, 2, 16)
        pipe(m, [c + Vector((0, 0, -67)), c + Vector((0, 0, -74)), c * 0.6 + Vector((0, 0, -78))], 1.6, STEEL, flanges=False)
    block(m, (0, 0, -102), (64, 64, 32), CREAM, 2.4, ("+x", "-x", "+y", "-y"), 2, "win_deck", 11)
    for s in (-1, 1):
        dock_s(m, (s * 20, 33, -102), (0, 1, 0), CREAM, MOSS)
        for t in (-1, 1):
            fin(m, (s * 16, t * 16, -146), (s * 0.8, t * 0.35, -1), (-t * 0.35, s * 0.8, 0), 22, 54, WHITE, 8)
    dock_m(m, (0, -34, -102), (0, -1, 0), CREAM, MOSS)
    m.box((44, 0, -102), (24, 30, 22), 1.8, SHULL, MOSS)
    big_dish(m, (58, 0, -100), (1, 0.2, 0.35), 13)
    m.box((-44, 0, -102), (24, 30, 22), 1.8, SHULL, MOSS)
    antenna_farm(m, (-44, 0, -90), 12, 8, 26)
    beacon(m, (0, 0, -150), "red", (0, 0, -1), 2.6)
    col_cyl("Col_Hub", (0, 0, -28), (0, 0, 28), 47)
    col_cyl("Col_Neck", (0, 0, 28), (0, 0, 104), 34)
    col_cyl("Col_Dome", (0, 0, 96), (0, 0, 146), 50, 10, 24)
    col_cyl("Col_Stem", (0, 0, -80), (0, 0, -28), 49)
    col_box("Col_Plant", (0, 0, -102), (112, 66, 34))
    col_cyl("Col_Base", (0, 0, -190), (0, 0, -118), 34)


META = {"ao": 22.0, "budget": 60000}
