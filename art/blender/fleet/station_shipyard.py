"""Shipyard: a 560 m cage of hexagonal gantry frames with a half-plated freighter hull inside, cranes and an office slab."""

from mathutils import Vector

from .kit import MB, SHULL, SMETAL, BLACK, DARK, GREY, STEEL, WHITE, col, col_box
from . import station_parts as sp
from .station_parts import (AMBER, ASH, CREAM, RUSTY, SLATE, antenna_farm, beacon, big_dish, block, containers, crane, dock_m,
                            dock_s, fin, flood, frame_to, pipe, tank)

PRIMER = col(0.47, 0.30, 0.22)
HEX = [(118, 0), (72, 92), (-72, 92), (-118, 0), (-72, -92), (72, -92)]
YS = [-252 + 72 * i for i in range(8)]


def cage(m):
    for j, y in enumerate(YS):
        end = j in (0, len(YS) - 1)
        for i in range(6):
            a, b = Vector((HEX[i][0], y, HEX[i][1])), Vector((HEX[(i + 1) % 6][0], y, HEX[(i + 1) % 6][1]))
            q = frame_to((0, 1, 0), (-(b - a).z, 0, (b - a).x))      # local X along the member
            L = (b - a).length
            m.box((a + b) / 2, (L - 14, 9 if end else 7, 11 if end else 8.5), 1.2, SHULL, AMBER if end else CREAM, q)
            m.box(a, (19, 13, 19), 2.4, SMETAL, GREY)
            col_box("Col_Frame_%d_%d" % (j, i), (a + b) / 2, (L + 6, 9, 11), q.to_4x4())
            if not end and i in (0, 1, 3, 4):       # work lights look at the hull
                p = a * 0.90 + b * 0.10
                flood(m, (p.x * 0.93, y, p.z * 0.93), (-p.x, 0, -p.z), 4.0)
        for (x, z) in ((118, 0), (-118, 0)):
            if end:
                beacon(m, (x, y + (8 if y > 0 else -8), z), "red", (0, 1 if y > 0 else -1, 0), 3.0)
    for i, (x, z) in enumerate(HEX):
        m.truss((x, YS[0], z), (x, YS[-1], z), 11, 18, 1.0, SMETAL, GREY)
        col_box("Col_Rail_%d" % i, (x, 0, z), (12, YS[-1] - YS[0], 12))
    # cladding panels on part of the cage: shade roof and a lit service gallery
    for y in (YS[0] + 36, YS[1] + 36, YS[2] + 36):
        m.box((0, y, 98), (118, 60, 3), 0.6, SHULL, SLATE)
        for x in (-40, 0, 40):
            m.beam((x, y - 30, 100), (x, y + 30, 100), 2, mat=SMETAL, tint=GREY)
    col_box("Col_Roof", (0, YS[1] + 36, 98), (118, 206, 4))


def hull_section(y):
    """Half width, half height of the ship under construction along y (-170 stern .. +180 bow)."""
    t = (y + 170) / 350
    w = 34 * min(1, 0.72 + 1.6 * t) * (1 - max(0, t - 0.62) ** 2 * 4.2)
    h = 27 * min(1, 0.80 + 1.2 * t) * (1 - max(0, t - 0.66) ** 2 * 3.2)
    return max(w, 7), max(h, 6)


def section(y, k=1.0):
    w, h = hull_section(y)
    w, h = w * k, h * k
    c = 0.42
    return [Vector(p) for p in ((w, y, -h * (1 - c)), (w, y, h * (1 - c)), (w * 0.62, y, h), (-w * 0.62, y, h), (-w, y, h * (1 - c)),
                                (-w, y, -h * (1 - c)), (-w * 0.55, y, -h), (w * 0.55, y, -h))]


