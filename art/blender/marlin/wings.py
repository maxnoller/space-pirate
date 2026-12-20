"""Wing_L / Wing_R: lofted airfoil wing, endplate fins, nav light, RCS clusters (local space, origin at hinge)."""

import math

import bmesh
from mathutils import Matrix, Vector

from .common import (WING_PIVOT, WING_SPAN, airfoil, bm_new, box, build, cylinder, lathe, loft, plate, thick_at)
from .hull import rcs_cluster

LE0, LE_SWEEP = 0.78, 0.16      # local y of the leading edge: LE0 - LE_SWEEP * t
CHORD0, CHORD_TAPER = 1.48, 0.58


def wing_chord(t):
    return CHORD0 - CHORD_TAPER * t


def build_wing(side):
    node = "Wing_R" if side > 0 else "Wing_L"
    span = WING_SPAN
    loc = WING_PIVOT.copy()
    loc.x *= side
    M = 14
    rings, uvs = [], []
    for t in (0.0, 0.06, 0.15, 0.3, 0.45, 0.6, 0.75, 0.9, 1.0):
        x = -0.25 + (span + 0.25) * t
        le = LE0 - LE_SWEEP * t
        chord = wing_chord(t)
        zoff = 0.035 * x
        th = 0.10 if x < 1.0 else 0.09
        prof = airfoil(chord, th, M=M)              # upper LE->TE (0..M), lower TE->LE (M+1..2M-1)
        # reorder: start at the trailing edge, go along the lower surface to the LE, then the upper back
        order = [M] + list(range(M + 1, 2 * M)) + list(range(0, M))
        pts = [prof[i] for i in order]
        rings.append([Vector((x, le - u, zoff + v)) for (u, v) in pts])
        ring_uv = []
        for k, i in enumerate(order):
            u, _ = prof[i]
            lower = (k <= M - 1) and i != 0
            ring_uv.append((x, u if lower or k == 0 else -u))
        ring_uv.append((x, -prof[M][0]))           # wrap vertex = trailing edge seen from the upper side
        uvs.append(ring_uv)
    bm = bm_new()
    loft(bm, rings, uvs, cap_start="fill", cap_end="fill")
    if side < 0:
        mirror(bm)
    p = build(node + "_main", bm, node, "wings", "wing", subsurf=1, location=loc)
    p.obj["side"] = side

    # endplate: one crisp plate (small fin above, larger below), canted outward
    tip_x = span + 0.03
    tip_z = 0.035 * span
    le_tip = LE0 - LE_SWEEP
    k = 0.88
    outline = [(0.22, 0.0), (-0.30, 0.50), (-0.64, 0.54), (-0.80, 0.30), (-0.92, 0.02),
               (-1.08, -0.42), (-0.98, -0.94), (-0.66, -0.98), (0.04, -0.14)]
    cant = Matrix.Rotation(math.radians(-7), 4, "Y")

    def plate_xf(py, pz, px=0.0):
        """Endplate 2D (y, z) -> local wing coords."""
        v = Vector((px, le_tip + k * py, tip_z + k * pz))
        v = cant @ (v - Vector((0, 0, tip_z))) + Vector((0, 0, tip_z))
        return v + Vector((tip_x - 0.01, 0, 0))

    bm = bm_new()
    plate(bm, [(k * y, k * z) for (y, z) in outline], 0.055, Vector((0, le_tip, tip_z)), Vector((0, 1, 0)),
          Vector((0, 0, 1)), Vector((1, 0, 0)))
    bmesh.ops.rotate(bm, cent=Vector((0, 0, tip_z)), matrix=cant, verts=bm.verts)
    bmesh.ops.translate(bm, vec=Vector((tip_x - 0.01, 0, 0)), verts=bm.verts)
    if side < 0:
        mirror(bm)
    build(node + "_plate", bm, node, "wings", "endplate", uv="box", bevel=(0.018, 3, 30), weighted=True, location=loc)

    # metal bits: RCS clusters at the fin tips, nav light housing, root rib
    out = {}
    bm = bm_new()
    top = plate_xf(-0.47, 0.50, 0.028)
    bot = plate_xf(-0.82, -0.94, 0.028)
    ex_u = rcs_cluster(bm, top + Vector((0, 0, -0.02)), [(0, 0, 1)], size=(0.075, 0.14, 0.07))
    ex_d = rcs_cluster(bm, bot + Vector((0, 0, 0.02)), [(0, 0, -1)], size=(0.075, 0.14, 0.07))
    nav = plate_xf(0.22, 0.0, 0.028) + Vector((0.0, -0.02, 0))
    box(bm, nav + Vector((0, -0.03, 0)), (0.07, 0.09, 0.06))
    if side < 0:
        mirror(bm)
    build(node + "_bits", bm, node, "metal", "metal", uv="box", bevel=(0.004, 2, 35), sharp=40, location=loc)
    bm = bm_new()
    lathe(bm, [(nav.y + 0.015, 0.032), (nav.y + 0.05, 0.024), (nav.y + 0.07, 0.0)], 12, zc=nav.z, x0=nav.x)
    if side < 0:
        mirror(bm)
    build(node + "_nav", bm, node, None, "light", material="NavLight_Green" if side > 0 else "NavLight_Red",
          location=loc)

    def world(v):
        w = v.copy()
        w.x *= side
        return w + loc

    tag = "R" if side > 0 else "L"
    out["RCS_Wing_%s_U" % tag] = (world(ex_u[0]), Vector((0, 0, 1)))
    out["RCS_Wing_%s_D" % tag] = (world(ex_d[0]), Vector((0, 0, -1)))
    out["NavLight_%s" % tag] = (world(nav + Vector((0, 0.07, 0))), Vector((0, 1, 0)))
    return out


def mirror(bm):
    bmesh.ops.scale(bm, vec=Vector((-1, 1, 1)), verts=bm.verts)
    bmesh.ops.reverse_faces(bm, faces=bm.faces)


def build_all():
    markers = {}
    markers.update(build_wing(-1))
    markers.update(build_wing(1))
    return markers
