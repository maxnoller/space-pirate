"""Cockpit node: tub with frames and wiring, seat with harness, instrument panel with MFDs and hood,
HUD combiner, side consoles with switches, throttle, stick, pedals, rear bulkhead."""

import math

import bmesh
from mathutils import Matrix, Vector

from .common import (CANOPY_C, TAU, bm_new, box, build, cylinder, egg_point, lathe, loft, surface_z, tube_along)
from .hull import CTX

# Screen atlas cells (u0, v0, u1, v1) in the 3x3 grid of the generated Screen_Atlas (see texturing.py)
C = 1.0 / 3.0


def cell(cx, cy, inset=0.0):
    return (cx * C + inset, cy * C + inset, (cx + 1) * C - inset, (cy + 1) * C - inset)


CELLS = {
    "pfd": cell(0, 2), "radar": cell(1, 2), "engine": cell(2, 2),
    "systems": cell(0, 1), "nav": cell(1, 1), "gauge": cell(2, 1),
    "amber": (0.02, 0.02, 0.06, 0.06), "red": (0.10, 0.02, 0.14, 0.06), "green": (0.18, 0.02, 0.22, 0.06),
    "white": (0.26, 0.02, 0.30, 0.06), "labels": cell(1, 0), "warn": cell(2, 0),
}


def screen_quad(bm, center, w, h, matrix, rect):
    """Quad facing local -Y (toward the pilot) with atlas UVs written into the UVMap layer."""
    uv = bm.loops.layers.uv.get("UVMap") or bm.loops.layers.uv.new("UVMap")
    u0, v0, u1, v1 = rect
    corners = [(-w / 2, -h / 2, u0, v0), (w / 2, -h / 2, u1, v0), (w / 2, h / 2, u1, v1), (-w / 2, h / 2, u0, v1)]
    m3 = matrix.to_3x3()
    vs = [bm.verts.new(center + m3 @ Vector((x, 0, z))) for (x, z, _, _) in corners]
    f = bm.faces.new(vs)
    for loop, (_, _, u, v) in zip(f.loops, corners):
        loop[uv].uv = (u, v)
    return f


def build_tub():
    bvh = CTX["bvh"]
    K = 56
    floor_z = -0.38
    rim = []
    for k in range(K):
        t = -math.pi / 2 + math.tau * k / K
        p = egg_point(t, -0.02)
        rim.append((p, surface_z(bvh, *egg_point(t, 0.0)) - 0.12))
    levels = 8
    rings = []
    for l in range(levels + 1):
        a = (math.pi / 2) * l / levels
        s = math.cos(a) ** 0.35 if l < levels else 0.25
        rings.append([Vector((CANOPY_C.x + (p.x - CANOPY_C.x) * s, CANOPY_C.y + (p.y - CANOPY_C.y) * s,
                              zr + (floor_z - zr) * math.sin(a))) for (p, zr) in rim])
    uvs = []
    for r in rings:
        acc = [0.0]
        for i in range(1, K + 1):
            acc.append(acc[-1] + (r[i % K] - r[i - 1]).length)
        depth = rings[0][0].z - r[0].z
        uvs.append([(a, -r[i % K].z) for i, a in enumerate(acc)])
    bm = bm_new()
    loft(bm, rings, uvs, cap_end="fill")
    build("Tub", bm, "Cockpit", "cockpit", "tub", subsurf=1)
    CTX["tub_rings"] = rings

    # structural frames (ribs) inside the walls + wiring runs with clips
    bm = bm_new()
    for y in (-0.15, 0.25, 0.70, 1.15):
        pts = []
        for r in rings[:-1]:
            best = min(r, key=lambda p: abs(p.y - y) + (0 if p.x > 0 else 9))
            pts.append(Vector((best.x - 0.025, y, best.z)))
        side = pts
        mirror = [Vector((-p.x, p.y, p.z)) for p in reversed(side)]
        path = mirror + side
        tube_along(bm, path, 0.018, N=4, sx=1.8)
    build("Ribs", bm, "Cockpit", "cockpit", "frame", uv="box", sharp=40)

    bm = bm_new()
    for sx in (1, -1):
        for (zoff, r) in ((0.30, 0.011), (0.26, 0.008), (0.20, 0.013)):
            pts = []
            for k in range(14):
                y = -0.25 + 1.45 * k / 13
                ring = rings[1]
                best = min(ring, key=lambda p: abs(p.y - y) + (0 if p.x * sx > 0 else 9))
                pts.append(Vector((best.x - sx * 0.05, y, zoff + 0.015 * math.sin(k * 1.7))))
            tube_along(bm, pts, r, N=6, cap=True)
            for k in range(2, 13, 4):
                box(bm, pts[k], (0.03, 0.025, 0.04))
    build("Wiring", bm, "Cockpit", "cockpit", "wiring", uv="box", sharp=50)