def ship(m):
    # plated stern, partly plated midships, bare ribs at the bow
    ys = [-170, -140, -105, -70, -35, 0]
    m.loft([section(y) for y in ys], SHULL, PRIMER, 0.0)
    m.box((0, -120, 30), (34, 62, 12), 2, SHULL, ASH, top=(0.8, 0.9))
    m.box((0, -128, 41), (22, 30, 12), 1.6, SHULL, PRIMER, top=(0.8, 0.8))
    for x, z, r in ((-17, 0, 10), (17, 0, 10), (0, 12, 7.5), (0, -12, 7.5)):
        m.lathe([(0, 0), (0, r * 0.8), (8, r), (20, r * 1.1), (20, r * 0.95), (6, r * 0.6), (6, 0)], 18, (x, -168, z), (0, -1, 0), SMETAL, STEEL)
    ribs = list(range(0, 181, 12))
    for y in ribs:
        s = section(y)
        for i in range(8):
            m.beam(s[i], s[(i + 1) % 8], 1.6, 2.2, SMETAL, RUSTY if y % 24 else AMBER, up=(0, 1, 0))
    for i in range(8):                                  # stringers
        for a, b in zip(ribs, ribs[1:]):
            m.beam(section(a)[i], section(b)[i], 1.5, mat=SMETAL, tint=RUSTY)
    # loose plates already hung on the ribs
    for (y0, y1, i) in ((0, 24, 0), (0, 48, 2), (0, 36, 4), (24, 60, 0), (36, 60, 6), (0, 24, 6), (48, 84, 2), (0, 36, 5), (60, 96, 0), (96, 120, 1), (108, 132, 4)):
        a, b = section(y0, 1.025), section(y1, 1.025)
        j = (i + 1) % 8
        m.quad(a[i], b[i], b[j], a[j], SHULL, (PRIMER, ASH, SLATE)[(y0 // 12 + i) % 3], two_sided=True)
    m.beam((0, 0, -12), (0, 178, -4), 5, 7, SMETAL, AMBER, caps=True)          # keel
    for y in (22, 58, 94):
        w, h = hull_section(y)
        m.box((0, y, -h * 0.1), (w * 1.1, 16, h * 0.9), 1.5, SHULL, (ASH, SLATE, CREAM)[y % 3])
        m.lamp((0, y + 8.3, 2), (w * 0.8, 0.4, 1.2), "softwarm")
    for p in ((25, 60, 24), (-30, 24, 12), (10, 120, 17), (-14, 150, -8), (31, 96, -6), (-20, -2, 26)):      # welding
        m.bulb(p, 1.3, "white", 6)
    for y in (-130, -58, 14, 86, 158):                 # cradle struts to the cage
        for s in (-1, 1):
            w, h = hull_section(y)
            m.beam((s * w * 0.6, y, -h * 0.9), (s * 72, y, -86), 3.0, mat=SMETAL, tint=GREY, caps=True)
            m.beam((s * w * 0.9, y, h * 0.2), (s * 114, y, 0), 2.0, mat=SMETAL, tint=GREY)
            m.box((s * w * 0.62, y, -h * 0.92), (9, 9, 6), 1, SHULL, AMBER)


def build():
    sp.reset()
    m = MB("Core")
    cage(m)
    ship(m)
    # travelling gantry over the hull, jib cranes on the rails
    for y in (66, 128):
        m.truss((-72, y, 84), (72, y, 84), 9, 12, 0.9, SMETAL, AMBER)
        m.box((14 if y < 100 else -20, y, 75), (13, 13, 10), 1.4, SHULL, CREAM)
        x = 14 if y < 100 else -20
        m.beam((x, y, 70), (x, y, 36), 0.8, mat=SMETAL, tint=STEEL)
        m.box((x, y, 34), (22, 14, 2.4), 0.4, SHULL, PRIMER)
    for x, y, yaw in ((88, -72, 100), (-88, 0, -80), (88, 72, 75), (-88, 144, -110)):
        crane(m, (x, y, -84 + 20), 52, 40, yaw, AMBER, 16)
        m.beam((x, y, -64), (x * 0.92, y, -86), 5, mat=SMETAL, tint=GREY, caps=True)
    # office and stores slab on the starboard rail
    block(m, (146, -36, 0), (36, 190, 44), CREAM, 2.6, ("+x",), 3, "win_deck", 11)
    block(m, (146, -86, 36), (30, 58, 28), CREAM, 2.0, ("+x", "-x", "+y", "-y"), 2, "win_cool", 9)
    m.box((146, -86, 53), (22, 44, 6), 1.4, SHULL, AMBER)
    antenna_farm(m, (146, -100, 56), 11, 4, 38)
    big_dish(m, (146, -72, 64), (0.8, 0.3, 0.6), 12)
    m.box((146, -72, 58), (6, 6, 8), 0.8, SMETAL, DARK)
    for y in (10, 38):
        tank(m, (150, y - 11, 32), (150, y + 11, 32), 10, ASH, 1, 14)
    m.box((164.4, 4, 13), (1.2, 92, 14), 0.4, SMETAL, BLACK)
    m.text("DRYDOCK", (165.0, 4, 13), (0, 1, 0), (0, 0, 1), 10, lit="cyan", off=0.3)
    for s in (-1, 1):
        fin(m, (150, -36 + s * 60, -20), (0.5, 0, -1), (0, 1, 0), 54, 56, WHITE, 9)
    pipe(m, [(128, -120, -12), (128, 160, -12)], 2.2, RUSTY)
    pipe(m, [(128, -120, -18), (128, 220, -18)], 1.6, STEEL)
    # part stores on the port side
    m.box((-140, 20, -6), (30, 170, 6), 1.2, SHULL, SLATE)
    for y in (-40, 20, 78):
        containers(m, (-140, y, -3), 3, 2, 2, 11 + y)
    for y in (-50, 20, 90):
        m.beam((-128, y, -8), (-112, y, 0), 5, mat=SMETAL, tint=GREY, caps=True)
        m.box((-128, y, -5), (30, 8, 8), 1, SMETAL, GREY)
    # docks: small ones on the office block, medium berths on both flanks at the stern end
    for y in (-108, -68):
        dock_s(m, (164, y, -4), (1, 0, 0), CREAM, AMBER)
    m.box((136, 122, 0), (28, 40, 30), 2.0, SMETAL, GREY)
    dock_m(m, (150, 122, 0), (1, 0, 0), CREAM, AMBER)
    m.box((-134, -130, 0), (24, 40, 30), 2.0, SMETAL, GREY)
    dock_m(m, (-146, -130, 0), (-1, 0, 0), CREAM, AMBER)
    beacon(m, (0, YS[-1], 98), "red", (0, 0, 1), 3.0, mast=12)
    beacon(m, (0, YS[0], 98), "red", (0, 0, 1), 3.0, mast=12)
    beacon(m, (0, YS[-1], -98), "white", (0, 0, -1), 3.0)
    beacon(m, (0, YS[0], -98), "white", (0, 0, -1), 3.0)
    col_box("Col_Office", (146, -36, 0), (38, 190, 46))
    col_box("Col_Office_Top", (146, -60, 40), (32, 120, 34))
    col_box("Col_Stores", (-140, 20, 2), (34, 172, 24))
    col_box("Col_Neck_L", (-134, -130, 0), (24, 40, 30))
    col_box("Col_Neck_R", (136, 122, 0), (28, 40, 30))
    col_box("Col_Hull_Stern", (0, -92, 0), (68, 196, 56))
    col_box("Col_Hull_Mid", (0, 70, 0), (66, 130, 52))
    col_box("Col_Hull_Bow", (0, 158, 0), (40, 46, 36))


META = {"ao": 26.0, "budget": 60000}
