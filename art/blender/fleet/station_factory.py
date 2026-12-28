"""Fabricator: three assembly halls in line with saw-tooth skylights, a through-hall full of robot arms, a big
rotating print drum at the end, container yards."""

import math

from mathutils import Matrix, Vector

from .kit import MB, SHULL, SMETAL, BLACK, DARK, GREY, STEEL, WHITE, Row, col_box, col_cyl, rx, rz
from . import station_parts as sp
from .station_parts import (AMBER, ASH, CREAM, RUSTY, SLATE, antenna_farm, beacon, block, chimney, containers, crane, dock_m,
                            dock_s, fin, flood, lattice, pipe, tank)


def sawtooth(m, x0, x1, y0, y1, z, n, h=13.0):
    """Factory roof: glazed faces toward +Y, metal slopes behind."""
    d = (y1 - y0) / n
    for i in range(n):
        a, b = y0 + d * i, y0 + d * (i + 1) - 1.0
        m.prism([(a, z - 1), (b, z - 1), (b, z + h), (b - 2.5, z + h)], x0, x1, "X", 0.5, SHULL, SLATE)
        m.quad((x1 - 2, b + 0.12, z + 2.2), (x0 + 2, b + 0.12, z + 2.2), (x0 + 2, b + 0.12, z + h - 1.6), (x1 - 2, b + 0.12, z + h - 1.6), row=Row("win_big", h - 3.8))


def robot_arm(m, base, yaw, reach, tint=AMBER, flip=False):
    with m.at(base, Matrix.Rotation(math.radians(yaw), 3, "Z") @ (rx(180).to_3x3() if flip else Matrix.Identity(3))):
        m.cyl((0, 0, 0), (0, 0, 4), 4, 3.4, 12, mat=SMETAL, tint=DARK)
        m.box((0, 0, 6), (5, 5, 6), 0.8, SHULL, tint)
        e = Vector((0, reach * 0.35, 8 + reach * 0.45))
        m.beam((0, 0, 7), e, 3.0, 3.6, SHULL, tint, caps=True)
        m.cyl(e + Vector((-2.6, 0, 0)), e + Vector((2.6, 0, 0)), 2.4, n=10, mat=SMETAL, tint=DARK)
        t = Vector((0, reach, 6 + reach * 0.16))
        m.beam(e, t, 2.1, 2.5, SHULL, tint, caps=True)
        m.box(t, (3, 3, 3), 0.5, SMETAL, DARK)
        m.beam(t, t + Vector((0, 1.0, -5)), 0.9, mat=SMETAL, tint=STEEL)
        m.lamp(t + Vector((0, 1.2, -5.8)), (1.2, 1.2, 1.2), "white")


