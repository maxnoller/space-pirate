"""Jump gate: 256 m opening, segmented ring in the Blender XZ plane (XY in the game), four pylons, inward field emitters."""

import math

from mathutils import Matrix, Vector

from .kit import MB, SHULL, SMETAL, BLACK, DARK, GREY, STEEL, WHITE, Row, col, col_box, marker
from . import station_parts as sp
from .station_parts import AMBER, CREAM, antenna_farm, beacon, big_dish, block, fin, tank

RI = 131.0                  # innermost surface of the ring
SLATE = col(0.27, 0.32, 0.38)


def build():
    sp.reset()
    m = MB("Ring")
    d = (SMETAL, DARK)
    # inner field channel: glowing trough facing the axis, glowing rims on both faces
    p = [(-17, RI + 7), (-17, RI + 1), (-14, RI), (-7.5, RI), (-6, RI + 3), (6, RI + 3), (7.5, RI), (14, RI), (17, RI + 1), (17, RI + 7)]
    m.lathe(list(reversed(p)), 72, axis=(0, 1, 0), mat=SMETAL, tint=GREY, segs=[None, None, None, d, Row("portal", 13), d, None, None, None])
    for s in (-1, 1):
        q = [(s * 17.4, RI + 3.0), (s * 17.4, RI + 7.0)]
        m.lathe(q if s < 0 else list(reversed(q)), 72, axis=(0, 1, 0), segs=[Row("portal", 5.0)], mat=SMETAL)
    # main ring body with a stepped section
    body = [(-22, RI + 30), (-16, RI + 38), (-9, RI + 40), (-9, RI + 36), (9, RI + 36), (9, RI + 40), (16, RI + 38), (22, RI + 30),
            (22, RI + 27), (22, RI + 20), (22, RI + 12), (17, RI + 6), (-17, RI + 6), (-22, RI + 12), (-22, RI + 20), (-22, RI + 27)]
    m.lathe(body, 72, axis=(0, 1, 0), mat=SHULL, tint=CREAM, closed=True,
            segs=[(SHULL, SLATE), None, d, (SMETAL, GREY), d, None, (SHULL, SLATE), None, Row("win_warm", 7), None, None, d, None, None,
                  Row("win_warm", 7), None])
    # twelve segment joints: collars, field coils, prongs
    for i in range(12):
        a = math.tau * i / 12
        major = i % 3 == 0
        R = Matrix.Rotation(-a, 3, "Y")            # local +X = radial
        with m.at((0, 0, 0), R):
            m.box((RI + 24, 0, 0), (42 if major else 38, 54 if major else 50, 25 if major else 17), 2.6, SHULL, AMBER if major else SLATE)
            m.box((RI + 42, 0, 0), (12, 30, 14), 1.6, SMETAL, GREY)
            for s in (-1, 1):
                # emitter prong: reaches to the edge of the clear opening
                m.prism([(RI + 18, -5.5), (RI + 18, 5.5), (RI - 1.5, 2.2), (RI - 1.5, -2.2)], s * 23, s * 30, "Y", 0.8, SMETAL, DARK)
                m.lamp((RI - 2.2, s * 26.5, 0), (1.4, 4.0, 3.0), "cyan")
                m.box((RI + 22, s * 27.6, 0), (18, 3, 8), 0.8, SMETAL, STEEL)
                m.quad(*[(RI + x, s * 29.2, z * s) for x, z in ((15, 2.6), (15, -2.6), (29, -2.6), (29, 2.6))], row="softcyan")
        r = Vector((math.cos(a), 0, math.sin(a)))
        if not major:
            beacon(m, r * (RI + 47.5), "white" if i % 2 else "blue", r, 2.4)
    # coil packs between the joints and running conduits
    for i in range(36):
        a = math.tau * (i + 0.5) / 36
        if i % 3 == 1:
            with m.at((0, 0, 0), Matrix.Rotation(-a, 3, "Y")):
                m.box((RI + 38.5, 0, 0), (7, 15, 17), 1.0, SMETAL, DARK)
                for s in (-1, 1):
                    m.box((RI + 21, s * 22.5, 0), (13, 2.4, 20), 0.7, SMETAL, GREY)
                    m.lamp((RI + 21, s * 23.8, 0), (2.0, 0.4, 13), "dimblue")
    for s in (-1, 1):
        for rr, w, t in ((RI + 34.5, 1.3, STEEL), (RI + 31, 0.9, AMBER)):
            pts = [Vector((math.cos(math.tau * j / 72) * rr, s * (20.5 if rr > RI + 33 else 23.0), math.sin(math.tau * j / 72) * rr)) for j in range(73)]
            m.tube(pts, w, 6, SMETAL, t)
    # pylons on the diagonals: capacitor banks, radiators, tip lights
    for i in range(4):
        a = math.tau * i / 4 + math.pi / 4
        with m.at((0, 0, 0), Matrix.Rotation(-a, 3, "Y")):
            m.prism([(RI + 32, -26), (RI + 32, 26), (RI + 58, 17), (RI + 104, 8), (RI + 104, -8), (RI + 58, -17)], -11, 11, "Y", 2.4, SHULL, CREAM)
            m.prism([(RI + 40, -21), (RI + 40, 21), (RI + 60, 13), (RI + 60, -13)], -13.5, 13.5, "Y", 1.4, SHULL, SLATE)
            m.box((RI + 82, 0, 0), (9, 25, 27), 1.6, SMETAL, DARK)
            m.box((RI + 105, 0, 0), (9, 15, 18), 1.8, SHULL, AMBER)
            for s in (-1, 1):
                tank(m, (RI + 47, s * 19.5, -9), (RI + 47, s * 19.5, 9), 6.2, AMBER, 1, 12)
                tank(m, (RI + 63, s * 17.0, -8), (RI + 63, s * 17.0, 8), 5.2, CREAM, 1, 12)
                for t in (-1, 1):
                    fin(m, (RI + 72, s * 6, t * 11), (0.30, 0, t), (1, 0, -0.3 * t), 22, 30, WHITE, 6, 1.0)
                m.quad(*[(RI + x, s * 13.7, z * s) for x, z in ((43, 1.2), (43, -1.2), (57, -1.2), (57, 1.2))], row="cyan")
        r = Vector((math.cos(a), 0, math.sin(a)))
        beacon(m, r * (RI + 109.5), "red" if i % 2 else "amber", r, 3.4, mast=6)
        col_box("Col_Pylon_%d" % i, r * (RI + 70), (78, 26, 40), Matrix.Rotation(-a, 3, "Y").to_4x4())
    # control house on top, power plant below
    block(m, (0, 0, RI + 60), (46, 40, 26), CREAM, 2.0, ("+x", "-x", "+y", "-y"), 2, "win_warm", 9)
    block(m, (0, 0, RI + 79), (28, 28, 12), SLATE, 1.6, ("+x", "-x", "+y", "-y"), 1, "win_big", 6)
    antenna_farm(m, (6, 0, RI + 86), 11, 5, 36)
    big_dish(m, (-11, 0, RI + 92), (-0.6, 0.4, 0.7), 10)
    m.beam((-11, 0, RI + 84), (-11, 0, RI + 90), 2.4, mat=SMETAL)
    for s in (-1, 1):
        m.box((0, s * 20.8, RI + 49), (38, 1.2, 9), 0.3, SMETAL, BLACK)
        m.text("GATE", (0, s * 21.5, RI + 49), (-s, 0, 0), (0, 0, 1), 6.4, lit="cyan", off=0.2)
    m.box((0, 0, -RI - 62), (54, 44, 30), 3.0, SHULL, SLATE)
    m.lathe([(0, 0), (0, 15), (10, 15), (16, 10), (30, 8), (30, 0)], 20, (0, 0, -RI - 76), (0, 0, -1), SMETAL, GREY,
            segs=[None, None, None, None, None])
    for s in (-1, 1):
        tank(m, (s * 34, -16, -RI - 62), (s * 34, 16, -RI - 62), 9, AMBER, 2, 14)
        fin(m, (s * 12, 0, -RI - 76), (s * 0.7, 0, -1), (0, 1, 0), 30, 36, WHITE, 6)
    beacon(m, (0, 0, -RI - 106), "red", (0, 0, -1), 3.0)
    for i in range(24):
        a = math.tau * (i + 0.5) / 24
        c = Vector((math.cos(a), 0, math.sin(a))) * (RI + 21)
        col_box("Col_Ring_%02d" % i, c, (43, 46, math.tau * (RI + 42) / 24 + 1), Matrix.Rotation(-a, 3, "Y").to_4x4())
    col_box("Col_Control", (0, 0, RI + 64), (48, 42, 44))
    col_box("Col_Power", (0, 0, -RI - 66), (86, 46, 42))
    marker("Gate_Portal", (0, 0, 0), (0, 1, 0), {"radius": 125.0, "points": "either way through the ring"})


META = {"ao": 22.0, "budget": 25000}