def build_seat():
    bm = bm_new()
    tilt = Matrix.Rotation(math.radians(14), 4, "X")
    box(bm, Vector((0, 0.38, 0.12)), (0.50, 0.52, 0.11))                         # cushion
    box(bm, Vector((0, 0.06, 0.54)), (0.50, 0.11, 0.78), matrix=tilt)           # back cushion
    box(bm, Vector((0, -0.05, 1.04)), (0.30, 0.12, 0.22), matrix=tilt)          # headrest
    for sx in (1, -1):
        box(bm, Vector((sx * 0.17, -0.03, 1.04)), (0.06, 0.16, 0.20), matrix=tilt @ Matrix.Rotation(sx * 0.35, 4, "Z"))
    build("SeatCushions", bm, "Cockpit", "cockpit", "seat", uv="box", bevel=(0.035, 3, 40), weighted=True)

    bm = bm_new()
    for sx in (1, -1):
        box(bm, Vector((sx * 0.29, 0.25, 0.36)), (0.05, 0.52, 0.60), matrix=tilt)   # side frames
        box(bm, Vector((sx * 0.27, 0.40, 0.20)), (0.05, 0.50, 0.10))
        cylinder(bm, (sx * 0.30, -0.12, -0.30), (sx * 0.30, -0.02, 1.10), 0.022, N=8)  # rails
    box(bm, Vector((0, 0.30, -0.08)), (0.40, 0.55, 0.30))                      # seat bucket base
    box(bm, Vector((0, -0.10, 0.60)), (0.42, 0.06, 0.95), matrix=tilt)        # back shell
    build("SeatFrame", bm, "Cockpit", "cockpit", "seatframe", uv="box", bevel=(0.01, 2, 40), weighted=True)

    # harness: shoulder straps over the back cushion, lap belts, buckle
    bm = bm_new()
    for sx in (1, -1):
        pts = [Vector((sx * 0.09, -0.02, 1.00)), Vector((sx * 0.10, 0.06, 0.86)), Vector((sx * 0.10, 0.12, 0.60)),
               Vector((sx * 0.07, 0.16, 0.35)), Vector((sx * 0.03, 0.30, 0.22))]
        tube_along(bm, pts, 0.026, N=4, sx=0.22)
        lap = [Vector((sx * 0.25, 0.22, 0.20)), Vector((sx * 0.18, 0.38, 0.19)), Vector((sx * 0.05, 0.50, 0.19))]
        tube_along(bm, lap, 0.025, N=4, sx=0.25)
    tube_along(bm, [Vector((0, 0.62, 0.05)), Vector((0, 0.58, 0.15)), Vector((0, 0.52, 0.19))], 0.025, N=4, sx=0.25)
    build("Harness", bm, "Cockpit", "cockpit", "strap", uv="box", sharp=50)
    bm = bm_new()
    box(bm, Vector((0, 0.50, 0.205)), (0.09, 0.07, 0.03))
    cylinder(bm, (0, 0.50, 0.21), (0, 0.50, 0.235), 0.03, N=12)
    build("Buckle", bm, "Cockpit", "metal", "metal", uv="box", bevel=(0.004, 2, 40), sharp=40)
    # ejection handle (yellow/black loop on the seat front)
    bm = bm_new()
    pts = [Vector((-0.09, 0.66, 0.08)), Vector((-0.09, 0.70, 0.13)), Vector((0.0, 0.715, 0.15)),
           Vector((0.09, 0.70, 0.13)), Vector((0.09, 0.66, 0.08))]
    tube_along(bm, pts, 0.014, N=8)
    build("EjectHandle", bm, "Cockpit", "cockpit", "yellow", uv="box", sharp=50)