def build():
    sp.reset()
    m = MB("Core")
    # hall A (stores), hall C (finishing)
    for y, w, l, h, n, wins in ((-140, 104, 112, 74, 6, ("+x", "-y")), (158, 96, 104, 66, 6, ("-x", "+y"))):
        block(m, (0, y, 0), (w, l, h), CREAM, 2.6, (), 1)
        sawtooth(m, -w / 2 + 6, w / 2 - 6, y - l / 2 + 5, y + l / 2 - 5, h / 2, n)
        for s in (-1, 1):
            for i in range(6):                                   # external frames and cladding bands
                yy = y - l / 2 + 8 + (l - 16) * i / 5
                m.box((s * (w / 2 + 1.2), yy, -2), (4.2, 3.4, h + 2), 0.6, SMETAL, GREY)
            m.box((s * (w / 2 + 0.8), y, h / 2 - 9), (2.4, l - 10, 7), 0.5, SHULL, AMBER)
            for k in (-1, 1):
                p = s * (w / 2 + 0.25)
                zc = -6 + k * 9
                m.quad((p, y - s * (l / 2 - 6), zc - 4), (p, y + s * (l / 2 - 6), zc - 4), (p, y + s * (l / 2 - 6), zc + 4), (p, y - s * (l / 2 - 6), zc + 4),
                       row=Row("win_deck", 8))
        for s in (-1, 1):
            m.quad((s * (w / 2 - 8), y + s * (l / 2 + 0.2), 8), (-s * (w / 2 - 8), y + s * (l / 2 + 0.2), 8), (-s * (w / 2 - 8), y + s * (l / 2 + 0.2), 17),
                   (s * (w / 2 - 8), y + s * (l / 2 + 0.2), 17), row=Row("win_warm", 9))
    # hall B: open on both sides, lit work bays on a core wall
    m.box((0, 10, 45), (136, 128, 12), 2.2, SHULL, CREAM)
    m.box((0, 10, -45), (136, 128, 12), 2.2, SHULL, CREAM)
    m.box((0, 10, 0), (14, 124, 80), 1.0, SMETAL, GREY)
    for s in (-1, 1):
        for i in range(2):
            z = -30 + i * 38
            m.quad((s * 7.2, 10 - s * 58, z), (s * 7.2, 10 + s * 58, z), (s * 7.2, 10 + s * 58, z + 24), (s * 7.2, 10 - s * 58, z + 24), row=Row("bay", 24))
        for y in (-49, -20, 40, 69):
            m.box((s * 62, y, 0), (8, 6, 80), 1.2, SHULL, AMBER)
            m.beam((s * 62, y, 38), (s * 40, y, 38.5), 2.4, mat=SMETAL, caps=True)
        m.box((s * 38, 10, -0.5), (54, 118, 3), 0.6, SMETAL, DARK)                    # mid deck
        for i, y in enumerate((-36, 10, 54)):
            robot_arm(m, (s * 46, y, -39), 90 * s + 180 + i * 25 - 25, 24)
            robot_arm(m, (s * 24, y + 14, 1), 90 * -s + 180 + i * 30, 22, RUSTY if i == 1 else AMBER)
            robot_arm(m, (s * 34, y - 10, 38.6), 90 * s + i * 40, 20, AMBER, True)
        # work pieces on the lower and upper line
        m.box((s * 34, 28, -30), (18, 34, 10), 2.0, SHULL, ASH)
        m.box((s * 34, 28, -23), (10, 22, 6), 1.5, SMETAL, GREY)
        m.lathe([(0, 0), (0, 6), (4, 8), (16, 8), (20, 5), (26, 7.5), (26, 6.4), (18, 0)], 16, (s * 36, -30, -30), (0, 1, 0), SMETAL, STEEL)
        m.prism([(-9, -5), (9, -5), (9, 2), (3, 7), (-9, 7)], s * 36 - 6, s * 36 + 6, "X", 0.8, SHULL, RUSTY)
        m.box((s * 40, 44, 6.5), (22, 26, 9), 1.6, SHULL, SLATE)
        for y in (-42, -6, 30, 62):
            m.lamp((s * 38, y, 38.4), (24, 2.2, 0.6), "softwarm")
        m.stripes((s * 68.0, 10, 45), (0, s, 0), (0, 0, 1), 110, 7, 14, BLACK, off=0.1, mat=SHULL)
        m.text("FABRICATOR", (s * 68.0, 10, -45), (0, s, 0), (0, 0, 1), 7.5, lit="amber", off=0.25)
    # links between the halls: conveyor tunnels, trusses, pipes
    for y0, y1 in ((-86, -52), (72, 108)):
        for x in (-28, 28):
            m.box((x, (y0 + y1) / 2, 4), (15, y1 - y0 + 4, 14), 1.0, SHULL, ASH)
            for s in (-1, 1):
                p = x + s * 7.7
                m.quad((p, (y0 if s > 0 else y1), 3), (p, (y1 if s > 0 else y0), 3), (p, (y1 if s > 0 else y0), 7),
                       (p, (y0 if s > 0 else y1), 7), row=Row("win_cool", 4))
        for z in (-34, 34):
            m.truss((0, y0, z), (0, y1, z), 12, 12, 0.9, SMETAL, GREY)
        for x in (-10, 0, 10):
            pipe(m, [(x, y0 - 2, -18), (x, y1 + 2, -18)], 1.7, (RUSTY, STEEL, AMBER)[(x + 10) // 10])
    # power house under hall B, chimneys, radiators
    block(m, (0, 10, -68), (60, 84, 34), SLATE, 2.4, ("+x", "-x"), 1, "win_warm", 9)
    for s in (-1, 1):
        for y in (-14, 34):
            fin(m, (s * 28, y, -80), (s * 0.75, 0, -1), (0, 1, 0), 40, 58, WHITE, 9)
        tank(m, (s * 40, 48, -62), (s * 40, 92, -62), 10, (CREAM, AMBER)[s > 0], 2, 16)
        tank(m, (s * 40, -72, -62), (s * 40, -28, -62), 10, (AMBER, CREAM)[s > 0], 2, 16)
        for y in (-60, -40, 60, 80):
            m.beam((s * 40, y, -53), (s * 40, y, -48), 3, mat=SMETAL, tint=GREY)
    for i, (x, y, h) in enumerate(((-38, 52, 74), (-38, 30, 92), (-38, 8, 74))):
        chimney(m, (x, y, 50), 5.2, h)
        col_cyl("Col_Stack_%d" % i, (x, y, 50), (x, y, 50 + h), 6, 6)
    block(m, (34, 40, 64), (32, 44, 28), CREAM, 1.8, ("+x", "-x", "+y", "-y"), 2, "win_cool", 9)
    antenna_farm(m, (34, 48, 79), 11, 2, 36)
    crane(m, (24, -28, 51), 52, 34, 40, AMBER, 26)
    containers(m, (-22, -30, 51), 3, 1, 2, 8)
    # print drum on the far end: a slowly turning ring of heads around a hull section
    m.cyl((0, 208, 0), (0, 214, 0), 24, n=24, ch=1.5, mat=SMETAL, tint=GREY)
    c = Vector((0, 236, 0))
    spin = MB("Spin_PrintDrum", c, None, rx(-90))
    spin.lathe([(-9, 40), (-9, 50), (-6, 53), (6, 53), (9, 50), (9, 40)], 40, axis=(0, 0, 1), mat=SHULL, tint=AMBER, closed=True,
               segs=[None, None, (SMETAL, DARK), None, None, (SMETAL, GREY)])
    for i in range(8):
        with spin.at((0, 0, 0), rz(45 * i)):
            spin.box((36, 0, 0), (12, 7, 9), 1.0, SMETAL, DARK if i % 2 else AMBER)
            spin.beam((31, 0, 0), (25, 0, 0), 2.0, 2.0, SMETAL, STEEL)
            spin.lamp((24.4, 0, 0), (1.4, 2.6, 2.6), "blue" if i % 2 else "orange")
    for a in range(4):
        q = Matrix.Rotation(math.radians(45 + 90 * a), 3, "Y")
        m.beam(Vector((0, 206, 0)) + q @ Vector((40, 0, 0)), Vector((0, 232, 0)) + q @ Vector((57.5, 0, 0)), 5, mat=SMETAL, tint=GREY, caps=True)
        m.box(Vector((0, 238, 0)) + q @ Vector((57, 0, 0)), (6, 16, 9), 1.0, SHULL, CREAM, q)
        beacon(m, Vector((0, 247, 0)) + q @ Vector((57, 0, 0)), "amber", (0, 1, 0), 2.0)
    m.lathe([(0, 0), (0, 15), (8, 19), (24, 21), (24, 19), (12, 17), (12, 0)], 20, (0, 214, 0), (0, 1, 0), SMETAL, STEEL)
    for i in range(10):
        a = math.tau * i / 10
        m.beam((20 * math.cos(a), 236, 20 * math.sin(a)), (20.5 * math.cos(a), 252, 20.5 * math.sin(a)), 1.2, mat=SMETAL, tint=RUSTY)
    # container yard slung under hall A
    lattice(m, (-46, -140, -46), (46, -140, -46), 14, 16, 1.1, GREY, h=14)
    for x in (-30, 0, 30):
        containers(m, (x, -140, -54), 3, 3, 3, 20 + x, rot=rx(180).to_3x3())
    # docks
    dock_m(m, (-60, -140, 0), (-1, 0, 0), CREAM, AMBER)
    dock_m(m, (60, -140, 0), (1, 0, 0), CREAM, AMBER)
    for y in (138, 178):
        dock_s(m, (54, y, 0), (1, 0, 0), CREAM, AMBER)
    for p, n in (((0, -196, 30), (0, -1, 0)), ((0, -196, -30), (0, -1, 0)), ((66, 72, 45), (0, 1, 0)), ((-66, 72, 45), (0, 1, 0)), ((0, 10, -85), (0, 0, -1))):
        beacon(m, p, "red" if n[1] == 0 else "white", n, 2.4)
    for x, y, d in ((52, -54, (-0.4, 1, -0.2)), (-52, 74, (0.4, -1, -0.2)), (52, 74, (-0.4, -1, 0.3))):
        flood(m, (x, y, 36), d, 4)
    for n, c, s in (("Col_HallA", (0, -140, 4), (108, 114, 86)), ("Col_HallC", (0, 158, 4), (100, 106, 78)), ("Col_HallB_Roof", (0, 10, 45), (136, 128, 12)),
                    ("Col_HallB_Floor", (0, 10, -45), (136, 128, 12)), ("Col_HallB_Core", (0, 10, 0), (18, 124, 80)), ("Col_HallB_Deck", (0, 10, -0.5), (130, 118, 4)),
                    ("Col_Link_A", (0, -69, 0), (72, 36, 80)), ("Col_Link_C", (0, 90, 0), (72, 36, 80)), ("Col_Power", (0, 10, -68), (100, 160, 36)),
                    ("Col_Office", (34, 40, 66), (34, 46, 32)), ("Col_Yard", (0, -140, -62), (96, 70, 50)), ("Col_DrumHead", (0, 224, 0), (40, 56, 40))):
        col_box(n, c, s)
    for i in range(8):
        a = math.radians(45 * i)
        col_box("Col_Drum_%d" % i, (47 * math.cos(a), 236, 47 * math.sin(a)), (14, 19, 40), Matrix.Rotation(-a, 3, "Y").to_4x4(), "Spin_PrintDrum")


META = {"ao": 24.0, "budget": 60000}
