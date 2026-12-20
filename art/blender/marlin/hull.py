"""Hull node: fuselage, canopy collar/frame, gun, engine, tail and mechanical details. Also Canopy."""

import math

import bmesh
from mathutils import Matrix, Vector
from mathutils.bvhtree import BVHTree

from .common import (CANOPY_AX, CANOPY_AY_B, CANOPY_AY_F, CANOPY_C, CANOPY_H, ENGINE_SHIFT, ENGINE_Z, GUN_Z,
                     MUZZLE_Y, NOSE_Y, NOZZLE_Y, TAU, bm_new, box, build, cylinder, egg_norm, egg_point,
                     lathe, loft, mesh_object, plate, register, resample, ring_arc_uvs, section_ring, spow,
                     surface_hit, surface_z, tube_along, airfoil, uvl, planar_uv)

S = ENGINE_SHIFT

# y, half width, z top, z bottom, z belt, exponent, ridge, keel
FUSE_STATIONS = [
    (NOSE_Y, 0.020, 0.125, 0.075, 0.100, 1.4, 0.000, 0.00),
    (5.45, 0.130, 0.165, 0.030, 0.100, 1.3, 0.012, 0.00),
    (4.70, 0.300, 0.225, -0.045, 0.090, 1.3, 0.035, 0.01),
    (3.80, 0.460, 0.285, -0.120, 0.080, 1.4, 0.050, 0.02),
    (2.90, 0.590, 0.365, -0.240, 0.070, 1.6, 0.050, 0.03),
    (2.10, 0.720, 0.470, -0.400, 0.060, 2.0, 0.030, 0.04),
    (1.40, 0.830, 0.610, -0.560, 0.050, 2.4, 0.000, 0.04),
    (0.60, 0.880, 0.700, -0.680, 0.040, 2.6, 0.000, 0.03),
    (-0.20, 0.880, 0.740, -0.700, 0.040, 2.6, 0.000, 0.02),
    (-0.90, 0.780, 0.760, -0.620, 0.040, 2.5, 0.050, 0.00),
    (-1.60, 0.580, 0.580, -0.480, 0.030, 2.3, 0.040, 0.00),
    (-2.20, 0.480, 0.460, -0.420, 0.030, 2.2, 0.020, 0.00),
]

CTX = {}   # shared build data (bvh of the fuselage, canopy top ...)


