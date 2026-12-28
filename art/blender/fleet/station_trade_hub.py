"""Trade hub: a tall city spindle through two counter-rotating habitat wheels, with a star of docks underneath."""

import math

from mathutils import Matrix, Vector

from .kit import MB, SHULL, SMETAL, BLACK, DARK, GREY, STEEL, WHITE, Row, col, col_box, col_cyl, rz
from . import station_parts as sp
from .station_parts import (AMBER, ASH, CREAM, SLATE, antenna_farm, beacon, big_dish, block, containers, dock_m, dock_s, drum,
                            fin, pipe, ring, ring_modules, solar_panel, tank)

NAVY = col(0.17, 0.24, 0.33)


def wheel(name, z, R, w, h, spokes, n, mods, accent, hub_r):
    s = MB(name, (0, 0, z))
    ring(s, R, w, h, n, CREAM, "win_deck" if h > 30 else "win_warm", "win_cool", None)
    if h > 30:
        # second and third window deck on the outer rim
        for dz in (-1, 1):
            r = R + w / 2 + 0.15
            zc = dz * h * 0.235
            s.lathe([(zc - 3.6, r), (zc + 3.6, r)], n, axis=(0, 0, 1), mat=SHULL, segs=[Row("win_warm", 7.2)], ref=(1, 0, 0))
    ring_modules(s, R, w + 3.0, h + 2.4, mods, accent, 10, math.pi / mods, ch=1.6)
    ring_modules(s, R, w - 8, h + 7, mods, ASH, 16, 0, ch=1.6)
    s.lathe([(-h * 0.35, hub_r), (-h * 0.35, hub_r + 9), (h * 0.35, hub_r + 9), (h * 0.35, hub_r)], 36, axis=(0, 0, 1), mat=SMETAL, tint=GREY, closed=True)
    L = R - w / 2 - hub_r - 7
    for i in range(spokes):
        with s.at((0, 0, 0), rz(360 / spokes * i)):
            c = hub_r + 8 + L / 2
            s.box((c, 0, 0), (L + 3, 11, 9), 1.4, SHULL, CREAM)
            for d in (-1, 1):
                s.quad((c + d * L / 2, d * 5.7, -2.5), (c - d * L / 2, d * 5.7, -2.5), (c - d * L / 2, d * 5.7, 2.5), (c + d * L / 2, d * 5.7, 2.5),
                       row=Row("win_warm", 5))
                s.beam((hub_r + 8, 0, d * h * 0.32), (R - w / 2 + 1, 0, d * 6), 1.8, mat=SMETAL, tint=GREY)
                s.beam((hub_r + 8, d * 14, 0), (R - w / 2 + 1, d * 24, 0), 1.6, mat=SMETAL, tint=GREY)
            s.box((R - w / 2 - 5, 0, 0), (14, 26, h * 0.55), 1.8, SHULL, accent)
            beacon(s, (R, 0, h / 2 + 3.4), "white", (0, 0, 1), 2.4, spin=True)
    return s