def build_panel():
    tilt = Matrix.Rotation(math.radians(-24), 4, "X")
    pc = Vector((0, 1.10, 0.61))
    bm = bm_new()
    box(bm, pc, (0.80, 0.10, 0.30), matrix=tilt)                                 # panel face
    box(bm, Vector((0, 1.24, 0.45)), (0.72, 0.28, 0.46))                         # body
    box(bm, Vector((0, 1.30, -0.05)), (0.36, 0.40, 0.42))                        # pedestal
    for sx in (1, -1):
        box(bm, Vector((sx * 0.43, 0.58, 0.23)), (0.15, 0.90, 0.14))            # side consoles
        box(bm, Vector((sx * 0.50, 0.55, 0.45)), (0.04, 0.95, 0.30))            # side wall panels
    box(bm, Vector((0, -0.30, 0.45)), (0.80, 0.08, 0.70))                       # rear bulkhead
    build("PanelBody", bm, "Cockpit", "cockpit", "panel", uv="box", bevel=(0.01, 2, 40), weighted=True)

    # hood / glare shield: rounded lip
    bm = bm_new()
    prof = [(1.36, 0.79), (1.04, 0.79), (1.005, 0.775), (1.00, 0.75), (1.02, 0.74), (1.36, 0.74)]
    rings = []
    for x in (-0.38, -0.34, 0.34, 0.38):
        drop = 0.02 if abs(x) > 0.35 else 0.0
        # taper toward the front so the hood stays inside the canopy opening
        rings.append([Vector((x * (1 - 0.45 * max(0.0, (y - 1.0) / 0.36)), y, z - drop)) for (y, z) in prof])
    uvs = [[(r[0].x, float(i) * 0.05) for i in range(len(prof) + 1)] for r in rings]
    loft(bm, rings, uvs, cap_start="fill", cap_end="fill")
    build("Hood", bm, "Cockpit", "cockpit", "hood", uv="box", bevel=(0.006, 2, 40), weighted=True)

    # MFD bezels and buttons
    face_n = tilt @ Vector((0, -1, 0))
    surf = pc + face_n * 0.051
    mfds = [(-0.265, 0.0, 0.20, 0.17, "radar"), (0.0, 0.01, 0.22, 0.18, "pfd"), (0.265, 0.0, 0.20, 0.17, "engine")]
    bm = bm_new()
    for (sx, sz, w, h, _) in mfds:
        c = surf + tilt @ Vector((sx, 0, sz))
        box(bm, c + face_n * 0.008, (w + 0.05, 0.016, h + 0.05), matrix=tilt)
        for k in range(5):
            for side in (-1, 1):
                bc = c + tilt @ Vector((side * (w / 2 + 0.017), 0, -h / 2 + h * (k + 0.5) / 5)) + face_n * 0.02
                box(bm, bc, (0.012, 0.010, 0.016), matrix=tilt)
        for k in range(4):
            bc = c + tilt @ Vector((-w / 2 + w * (k + 0.5) / 4, 0, -h / 2 - 0.017)) + face_n * 0.02
            box(bm, bc, (0.022, 0.010, 0.010), matrix=tilt)
    # standby gauge housing + warning light rows (centre, under the hood lip)
    box(bm, Vector((0, 1.03, 0.72)), (0.50, 0.03, 0.035))
    build("Bezels", bm, "Cockpit", "cockpit", "bezel", uv="box", bevel=(0.003, 1, 40), sharp=40)

    bm = bm_new()
    for (sx, sz, w, h, cellname) in mfds:
        c = surf + tilt @ Vector((sx, 0, sz)) + face_n * 0.0165
        screen_quad(bm, c, w, h, tilt, CELLS[cellname])
    for k in range(8):
        col = ("amber", "green", "green", "red", "green", "amber", "green", "white")[k]
        c = Vector((-0.20 + 0.057 * k, 1.0145, 0.72))
        screen_quad(bm, c, 0.04, 0.018, Matrix.Identity(4), CELLS[col])
    build("Screens", bm, "Cockpit", None, "screen", material="Screen_Glow", smooth=False)

    # HUD combiner on thin posts above the hood
    bm = bm_new()
    hud = Matrix.Rotation(math.radians(-22), 4, "X")
    box(bm, Vector((0, 1.10, 0.885)), (0.17, 0.006, 0.105), matrix=hud)
    build("HUDGlass", bm, "Cockpit", None, "glass", material="Canopy_Glass", smooth=False)
    bm = bm_new()
    for sx in (1, -1):
        cylinder(bm, (sx * 0.088, 1.13, 0.79), (sx * 0.092, 1.11, 0.935), 0.006, N=6)
    box(bm, Vector((0, 1.13, 0.795)), (0.20, 0.05, 0.012))
    build("HUDFrame", bm, "Cockpit", "metal", "metal", uv="box", sharp=40)