# ---------------------------------------------------------------------------
def build_fuselage():
    N = 48
    rows = resample(FUSE_STATIONS, 5)
    rings = [section_ring(r[0], r[1], r[2], r[3], r[4], r[5], N, ridge=r[6], keel=r[7]) for r in rows]
    rings.reverse()  # tail -> nose
    uvs = [ring_arc_uvs(ring, ring[0].y, N // 2) for ring in rings]
    bm = bm_new()
    loft(bm, rings, uvs, cap_start="fill", cap_end=Vector((0, NOSE_Y + 0.07, 0.10)))
    bmesh.ops.recalc_face_normals(bm, faces=bm.faces)
    bvh = BVHTree.FromBMesh(bm)
    CTX["bvh"] = bvh
    kill = [f for f in bm.faces if egg_norm(*f.calc_center_median().xy) < 1.0 and f.calc_center_median().z > 0.2]
    bmesh.ops.delete(bm, geom=kill, context="FACES")
    for v in bm.verts:
        if v.is_boundary and v.co.z > 0.2:
            d = egg_norm(v.co.x, v.co.y)
            if d < 1.0:
                continue
            nx = CANOPY_C.x + (v.co.x - CANOPY_C.x) / d
            ny = CANOPY_C.y + (v.co.y - CANOPY_C.y) / d
            v.co = Vector((nx, ny, surface_z(bvh, nx, ny)))
    build("Fuselage", bm, "Hull", "hull", "fuselage", subsurf=1)


def closed_strip(bm, profiles, v_step=None):
    """Loft a list of open profiles around a closed path (first profile repeated at the end,
    then welded) -> UV seam at the start. UV: u = path length, v = profile length."""
    rings = profiles + [profiles[0]]
    path = [0.0]
    for k in range(1, len(rings)):
        path.append(path[-1] + (rings[k][0] - rings[k - 1][0]).length)
    prof_len = [0.0]
    for i in range(1, len(profiles[0])):
        prof_len.append(prof_len[-1] + (profiles[0][i] - profiles[0][i - 1]).length)
    uvs = [[(path[k], prof_len[i]) for i in range(len(profiles[0]))] for k in range(len(rings))]
    loft(bm, rings, uvs, closed=False)
    bmesh.ops.remove_doubles(bm, verts=bm.verts, dist=1e-6)


def build_collar():
    bvh = CTX["bvh"]
    K = 72
    profiles = []
    for k in range(K):
        t = TAU * k / K
        p_in = egg_point(t, -0.015)
        p_mid = egg_point(t, 0.05)
        p_out = egg_point(t, 0.14)
        z_in = surface_z(bvh, *p_in)
        z_out = surface_z(bvh, *p_out)
        profiles.append([Vector((p_in.x, p_in.y, z_in - 0.16)), Vector((p_in.x, p_in.y, z_in + 0.075)),
                         Vector((p_mid.x, p_mid.y, z_in + 0.085)), Vector((p_out.x, p_out.y, z_out - 0.04))])
    bm = bm_new()
    closed_strip(bm, profiles)
    build("Collar", bm, "Hull", "hull", "collar", subsurf=1)

    # metal sill rail on the collar top, with latches and a rear hinge block
    rail = []
    for k in range(K + 1):
        t = TAU * k / K
        p = egg_point(t, 0.03)
        rail.append(Vector((p.x, p.y, surface_z(bvh, *egg_point(t, -0.015)) + 0.095)))
    bm = bm_new()
    tube_along(bm, rail, 0.014, N=6, cap=False)
    bmesh.ops.remove_doubles(bm, verts=bm.verts, dist=1e-5)
    build("SillRail", bm, "Hull", "metal", "metal", uv="box", subsurf=0, sharp=50)

    bm = bm_new()
    for t in (math.radians(20), math.radians(160), math.radians(-25), math.radians(-155)):
        p = egg_point(t, 0.08)
        z = surface_z(bvh, *egg_point(t, -0.015)) + 0.10
        ang = math.atan2(p.y - CANOPY_C.y, p.x - CANOPY_C.x)
        rot = Matrix.Rotation(ang, 4, "Z")
        box(bm, Vector((p.x, p.y, z)), (0.09, 0.05, 0.035), matrix=rot)
        box(bm, Vector((p.x, p.y, z + 0.025)), (0.05, 0.025, 0.03), matrix=rot)
    p = egg_point(-math.pi / 2, 0.06)
    z = surface_z(bvh, p.x, p.y + 0.1) + 0.06
    box(bm, Vector((0, p.y, z)), (0.26, 0.10, 0.08))
    for sx in (-0.1, 0.1):
        cylinder(bm, (sx - 0.035, p.y, z + 0.02), (sx + 0.035, p.y, z + 0.02), 0.035, N=10)
    build("Latches", bm, "Hull", "metal", "metal", uv="box", bevel=(0.006, 2, 35), sharp=40)


def build_canopy():
    bvh = CTX["bvh"]
    K, L = 72, 16
    rim = []
    for k in range(K):
        t = TAU * k / K
        rim.append((egg_point(t, 0.01), surface_z(bvh, *egg_point(t, -0.02)) + 0.03))
    z_top = max(z for _, z in rim) + CANOPY_H
    CTX["canopy_top"] = z_top
    rings = []
    for l in range(L + 1):
        phi = (math.pi / 2) * l / L
        s = math.cos(phi)
        ring = []
        for (p, zr) in rim:
            ring.append(Vector((CANOPY_C.x + (p.x - CANOPY_C.x) * s, CANOPY_C.y - 0.08 * (1 - s) + (p.y - CANOPY_C.y) * s,
                                zr + (z_top - zr) * math.sin(phi) ** 0.85)))
        rings.append(ring)
    bm = bm_new()
    loft(bm, rings[:-1], cap_end="fill")
    bmesh.ops.recalc_face_normals(bm, faces=bm.faces)
    if sum(f.normal.z for f in bm.faces) < 0:
        bmesh.ops.reverse_faces(bm, faces=bm.faces)
    part = build("Canopy", bm, "Canopy", None, "glass", material="Canopy_Glass")
    CTX["canopy_obj"] = part.obj


def build_canopy_frame():
    me = CTX["canopy_obj"].data
    bm_c = bmesh.new()
    bm_c.from_mesh(me)
    cbvh = BVHTree.FromBMesh(bm_c)
    bm = bm_new()
    z0 = CTX["canopy_top"] - CANOPY_H - 0.05
    apex = None
    for (yy, r, sx) in ((CANOPY_C.y + 0.70, 0.022, 1.6), (CANOPY_C.y - 0.30, 0.035, 1.5)):
        pts = []
        for i in range(31):
            ang = math.radians(4) + (math.pi - math.radians(8)) * i / 30
            d = Vector((math.cos(ang), 0, math.sin(ang)))
            hit = cbvh.ray_cast(Vector((0, yy, z0)), d)
            if hit[0] is not None:
                pts.append(hit[0] + d * (r * 0.7))
        pts.insert(0, pts[0] + Vector((0, 0, -0.08)))
        pts.append(pts[-1] + Vector((0, 0, -0.08)))
        tube_along(bm, pts, r, N=8, sx=sx)
        if apex is None:
            apex = max(pts, key=lambda p: p.z)
    bm_c.free()
    build("Frame", bm, "Hull", "metal", "metal", uv="box", subsurf=1)
    # rear-view mirror hung from the windscreen arch apex
    bm = bm_new()
    m = apex + Vector((0, -0.05, -0.085))
    cylinder(bm, apex + Vector((0, -0.01, -0.02)), m + Vector((0, 0, 0.02)), 0.008, N=6)
    box(bm, m, (0.17, 0.014, 0.042), matrix=Matrix.Rotation(math.radians(8), 4, "X"))
    build("Mirror", bm, "Hull", "metal", "metal", uv="box", bevel=(0.004, 2, 40), sharp=40)


# ---------------------------------------------------------------------------
def build_strakes():
    for side in (1, -1):
        stations = [(3.90, 0.30, 0.20, 0.15), (3.20, 0.62, 0.16, 0.10), (2.50, 0.98, 0.12, 0.07),
                    (2.05, 1.05, 0.10, 0.06), (1.70, 0.70, 0.10, 0.06)]
        rings = []
        N = 12
        for (y, w, zc, th) in stations:
            ring = []
            for i in range(N):
                t = -math.pi / 2 + TAU * i / N
                c, s = math.cos(t), math.sin(t)
                ring.append(Vector((side * (0.1 + (w - 0.1) * (0.5 + 0.5 * spow(c, 0.7))), y, zc + th * 0.5 * s)))
            rings.append(ring)
        uvs = [ring_arc_uvs(r, r[0].y, N // 2) for r in rings]
        bm = bm_new()
        loft(bm, rings, uvs, cap_start="fill", cap_end="fill")
        build("Strake", bm, "Hull", "hull", "strake", subsurf=2)


def build_gun():
    st = [
        (3.15, 0.04, GUN_Z + 0.03, GUN_Z - 0.03, GUN_Z, 2.0, 0, 0),
        (2.90, 0.17, GUN_Z + 0.17, GUN_Z - 0.17, GUN_Z, 2.0, 0, 0),
        (2.40, 0.30, GUN_Z + 0.30, GUN_Z - 0.30, GUN_Z - 0.02, 2.1, 0, 0),
        (1.70, 0.36, GUN_Z + 0.38, GUN_Z - 0.36, GUN_Z - 0.04, 2.2, 0, 0),
        (0.90, 0.30, GUN_Z + 0.38, GUN_Z - 0.28, GUN_Z - 0.02, 2.2, 0, 0),
        (0.30, 0.12, GUN_Z + 0.30, GUN_Z - 0.08, GUN_Z + 0.06, 2.0, 0, 0),
    ]
    rows = resample(st, 3)
    N = 32
    rings = [section_ring(r[0], r[1], r[2], r[3], r[4], r[5], N) for r in rows]
    rings.reverse()
    uvs = [ring_arc_uvs(r, r[0].y, N // 2) for r in rings]
    bm = bm_new()
    loft(bm, rings, uvs, cap_start=Vector((0, 0.22, GUN_Z + 0.12)), cap_end=Vector((0, 3.22, GUN_Z)))
    build("GunPod", bm, "Hull", "hull", "gunpod", subsurf=1)

    z = GUN_Z
    bm = bm_new()
    # breech housing with grooves, sitting in the pod nose
    lathe(bm, [(2.80, 0.0), (2.80, 0.17), (3.05, 0.17), (3.07, 0.155), (3.11, 0.155), (3.13, 0.17), (3.30, 0.15),
               (3.36, 0.11), (3.36, 0.0)], 24, zc=z)
    # barrel core
    lathe(bm, [(3.30, 0.075), (6.15, 0.068)], 16, zc=z)
    # cooling shroud: end rings + longitudinal bars (real openings)
    for (y0, y1) in ((3.42, 3.52), (4.20, 4.28), (4.98, 5.08)):
        lathe(bm, [(y0, 0.10), (y0, 0.125), (y1, 0.125), (y1, 0.10)], 20, zc=z, closed_profile=True)
    for k in range(10):
        a = TAU * k / 10
        rot = Matrix.Rotation(a, 4, "Y")
        c = rot @ Vector((0.112, 0, 0))
        box(bm, Vector((c.x, 4.25, z + c.z)), (0.018, 1.60, 0.030), matrix=rot)
    # muzzle brake: collar, two baffles, front cap, top/bottom bridges -> side ports
    lathe(bm, [(6.10, 0.06), (6.10, 0.105), (6.22, 0.105), (6.22, 0.06)], 20, zc=z, closed_profile=True)
    for y0 in (6.32, 6.44):
        lathe(bm, [(y0, 0.045), (y0, 0.12), (y0 + 0.05, 0.12), (y0 + 0.05, 0.045)], 20, zc=z, closed_profile=True)
    lathe(bm, [(6.54, 0.045), (6.54, 0.11), (MUZZLE_Y, 0.10), (MUZZLE_Y, 0.045)], 20, zc=z, closed_profile=True)
    for sz in (1, -1):
        box(bm, Vector((0, 6.35, z + sz * 0.095)), (0.07, 0.50, 0.035))
    build("GunMetal", bm, "Hull", "metal", "barrel", uv="box", bevel=(0.004, 2, 35), sharp=35)
    # dark bore
    bm = bm_new()
    lathe(bm, [(MUZZLE_Y - 0.002, 0.045), (6.15, 0.04)], 12, zc=z, cap_end="fill")
    build("Bore", bm, "Hull", "metal", "bore", uv="box", sharp=60)


# ---------------------------------------------------------------------------
def core_radius(y):
    prof = [(-1.85, 0.40), (-2.15, 0.52), (-2.55, 0.60), (-3.00, 0.60), (-3.40, 0.53), (-3.62, 0.48), (-3.70, 0.47)]
    for (y0, r0), (y1, r1) in zip(prof, prof[1:]):
        if y1 <= y <= y0:
            t = (y - y0) / (y1 - y0)
            return r0 + (r1 - r0) * t
    return 0.45


def build_engine():
    z = ENGINE_Z
    bm = bm_new()
    lathe(bm, [(-1.85, 0.40), (-2.15, 0.52), (-2.55, 0.60), (-3.00, 0.60), (-3.40, 0.53), (-3.62, 0.48),
               (-3.70, 0.47), (-3.70, 0.43), (-3.60, 0.41)], 40, zc=z)
    build("EngineCore", bm, "Hull", "metal", "engine", subsurf=1)

    # nozzle: inner wall + 18 petals (turkey feathers) + actuators
    bm = bm_new()
    lathe(bm, [(-3.62, 0.43), (-3.98, 0.485)], 36, zc=z)
    build("NozzleInner", bm, "Hull", "metal", "nozzle", uv="box", sharp=60)
    bm = bm_new()
    P = 18
    for k in range(P):
        a0 = TAU * (k + 0.06) / P
        a1 = TAU * (k + 0.94) / P
        # thicken: outer & inner shells as a closed tube cross-section per petal
        outer = [[Vector(((r + 0.014) * math.cos(a), y, z + (r + 0.014) * math.sin(a)))
                  for a in (a0, (a0 + a1) / 2, a1)] for (y, r) in ((-3.66, 0.475), (-3.83, 0.50), (-3.99, 0.515))]
        inner = [[Vector((r * math.cos(a), y, z + r * math.sin(a)))
                  for a in (a1, (a0 + a1) / 2, a0)] for (y, r) in ((-3.66, 0.475), (-3.83, 0.50), (-3.99, 0.515))]
        loops = [o + i for o, i in zip(outer, inner)]
        loft(bm, loops, closed=True, cap_start="fill", cap_end="fill")
    build("Petals", bm, "Hull", "metal", "petals", uv="box", bevel=(0.003, 1, 30), sharp=40)

    bm = bm_new()
    for k in range(6):
        a = TAU * (k + 0.5) / 6
        p0 = Vector((0.57 * math.cos(a), -3.25, z + 0.57 * math.sin(a)))
        p1 = Vector((0.535 * math.cos(a), -3.88, z + 0.535 * math.sin(a)))
        cylinder(bm, p0, p1, 0.018, N=8)
        cylinder(bm, p0 - (p1 - p0).normalized() * 0.06, p0 + (p1 - p0).normalized() * 0.12, 0.03, N=8)
    # bolt rings at the engine joints
    for (y, n) in ((-2.08, 22), (-3.36, 22)):
        r = core_radius(y)
        for k in range(n):
            a = TAU * (k + 0.5) / n
            d = Vector((math.cos(a), 0, math.sin(a)))
            c = Vector((0, y, z)) + d * r
            cylinder(bm, c - d * 0.01, c + d * 0.016, 0.017, N=6)
    # stator vanes + center cone
    for k in range(8):
        rot = Matrix.Rotation(TAU * k / 8 + TAU / 16, 4, "Y")
        c = rot @ Vector((0.28, 0, 0))
        box(bm, Vector((c.x, -3.66, z + c.z)), (0.26, 0.10, 0.025), matrix=rot @ Matrix.Rotation(0.35, 4, "X"))
    lathe(bm, [(-3.55, 0.16), (-3.70, 0.13), (-3.84, 0.05), (-3.87, 0.0)], 16, zc=z)
    build("EngineBits", bm, "Hull", "metal", "metal", uv="box", bevel=(0.003, 1, 35), sharp=40)

    bm = bm_new()
    lathe(bm, [(-3.635, 0.43)], 36, zc=z, cap_end="fill")
    build("Exhaust", bm, "Hull", None, "glow", material="Engine_Glow", smooth=False)

    # ring cowl
    ring_prof = [(-3.05, 1.00), (-3.12, 1.06), (-3.40, 1.10), (-3.90, 1.09), (-4.40, 1.05),
                 (-4.45, 1.02), (-4.40, 1.00), (-3.90, 0.97), (-3.40, 0.96), (-3.12, 0.97)]
    ring_prof = [(y + S, r) for (y, r) in ring_prof]
    bm = bm_new()
    lathe(bm, ring_prof, 64, zc=z, sx=1.08, sz=0.90, sweep=0.18, closed_profile=True)
    build("Cowl", bm, "Hull", "hull", "cowl", subsurf=1)

    for side in (1, -1):
        st = []
        for x in (0.45, 0.80, 1.12):
            st.append([Vector((side * x, -3.30 + S - 0.3 + 0.12 * math.cos(-math.pi / 2 + TAU * i / 12),
                               z + 0.05 * math.sin(-math.pi / 2 + TAU * i / 12))) for i in range(12)])
        uvs = [ring_arc_uvs(r, abs(r[0].x), 6) for r in st]
        bm = bm_new()
        loft(bm, st, uvs, cap_start="fill", cap_end="fill")
        build("Pylon", bm, "Hull", "hull", "pylon", subsurf=1)
        # pylon bolts
        bm = bm_new()
        for x in (0.62, 0.74, 0.86, 0.98):
            for dy in (-0.07, 0.07):
                c = Vector((side * x, -3.6 + S + dy, z + 0.052))
                cylinder(bm, c - Vector((0, 0, 0.01)), c + Vector((0, 0, 0.012)), 0.012, N=6)
        build("PylonBolts", bm, "Hull", "metal", "metal", uv="box", sharp=40)

        px = side * 1.30
        prof = [(-3.10 + S, 0.0), (-3.12 + S, 0.07), (-3.25 + S, 0.15), (-3.60 + S, 0.17), (-4.20 + S, 0.16),
                (-4.25 + S, 0.15)]
        bm = bm_new()
        lathe(bm, prof, 20, zc=z, x0=px)
        bmesh.ops.remove_doubles(bm, verts=bm.verts, dist=1e-5)
        build("Pod", bm, "Hull", "hull", "pod", subsurf=1)
        bm = bm_new()
        lathe(bm, [(-4.23 + S, 0.152), (-4.33 + S, 0.14), (-4.33 + S, 0.11), (-4.22 + S, 0.10)], 20, zc=z, x0=px)
        build("PodNozzle", bm, "Hull", "metal", "nozzle", uv="box", sharp=50)
        bm = bm_new()
        lathe(bm, [(-4.22 + S, 0.10)], 16, zc=z, x0=px, cap_end="fill")
        build("PodGlow", bm, "Hull", None, "glow", material="Engine_Glow", smooth=False)


def fin(bm, root, tip, chord_root, chord_tip, thick=0.07):
    rings = []
    for t in (0.0, 0.33, 0.66, 1.0):
        le = root.lerp(tip, t)
        c = chord_root + (chord_tip - chord_root) * t
        prof = airfoil(c, thick, M=8)
        rings.append([Vector((le.x + v, le.y - u, le.z)) for (u, v) in prof])
    uvs = []
    for ring in rings:
        n = len(ring)
        uvs.append([((-ring[i % n].y) * (1 if i <= n // 2 else -1), ring[0].z) for i in range(n + 1)])
    loft(bm, rings, uvs, cap_start="fill", cap_end="fill")


def build_tail():
    bm = bm_new()
    fin(bm, Vector((0, -2.55 + S, 0.50)), Vector((0, -3.75 + S, 1.45)), 1.55, 0.55, thick=0.08)
    build("DorsalFin", bm, "Hull", "hull", "fin", subsurf=1)
    bm = bm_new()
    fin(bm, Vector((0, -3.35 + S, -0.55)), Vector((0, -3.95 + S, -1.15)), 1.0, 0.45, thick=0.08)
    build("VentralFin", bm, "Hull", "hull", "fin", subsurf=1)
    # whip antenna on the dorsal fin + tail nav light housing
    bm = bm_new()
    cylinder(bm, (0, -3.55 + S, 1.30), (0, -3.30 + S, 1.95), 0.006, 0.003, N=6)
    cylinder(bm, (0, -3.56 + S, 1.27), (0, -3.54 + S, 1.33), 0.02, N=8)
    tail_tip = Vector((0, -4.28 + S, 1.43))
    box(bm, tail_tip + Vector((0, 0.03, -0.02)), (0.05, 0.08, 0.05))
    build("TailBits", bm, "Hull", "metal", "metal", uv="box", sharp=40)
    bm = bm_new()
    lathe(bm, [(tail_tip.y - 0.01, 0.028), (tail_tip.y - 0.05, 0.02), (tail_tip.y - 0.065, 0.0)], 12,
          zc=tail_tip.z - 0.02)
    build("NavLensTail", bm, "Hull", None, "light", material="NavLight_White")
    CTX["nav_tail"] = Vector((0, tail_tip.y - 0.065, tail_tip.z - 0.02))


# ---------------------------------------------------------------------------
def rcs_cluster(bm, base, directions, size=(0.10, 0.12, 0.08), nozzle_r=0.022):
    """Small block with flared nozzles; returns nozzle exit points per direction."""
    box(bm, base, size)
    exits = []
    for d in directions:
        d = Vector(d).normalized()
        half = abs(d.x) * size[0] / 2 + abs(d.y) * size[1] / 2 + abs(d.z) * size[2] / 2
        p0 = base + d * (half - 0.005)
        p1 = base + d * (half + 0.035)
        cylinder(bm, p0, p1, nozzle_r * 0.7, nozzle_r, N=10, cap=False)
        exits.append(p1)
    return exits


def build_details():
    bvh = CTX["bvh"]
    rcs = {}
    bm = bm_new()
    # nose RCS: one block per side on the blade chine (lateral + up/down nozzles)
    for side, tag in ((1, "R"), (-1, "L")):
        hit, n = surface_hit(bvh, (side * 2.0, 4.35, 0.09), (-side, 0, 0))
        base = hit + n * 0.02
        ex = rcs_cluster(bm, base, [(side, 0, 0), (0, 0, 1) if side > 0 else (0, 0, -1)])
        rcs["RCS_Nose_" + tag] = (ex[0], Vector((side, 0, 0)))
        rcs["RCS_Nose_U" if side > 0 else "RCS_Nose_D"] = (ex[1], Vector((0, 0, 1 if side > 0 else -1)))
    # tail RCS on the cowl: sides (on the pods' rear) and top/bottom
    for side, tag in ((1, "R"), (-1, "L")):
        base = Vector((side * 1.30, -3.70 + S, ENGINE_Z + 0.19))
        ex = rcs_cluster(bm, base, [(side, 0, 0)], size=(0.08, 0.14, 0.06))
        rcs["RCS_Tail_" + tag] = (ex[0], Vector((side, 0, 0)))
    for sz, tag in ((1, "U"), (-1, "D")):
        base = Vector((0.22, -4.15 + S, ENGINE_Z + sz * (1.10 * 0.90 + 0.04)))
        ex = rcs_cluster(bm, base, [(0, 0, sz)], size=(0.12, 0.14, 0.06))
        rcs["RCS_Tail_" + tag] = (ex[0], Vector((0, 0, sz)))
    # nose sensor fittings
    for side in (1, -1):
        x = side * 0.30
        zz = surface_z(bvh, x, 2.55) + 0.03
        lathe(bm, [(2.30, 0.0), (2.30, 0.055), (2.55, 0.06), (2.75, 0.03), (2.82, 0.0)], 14, zc=zz, x0=x)
    # pitot probe on the nose tip
    cylinder(bm, (0, NOSE_Y - 0.05, 0.10), (0, NOSE_Y + 0.38, 0.10), 0.012, 0.006, N=8)
    # spine blade antenna + belly blades
    for (y, zf, h, sgn) in ((-1.25, None, 0.22, 1), (0.9, None, 0.12, -1), (-1.6, None, 0.10, -1)):
        zs = surface_z(bvh, 0, y) if sgn > 0 else -surface_z_below(bvh, 0, y)
        root = Vector((0, y, zs - sgn * 0.02))
        outline = [(0.10, 0), (-0.12, 0), (-0.16, h), (-0.06, h)]
        plate(bm, outline, 0.012, root - Vector((0.006, 0, 0)), Vector((0, 1, 0)), Vector((0, 0, sgn)), Vector((1, 0, 0)))
    build("Details", bm, "Hull", "metal", "metal", uv="box", bevel=(0.004, 2, 35), sharp=40)
    CTX["rcs"] = rcs

    # blister intakes with dark duct and splitter
    for side in (1, -1):
        x0 = side * (surface_half_width(bvh, -0.10, 0.16) - 0.05)
        bm = bm_new()
        lathe(bm, [(0.50, 0.075), (0.47, 0.115), (0.36, 0.135), (-0.30, 0.13), (-0.62, 0.07), (-0.72, 0.0)], 20,
              zc=0.16, x0=x0, sz=1.25)
        bmesh.ops.remove_doubles(bm, verts=bm.verts, dist=1e-5)
        build("Intake", bm, "Hull", "hull", "intake", subsurf=1)
        bm = bm_new()
        lathe(bm, [(0.505, 0.078), (0.42, 0.062), (0.30, 0.055)], 20, zc=0.16, x0=x0, sz=1.25, cap_end="fill")
        box(bm, Vector((x0, 0.50, 0.16)), (0.012, 0.06, 0.17))
        build("IntakeDuct", bm, "Hull", "metal", "duct", uv="box", sharp=45)

    # louvered vents on the aft fuselage sides
    for side in (1, -1):
        bm = bm_new()
        hit, n = surface_hit(bvh, (side * 2.0, -1.92, 0.16), (-side, 0, 0))
        base = hit - n * 0.01
        tilt = Matrix.Rotation(math.atan2(n.z, abs(n.x)) * -side, 4, "Y")
        box(bm, base, (0.05, 0.36, 0.18), matrix=tilt)
        for k in range(5):
            c = base + n * 0.03 + Vector((0, 0, -0.08 + 0.04 * k))
            box(bm, c, (0.006, 0.34, 0.032), matrix=tilt @ Matrix.Rotation(side * 0.6, 4, "Y"))
        build("Vent", bm, "Hull", "metal", "metal", uv="box", bevel=(0.003, 1, 35), sharp=40)

    # wing hinge fairings (static, on the hull) + exposed hinge bands
    for side in (1, -1):
        x = side * (surface_half_width(bvh, 1.62, 0.05) - 0.02)
        bm = bm_new()
        lathe(bm, [(2.75, 0.0), (2.62, 0.07), (2.35, 0.105), (1.05, 0.105), (0.70, 0.06), (0.55, 0.0)], 20,
              zc=0.05, x0=x, sz=0.9)
        bmesh.ops.remove_doubles(bm, verts=bm.verts, dist=1e-5)
        build("HingeFairing", bm, "Hull", "hull", "fairing", subsurf=1)
        bm = bm_new()
        for y in (1.25, 2.00):
            lathe(bm, [(y + 0.05, 0.095), (y + 0.05, 0.115), (y - 0.05, 0.115), (y - 0.05, 0.095)], 20, zc=0.05,
                  x0=x, sz=0.9, closed_profile=True)
        build("HingeBands", bm, "Hull", "metal", "metal", uv="box", sharp=45)


def surface_z_below(bvh, x, y):
    hit = bvh.ray_cast(Vector((x, y, -4.0)), Vector((0, 0, 1)))
    return -hit[0].z if hit[0] is not None else 0.5


def surface_half_width(bvh, y, z):
    hit = bvh.ray_cast(Vector((3.0, y, z)), Vector((-1, 0, 0)))
    return hit[0].x if hit[0] is not None else 0.8


def build_all():
    build_fuselage()
    build_canopy()
    build_collar()
    build_canopy_frame()
    build_strakes()
    build_gun()
    build_engine()
    build_tail()
    build_details()
