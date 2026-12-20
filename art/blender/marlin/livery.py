"""Decals (original stencils, no show markings) and soot sources, in world space."""

import numpy as np
from mathutils import Vector

from .common import ENGINE_Z, GUN_Z, MUZZLE_Y
from .texturing import stripes_mask, text_mask

WHITE = (0.86, 0.84, 0.78)
BLACK = (0.03, 0.03, 0.03)
YELLOW = (0.92, 0.66, 0.08)
RED = (0.7, 0.05, 0.03)


def decal(text, c, s, t, n, h, col, tset="hull", **kw):
    if text == "#STRIPES":
        m = stripes_mask()
    elif text == "#BLOCK":
        m = np.ones((8, 48), dtype=np.float32)
    else:
        m = text_mask(text)
    d = dict(mask=m, c=tuple(c), s=tuple(s), t=tuple(t), n=tuple(Vector(n).normalized()), h=h, col=col, set=tset)
    d.update(kw)
    return d


def side_pair(text, y, z, h, col, x=0.0, nz=0.0, tset="hull", **kw):
    """Same stencil on both sides, reading nose->tail on the left and tail->nose on the right
    (i.e. left-to-right for a viewer standing on that side)."""
    out = []
    for sx in (-1, 1):
        n = Vector((sx, 0, nz)).normalized()
        out.append(decal(text, (sx * x, y, z), (0, sx, 0), (0, 0, 1), n, h, col, tset, **kw))
    return out


def make_ctx(hull_ctx):
    decals = []
    # hull number on the nose sides and on the dorsal fin
    decals += side_pair("MR-07", 4.45, 0.24, 0.11, WHITE, x=0.28, nz=0.9, depth=0.25, facing=0.3)
    decals += side_pair("07", -3.20, 0.95, 0.30, WHITE, depth=0.1, facing=0.6)
    # intake warnings: chevron band + stencil
    decals += side_pair("#BLOCK", 0.66, 0.42, 0.045, BLACK, x=0.80, nz=0.35, depth=0.3, facing=0.3)
    decals += side_pair("#STRIPES", 0.66, 0.42, 0.045, YELLOW, x=0.80, nz=0.35, depth=0.3, facing=0.3)
    decals += side_pair("DANGER  INTAKE", 0.66, 0.475, 0.032, WHITE, x=0.78, nz=0.45, depth=0.3, facing=0.3)
    # canopy rescue marking, external power, fuel, jet blast
    decals += side_pair("RESCUE >", 1.10, 0.56, 0.038, YELLOW, x=0.72, nz=0.9, depth=0.3, facing=0.3)
    decals += side_pair("EXT PWR", -1.40, 0.05, 0.032, WHITE, x=0.70, nz=0.0, depth=0.3, facing=0.5)
    decals.append(decal("FUEL", (0, -1.88, 0.55), (1, 0, 0), (0, 1, 0), (0, 0, 1), 0.035, WHITE, depth=0.3))
    decals += side_pair("DANGER JET BLAST", -2.95, 0.75, 0.035, WHITE, x=0.80, nz=0.9, depth=0.3, facing=0.3)
    # wings: NO STEP outside the walkway, read from behind
    for sx in (-1, 1):
        pivot_x = sx * 0.60
        decals.append(decal("NO STEP", (pivot_x + sx * 1.75, 1.45, 0.11), (1, 0, 0), (0, 1, 0), (0, 0, 1), 0.06,
                            BLACK, tset="wings", depth=0.25))
        decals.append(decal("WALK", (pivot_x + sx * 0.62, 1.55, 0.06), (1, 0, 0), (0, 1, 0), (0, 0, 1), 0.05,
                            WHITE, tset="wings", depth=0.25))
    # cockpit labels (read from the seat: right = +X, up = +Y on horizontal consoles)
    for sx in (-1, 1):
        decals.append(decal("PWR  NAV  COM  AUX", (sx * 0.43, 0.145, 0.305), (1, 0, 0), (0, 1, 0), (0, 0, 1),
                            0.011, WHITE, tset="cockpit", depth=0.05, facing=0.7))
        decals.append(decal("MASTER ARM" if sx > 0 else "ENG START", (sx * 0.43, 0.93, 0.305), (1, 0, 0), (0, 1, 0),
                            (0, 0, 1), 0.012, YELLOW, tset="cockpit", depth=0.05, facing=0.7))
    decals.append(decal("THR", (-0.43, 0.43, 0.31), (1, 0, 0), (0, 1, 0), (0, 0, 1), 0.016, WHITE, tset="cockpit",
                        depth=0.05, facing=0.7))
    decals.append(decal("EJECT", (0, 0.665, 0.14), (1, 0, 0), (0, 0, 1), (0, 1, 0), 0.03, YELLOW, tset="cockpit",
                        depth=0.06, facing=0.5))

    scorch = [
        ((0, MUZZLE_Y, GUN_Z), 0.45, 1.0),
        ((0, 6.38, GUN_Z), 0.30, 0.9),
        ((0, -3.97, ENGINE_Z), 1.05, 0.9),
        ((1.30, -3.88, ENGINE_Z), 0.32, 0.8),
        ((-1.30, -3.88, ENGINE_Z), 0.32, 0.8),
    ]
    for name, (p, d) in hull_ctx.get("rcs", {}).items():
        scorch.append((tuple(p), 0.14, 0.7))
    for name, (p, d) in hull_ctx.get("wing_markers", {}).items():
        if name.startswith("RCS"):
            scorch.append((tuple(p), 0.12, 0.7))
    return {"decals": decals, "scorch": scorch}