def toggle(bm, c, up=Vector((0, 0, 1)), tilt=0.35):
    box(bm, c, (0.018, 0.018, 0.006))
    d = (Matrix.Rotation(tilt, 4, "X") @ up).normalized()
    cylinder(bm, c, c + d * 0.028, 0.0035, 0.0025, N=6)


def build_consoles():
    bm = bm_new()
    yel = bm_new()
    for sx in (1, -1):
        top = 0.30
        # switch rows (aft part of the console)
        for row in range(3):
            for col in range(4):
                c = Vector((sx * (0.38 + 0.033 * col), 0.20 + 0.07 * row, top + 0.003))
                toggle(bm, c)
        # rotary knobs
        for k in range(3):
            c = Vector((sx * 0.45, 0.48 + 0.06 * k, top))
            cylinder(bm, c, c + Vector((0, 0, 0.022)), 0.014, 0.012, N=10)
            box(bm, c + Vector((0, 0, 0.024)), (0.004, 0.02, 0.004))
        # side wall: circuit breakers
        for row in range(3):
            for col in range(7):
                c = Vector((sx * 0.478, 0.30 + 0.045 * col, 0.48 + 0.045 * row))
                cylinder(bm, c, c + Vector((-sx * 0.015, 0, 0)), 0.007, N=6)
        # guarded master switch (yellow guard)
        c = Vector((sx * 0.40, 0.88, top + 0.003))
        toggle(bm, c)
        box(yel, c + Vector((0, 0, 0.018)), (0.03, 0.035, 0.003))
        box(yel, c + Vector((sx * 0.016, 0, 0.009)), (0.003, 0.035, 0.018))
        box(yel, c + Vector((-sx * 0.016, 0, 0.009)), (0.003, 0.035, 0.018))
    # right console keypad + small screen housing
    for r in range(4):
        for cidx in range(3):
            c = Vector((0.40 + 0.025 * cidx, 0.66 + 0.025 * r, 0.303))
            box(bm, c, (0.019, 0.019, 0.008))
    # canopy latch handles on the inner sills
    for sx in (1, -1):
        tube_along(yel, [Vector((sx * 0.50, 0.10, 0.66)), Vector((sx * 0.47, 0.13, 0.69)),
                         Vector((sx * 0.47, 0.27, 0.69)), Vector((sx * 0.50, 0.30, 0.66))], 0.011, N=6)
    build("Switches", bm, "Cockpit", "metal", "switch", uv="box", sharp=40)
    build("YellowBits", yel, "Cockpit", "cockpit", "yellow", uv="box", sharp=40)

    # throttle quadrant (left console)
    bm = bm_new()
    box(bm, Vector((-0.43, 0.62, 0.305)), (0.09, 0.30, 0.012))
    box(bm, Vector((-0.43, 0.62, 0.31)), (0.012, 0.26, 0.012))
    piv = Vector((-0.43, 0.58, 0.31))
    arm_top = piv + Vector((0.0, 0.06, 0.16))
    cylinder(bm, piv, arm_top, 0.012, 0.010, N=8)
    tg = bm_new()
    lathe(tg, [(0.0, 0.0), (0.0, 0.030), (0.05, 0.034), (0.10, 0.028), (0.12, 0.0)], 12, zc=0.0)
    bmesh.ops.transform(tg, matrix=Matrix.Translation(arm_top + Vector((0.0, -0.05, 0.0)))
                        @ Matrix.Rotation(math.radians(-60), 4, "X"), verts=tg.verts)
    build("ThrottleGrip", tg, "Cockpit", "cockpit", "grip", uv="box", subsurf=1)
    for k in range(3):
        box(bm, arm_top + Vector((0.025, -0.02 + 0.025 * k, 0.03)), (0.012, 0.012, 0.012))
    # flight stick: bellows boot, shaft, grip, trigger, hat
    base = Vector((0, 0.90, -0.20))
    prof = [(0.0, 0.10)]
    for k in range(1, 9):
        prof.append((0.02 * k, 0.085 - 0.004 * k + (0.012 if k % 2 else 0.0)))
    prof.append((0.18, 0.0))
    boot = bm_new()
    lathe(boot, prof, 16)
    bmesh.ops.transform(boot, matrix=Matrix.Translation(base) @ Matrix.Rotation(math.radians(-90), 4, "X"),
                        verts=boot.verts)
    build("StickBoot", boot, "Cockpit", "cockpit", "boot", uv="box", sharp=60)
    cylinder(bm, base, base + Vector((0, -0.06, 0.42)), 0.017, 0.015, N=10)
    gtop = base + Vector((0, -0.06, 0.42))
    grip = bm_new()
    lathe(grip, [(0.0, 0.0), (0.0, 0.026), (0.05, 0.033), (0.10, 0.030), (0.13, 0.034), (0.15, 0.026), (0.16, 0.0)], 12)
    bmesh.ops.transform(grip, matrix=Matrix.Translation(gtop) @ Matrix.Rotation(math.radians(-80), 4, "X"),
                        verts=grip.verts)
    build("StickGrip", grip, "Cockpit", "cockpit", "grip", uv="box", subsurf=1)
    box(bm, gtop + Vector((0, 0.035, 0.06)), (0.014, 0.02, 0.03))                   # trigger
    cylinder(bm, gtop + Vector((0, 0.0, 0.155)), gtop + Vector((0, 0.0, 0.175)), 0.008, N=8)  # hat
    box(bm, gtop + Vector((0.02, -0.01, 0.14)), (0.012, 0.012, 0.012))
    # rudder pedals
    for sx in (1, -1):
        box(bm, Vector((sx * 0.14, 1.38, -0.22)), (0.11, 0.03, 0.18), matrix=Matrix.Rotation(math.radians(-20), 4, "X"))
        cylinder(bm, (sx * 0.14, 1.45, -0.32), (sx * 0.14, 1.40, -0.22), 0.012, N=6)
    build("Controls", bm, "Cockpit", "metal", "metal", uv="box", bevel=(0.003, 1, 40), sharp=40)


def build_all():
    build_tub()
    build_seat()
    build_panel()
    build_consoles()