def build():
    sp.reset()
    m = MB("Core")
    # spindle, from the bottom up
    drum(m, (0, 0, -6), (0, 0, 1), 56, 84, CREAM, ("win_warm", "win_deck", "win_warm", "win_cool"), 40, 9)
    m.lathe([(36, 0), (36, 44), (46, 38), (64, 34), (72, 34), (94, 34), (124, 34), (146, 34), (150, 34), (158, 40), (158, 0)], 32, axis=(0, 0, 1), mat=SHULL, tint=ASH,
            segs=[None, None, None, None, Row("win_deck", 22), (SMETAL, DARK), Row("win_deck", 22), None, (SMETAL, DARK), None])
    drum(m, (0, 0, 190), (0, 0, 1), 46, 62, CREAM, ("win_warm", "win_cool", "win_warm"), 36, 9, 6)
    drum(m, (0, 0, 240), (0, 0, 1), 30, 34, NAVY, ("win_big",), 28, 10, 4)
    m.lathe([(258, 0), (258, 15), (300, 9), (302, 12), (306, 12), (308, 8), (346, 5), (346, 0)], 16, axis=(0, 0, 1), mat=SHULL, tint=CREAM)
    m.truss((0, 0, 346), (0, 0, 400), 5, 7, 0.5, SMETAL, GREY)
    beacon(m, (0, 0, 400), "red", (0, 0, 1), 3.2)
    for i in range(3):
        a = math.tau * i / 3 + 0.4
        d = Vector((math.cos(a), math.sin(a), 0))
        m.beam(d * 44 + Vector((0, 0, 206)), d * 58 + Vector((0, 0, 212)), 4, mat=SMETAL, tint=GREY, caps=True)
        big_dish(m, d * 60 + Vector((0, 0, 214)), d + Vector((0, 0, 0.8)), 15)
        antenna_farm(m, d * 22 + Vector((0, 0, 261)), 8, i, 38)
    # market boards on the upper drum
    for i in range(4):
        a = math.pi / 2 * i
        q = Matrix.Rotation(a, 3, "Z")
        with m.at((0, 0, 0), q):
            m.box((49.5, 0, 172), (3, 54, 15), 0.6, SMETAL, BLACK)
            m.text("EXCHANGE", (51.1, 0, 172), (0, 1, 0), (0, 0, 1), 8.6, lit="amber" if i % 2 == 0 else "cyan", off=0.2)
            m.beam((40, 20, 172), (49, 20, 172), 2, mat=SMETAL)
            m.beam((40, -20, 172), (49, -20, 172), 2, mat=SMETAL)
    # wheels
    wheel("Spin_Wheel", 6, 226, 34, 36, 6, 72, 18, NAVY, 58)
    wheel("Spin_WheelUpper", 108, 118, 24, 24, 4, 52, 12, AMBER, 36)
    # dock star below: 4 small bays, 2 medium berths
    m.lathe([(-104, 0), (-104, 30), (-98, 40), (-52, 40), (-46, 50), (-46, 0)], 32, axis=(0, 0, 1), mat=SHULL, tint=SLATE)
    m.lathe([(-152, 0), (-152, 50), (-146, 56), (-137, 56), (-119, 56), (-110, 56), (-104, 50), (-104, 0)], 12, axis=(0, 0, 1), mat=SHULL, tint=CREAM,
            segs=[None, None, None, Row("win_deck", 18), None, None, None])
    for s in (-1, 1):
        m.box((s * 58, 0, -128), (36, 44, 34), 2.2, SHULL, NAVY)
        dock_m(m, (s * 74, 0, -128), (s, 0, 0), CREAM, AMBER)
        for t in (-1, 1):
            m.box((t * 21, s * 54, -128), (30, 24, 22), 2.0, SHULL, NAVY)
            dock_s(m, (t * 21, s * 64, -128), (0, s, 0), CREAM, AMBER)
    # cargo hall, tanks, radiators and trim arrays at the bottom
    m.lathe([(-262, 0), (-262, 16), (-252, 26), (-162, 26), (-152, 36), (-152, 0)], 24, axis=(0, 0, 1), mat=SHULL, tint=ASH)
    for i in range(6):
        a = math.tau * i / 6
        d = Vector((math.cos(a), math.sin(a), 0))
        q = Matrix.Rotation(a, 3, "Z")
        if i % 3:
            tank(m, d * 40 + Vector((0, 0, -236)), d * 40 + Vector((0, 0, -178)), 12, (CREAM, AMBER)[i % 2], 2, 16)
            m.beam(d * 24 + Vector((0, 0, -200)), d * 32 + Vector((0, 0, -200)), 5, mat=SMETAL)
        else:
            with m.at((0, 0, 0), q):
                m.box((44, 0, -240), (40, 26, 4), 0.8, SMETAL, GREY)
                containers(m, (48, 0, -238), 3, 1, 5, i + 3)
                containers(m, (48, 0, -242), 3, 1, 3, i + 9, rot=Matrix.Rotation(math.pi, 3, "X"))
        fin(m, Vector((0, 0, -256)) + d * 14, d * 0.55 + Vector((0, 0, -1)), (-d.y, d.x, 0), 20, 58, WHITE, 8)
    for s in (-1, 1):
        m.beam((0, s * 24, -210), (0, s * 170, -210), 4, mat=SMETAL, tint=GREY, caps=True)
        for j in range(3):
            solar_panel(m, (0, s * (62 + j * 42), -210), 74, 36, Matrix.Rotation(math.radians(38), 3, "Y"), both=False)
        beacon(m, (0, s * 171, -210), "red", (0, s, 0), 2.6)
    beacon(m, (0, 0, -262), "red", (0, 0, -1), 3.0)
    for i in range(4):
        a = math.pi / 2 * i + math.pi / 4
        beacon(m, (47 * math.cos(a), 47 * math.sin(a), 200), "white", (math.cos(a), math.sin(a), 0), 2.4)
    pipe(m, [(36, 36, -50), (38, 38, -104)], 2.4, STEEL)
    pipe(m, [(-36, -36, -50), (-38, -38, -104)], 2.4, AMBER)
    # collision: spindle pieces, wheels as boxes per segment
    for n, z0, z1, r in (("Cargo", -300, -152, 40), ("Star", -152, -100, 56), ("Neck", -100, -46, 44), ("City", -48, 36, 57), ("Shaft", 36, 160, 42),
                         ("Upper", 158, 222, 50), ("Bridge", 222, 260, 31), ("Mast", 260, 400, 9)):
        col_cyl("Col_" + n, (0, 0, z0), (0, 0, z1), r, 10)
    for i, x in enumerate((58, -58)):
        col_box("Col_Arm_%d" % i, (x, 0, -128), (36, 44, 34))
        col_box("Col_Array_%d" % i, (0, x * 1.8, -210), (62, 132, 50))
    for nm, z, R, w, h, cnt in (("Wheel", 6, 226, 37, 42, 24), ("WheelUpper", 108, 118, 27, 30, 16)):
        for i in range(cnt):
            a = math.tau * (i + 0.5) / cnt
            col_box("Col_%s_%02d" % (nm, i), (R * math.cos(a), R * math.sin(a), z), (w, math.tau * (R + w / 2) / cnt + 1, h), Matrix.Rotation(a, 3, "Z").to_4x4(), "Spin_" + nm)
        for i in range(3 if nm == "Wheel" else 2):
            col_box("Col_%s_Spoke_%d" % (nm, i), (0, 0, z), (2 * R - w, 16, 14), Matrix.Rotation(math.tau * i / (6 if nm == "Wheel" else 4), 3, "Z").to_4x4(), "Spin_" + nm)


META = {"ao": 26.0, "budget": 60000}
