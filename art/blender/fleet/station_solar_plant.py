"""Solar plant: two 400 m lattice booms carrying tilted photovoltaic sails, a battery core between them."""

import math

from mathutils import Matrix, Vector

from .kit import MB, SHULL, SMETAL, DARK, GREY, WHITE, Row, col_box, col_cyl, rx, rz, transform_all
from . import station_parts as sp
from .station_parts import (AMBER, CREAM, SLATE, antenna_farm, beacon, big_dish, block, dock_m, dock_s, drum, fin, lattice,
                            pipe, solar_panel, tank)


def sail(m, x, s, idx):
    """Two 58 x 124 m arrays on a yoke, above and below the boom."""
    tilt = rx(42).to_3x3()
    m.box((x, 0, 0), (14, 22, 18), 1.6, SHULL, CREAM)
    m.cyl((x - s * 9, 0, 0), (x + s * 9, 0, 0), 6.5, n=12, mat=SMETAL, tint=DARK)
    with m.at((x, 0, 0), tilt):
        for d in (-1, 1):
            m.beam((0, d * 9, 0), (0, d * 146, 0), 3.4, mat=SMETAL, tint=GREY, caps=True)
            solar_panel(m, (0, d * 81, 2.4), 60, 128)
            for sx in (-1, 1):
                m.beam((0, d * 12, -1), (sx * 27, d * 30, 1.2), 1.3, mat=SMETAL, tint=GREY)
                m.beam((0, d * 60, -11), (0, d * 20, -2), 0.8, mat=SMETAL, tint=GREY)
            m.beam((0, d * 60, -11), (0, d * 125, -1), 0.8, mat=SMETAL, tint=GREY)
            m.beam((0, d * 60, -11), (0, d * 60, 0), 1.0, mat=SMETAL, tint=GREY)
        for d in (-1, 1):
            c = Vector((x, 0, 0)) + tilt @ Vector((0, d * 81, 2.4))
            col_box("Col_Sail_%02d%s" % (idx, "A" if d < 0 else "B"), c, (60, 132, 3), tilt.to_4x4())
        if idx % 2 == 0:
            beacon(m, (0, 147, 2), "red", (0, 1, 0), 2.2)
        else:
            beacon(m, (0, -147, 2), "red", (0, -1, 0), 2.2)


def build():
    sp.reset()
    m = MB("Core")
    # battery core: vertical spindle with a ring of storage cells
    drum(m, (0, 0, 0), (0, 0, 1), 34, 46, CREAM, ("win_warm", "win_cool"), 32, 8.0, 5)
    m.lathe([(22, 0), (22, 20), (26, 24), (62, 24), (66, 18), (92, 14), (96, 0)], 20, axis=(0, 0, 1), mat=SMETAL, tint=GREY)
    m.lathe([(-96, 0), (-92, 16), (-66, 20), (-62, 24), (-26, 24), (-22, 20), (-22, 0)], 20, axis=(0, 0, 1), mat=SMETAL, tint=GREY)
    for i in range(10):
        a = math.tau * i / 10
        c = Vector((math.cos(a), math.sin(a), 0)) * 31
        for z0, z1 in ((27, 61), (-61, -27)):
            tank(m, c + Vector((0, 0, z0)), c + Vector((0, 0, z1)), 7.6, CREAM if i % 2 else AMBER, 1, 12)
            with m.at(c + Vector((0, 0, (z0 + z1) / 2)), Matrix.Rotation(a, 3, "Z")):
                m.quad((7.75, -0.8, -10), (7.75, 0.8, -10), (7.75, 0.8, 10), (7.75, -0.8, 10), row="softcyan")
    # control tower and mast
    block(m, (0, 0, 104), (34, 34, 16), CREAM, 2.0, ("+x", "-x", "+y", "-y"), 1, "win_big", 7.0)
    m.box((0, 0, 115), (22, 22, 6), 1.2, SHULL, AMBER)
    m.truss((0, 0, 118), (0, 0, 172), 6, 7.5, 0.55, SMETAL, GREY)
    beacon(m, (0, 0, 172), "red", (0, 0, 1), 2.4)
    big_dish(m, (-13, -5, 122), (0.1, -0.7, 0.7), 11)
    antenna_farm(m, (8, 8, 119), 9, 3, 26)
    # inverters and radiators below
    block(m, (0, 0, -106), (40, 40, 20), SLATE, 2.0, ("+x", "-x"), 1, "win_cool", 7.0)
    for s in (-1, 1):
        for t in (-1, 1):
            fin(m, (s * 10, t * 19, -110), (0, t * 0.55, -1), (1, 0, 0), 17, 60, WHITE, 10)
    beacon(m, (0, 0, -116), "red", (0, 0, -1), 2.4)
    # booms
    for s in (-1, 1):
        lattice(m, (s * 30, 0, 0), (s * 436, 0, 0), 13, 18, 1.0, GREY, col_name="Col_Boom_%s" % ("L" if s < 0 else "R"))
        m.box((s * 38, 0, 0), (16, 26, 24), 2.0, SHULL, AMBER)
        for dz in (-3.2, 3.2):
            pipe(m, [(s * 44, dz, -4.6), (s * 425, dz, -4.6)], 0.9, AMBER if dz > 0 else GREY)
        for i in range(5):
            sail(m, s * (96 + i * 78), s, i + (5 if s > 0 else 0) + 1)
        m.box((s * 440, 0, 0), (12, 18, 18), 1.5, SHULL, AMBER)
        beacon(m, (s * 446, 0, 0), "white", (s, 0, 0), 2.6)
        m.quad((s * 46.2, -s * 9, 4), (s * 46.2, s * 9, 4), (s * 46.2, s * 9, 9), (s * 46.2, -s * 9, 9), row=Row("strip", 5))
    # docks: small ones forward, medium berth aft, on necks clear of the sails
    for x in (-22, 22):
        m.box((x, 42, -3), (16, 26, 14), 1.5, SMETAL, GREY)
        dock_s(m, (x, 52, 0), (0, 1, 0))
    m.box((0, -48, 0), (30, 40, 22), 2.0, SMETAL, GREY)
    dock_m(m, (0, -66, 0), (0, -1, 0))
    m.text("SOLAR", (0, -11.0, 115), (1, 0, 0), (0, 0, 1), 4.5, lit="amber", off=0.3)
    m.text("SOLAR", (0, 11.0, 115), (-1, 0, 0), (0, 0, 1), 4.5, lit="amber", off=0.3)
    col_cyl("Col_Core", (0, 0, -28), (0, 0, 28), 36)
    col_cyl("Col_Cells_Top", (0, 0, 28), (0, 0, 96), 39)
    col_cyl("Col_Cells_Bottom", (0, 0, -96), (0, 0, -28), 39)
    col_box("Col_Tower", (0, 0, 108), (36, 36, 26))
    col_box("Col_Inverter", (0, 0, -130), (42, 42, 66))
    col_box("Col_Neck_S", (0, 42, -3), (60, 26, 16))
    col_box("Col_Neck_M", (0, -48, 0), (30, 40, 22))
    transform_all(rz(90))        # arrays face starboard and up, where the game's sun is


META = {"ao": 22.0, "budget": 60000}
