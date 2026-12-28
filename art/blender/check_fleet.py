#!/usr/bin/env python3
"""Checks every fleet glb against docs/asset-contract.md. Plain Python 3, no Blender or Godot needed.

    python3 art/blender/check_fleet.py [model ...] [--allow-missing]

Verifies: required nodes, size, orientation (-Z forward), triangle and material budgets, convex Col_* pieces, shared
textures on disk, and for stations that a box along every dock's -Z really is free of visible and collision geometry.
Exit code 1 if anything fails.
"""

import json
import math
import os
import re
import struct
import sys

ASSETS = os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "..", "game", "assets")
ALLOWED = {"Ship_Paint", "Ship_Metal", "Station_Hull", "Station_Metal", "Station_Solar", "Lights", "Canopy_Glass",
           "Engine_Glow"}
SHIP_NODES = ["Hull", "Cockpit_Eye", "Thruster_Main", "Gun_Muzzle", "NavLight_L", "NavLight_R", "NavLight_Tail",
              "RCS_Nose_L", "RCS_Nose_R", "RCS_Nose_U", "RCS_Nose_D", "RCS_Tail_L", "RCS_Tail_R", "RCS_Tail_U", "RCS_Tail_D"]
# id: (file, length range along Z or largest dimension, triangle budget, extra {node prefix: minimum count})
MODELS = {
    "mule": ("ships/mule/mule", (43, 48), 40000, {"Cargo_": 6}),
    "jackal": ("ships/jackal/jackal", (10, 12.5), 25000, {"Gun_Muzzle": 2}),
    "burrow": ("ships/burrow/burrow", (37, 43), 40000, {"Cutter_": 2, "Bin_": 2}),
    "warden": ("ships/warden/warden", (35, 41), 40000, {"Turret_": 2, "Gun_Muzzle": 2}),
    "solar_plant": ("stations/solar_plant", (300, 950), 60000, {}),
    "refinery": ("stations/refinery", (300, 950), 60000, {}),
    "farm": ("stations/farm", (300, 950), 60000, {"Spin_": 1}),
    "factory": ("stations/factory", (300, 950), 60000, {}),
    "shipyard": ("stations/shipyard", (300, 950), 60000, {}),
    "trade_hub": ("stations/trade_hub", (300, 950), 60000, {"Spin_": 1}),
    "gate": ("stations/gate", (300, 480), 25000, {"Gate_Portal": 1}),
}
# free box in dock space (Godot axes): half width, half height, behind the marker, ahead of it
DOCK_CLEAR = {"S": (13.0, 7.0, 14.0, 250.0), "M": (26.0, 14.0, 30.0, 500.0)}


def mat_mul(a, b):
    return [[sum(a[i][k] * b[k][j] for k in range(4)) for j in range(4)] for i in range(4)]


def apply(m, p):
    return tuple(m[i][0] * p[0] + m[i][1] * p[1] + m[i][2] * p[2] + m[i][3] for i in range(3))


def local(node):
    if "matrix" in node:
        c = node["matrix"]
        return [[c[j * 4 + i] for j in range(4)] for i in range(4)]
    x, y, z, w = node.get("rotation", (0, 0, 0, 1))
    s, t = node.get("scale", (1, 1, 1)), node.get("translation", (0, 0, 0))
    r = [[1 - 2 * (y * y + z * z), 2 * (x * y - z * w), 2 * (x * z + y * w)],
         [2 * (x * y + z * w), 1 - 2 * (x * x + z * z), 2 * (y * z - x * w)],
         [2 * (x * z - y * w), 2 * (y * z + x * w), 1 - 2 * (x * x + y * y)]]
    return [[r[i][j] * s[j] for j in range(3)] + [t[i]] for i in range(3)] + [[0, 0, 0, 1]]


class Glb:
    def __init__(self, path):
        raw = open(path, "rb").read()
        n = struct.unpack_from("<I", raw, 12)[0]
        self.doc, self.bin, self.path = json.loads(raw[20:20 + n]), raw[28 + n:], path
        self.nodes, self.world, self.dup = {}, {}, []
        ident = [[float(i == j) for j in range(4)] for i in range(4)]
        stack = [(i, ident, None) for i in self.doc["scenes"][0]["nodes"]]
        self.parent = {}
        while stack:
            i, m, par = stack.pop()
            nd = self.doc["nodes"][i]
            w = mat_mul(m, local(nd))
            if nd["name"] in self.nodes:
                self.dup.append(nd["name"])
            self.nodes[nd["name"]], self.world[nd["name"]], self.parent[nd["name"]] = nd, w, par
            stack += [(c, w, nd["name"]) for c in nd.get("children", [])]

    def read(self, i):
        a = self.doc["accessors"][i]
        v = self.doc["bufferViews"][a["bufferView"]]
        f, sz = {5121: ("B", 1), 5123: ("H", 2), 5125: ("I", 4), 5126: ("f", 4)}[a["componentType"]]
        nc = {"SCALAR": 1, "VEC2": 2, "VEC3": 3, "VEC4": 4}[a["type"]]
        vals = struct.unpack_from("<%d%s" % (a["count"] * nc, f), self.bin, v.get("byteOffset", 0) + a.get("byteOffset", 0))
        return vals if nc == 1 else [vals[k:k + nc] for k in range(0, len(vals), nc)]

    def triangles(self, name):
        """World-space triangles of one node: [(material, (a, b, c)), ...]"""
        nd = self.nodes[name]
        if "mesh" not in nd:
            return []
        w, out = self.world[name], []
        for p in self.doc["meshes"][nd["mesh"]]["primitives"]:
            pos = [apply(w, q) for q in self.read(p["attributes"]["POSITION"])]
            idx = self.read(p["indices"])
            mat = self.doc["materials"][p["material"]]["name"]
            out += [(mat, (pos[idx[k]], pos[idx[k + 1]], pos[idx[k + 2]])) for k in range(0, len(idx), 3)]
        return out


def clip_hits(tri, lo, hi):
    """Does the triangle enter the box? (Sutherland-Hodgman against six planes)"""
    for a in range(3):
        if min(p[a] for p in tri) >= hi[a] or max(p[a] for p in tri) <= lo[a]:
            return False
    poly = list(tri)
    for a in range(3):
        for lim, s in ((lo[a], 1), (hi[a], -1)):
            out = []
            for i, p in enumerate(poly):
                q = poly[(i + 1) % len(poly)]
                dp, dq = s * (p[a] - lim), s * (q[a] - lim)
                if dp >= 0:
                    out.append(p)
                if dp * dq < 0:
                    t = dp / (dp - dq)
                    out.append(tuple(p[k] + (q[k] - p[k]) * t for k in range(3)))
            poly = out
            if len(poly) < 3:
                return False
    return True


def sub(a, b):
    return tuple(x - y for x, y in zip(a, b))


def dot(a, b):
    return sum(x * y for x, y in zip(a, b))


def cross(a, b):
    return (a[1] * b[2] - a[2] * b[1], a[2] * b[0] - a[0] * b[2], a[0] * b[1] - a[1] * b[0])


def is_convex(tris):
    pts = {tuple(round(c, 3) for c in p) for _, t in tris for p in t}
    size = max(max(p[a] for p in pts) - min(p[a] for p in pts) for a in range(3))
    for _, (a, b, c) in tris:
        n = cross(sub(b, a), sub(c, a))
        ln = math.sqrt(dot(n, n))
        if ln < 1e-6:
            continue
        if any(dot(sub(p, a), n) / ln > 0.004 * size + 0.01 for p in pts):
            return False
    return True


def check(model):
    rel, (lmin, lmax), budget, extra = MODELS[model]
    path = os.path.join(ASSETS, rel + ".glb")
    g, bad = Glb(path), []
    ship = rel.startswith("ships")
    names = list(g.nodes)
    if g.dup:
        bad.append("duplicate names %s" % g.dup)

    def fwd(n):       # node's local -Z in world space
        return tuple(-g.world[n][i][2] for i in range(3))

    def pos(n):
        return tuple(g.world[n][i][3] for i in range(3))
    tris, col, per_node = [], {}, {}
    for n in names:
        t = g.triangles(n)
        if n.startswith("Col_"):
            col[n] = t
        else:
            tris += t
            per_node[n] = len(t)
    mats = sorted({m for m, _ in tris})
    draws = sum(len(g.doc["meshes"][g.nodes[n]["mesh"]]["primitives"]) for n, c in per_node.items() if c)
    lo = [min(p[a] for _, t in tris for p in t) for a in range(3)]
    hi = [max(p[a] for _, t in tris for p in t) for a in range(3)]
    size = [hi[a] - lo[a] for a in range(3)]
    length = size[2] if ship else max(size)
    if not lmin <= length <= lmax:
        bad.append("length %.1f outside %s..%s" % (length, lmin, lmax))
    if len(tris) > budget:
        bad.append("%d triangles > %d" % (len(tris), budget))
    if set(mats) - ALLOWED:
        bad.append("unknown materials %s" % (set(mats) - ALLOWED))
    for need, cnt in extra.items():
        if sum(n.startswith(need) for n in names) < cnt:
            bad.append("needs %d x %s*" % (cnt, need))
    if not col:
        bad.append("no Col_* pieces")
    for n, t in col.items():
        if not is_convex(t):
            bad.append("%s is not convex" % n)
    clo = [min(p[a] for t in col.values() for _, tt in t for p in tt) for a in range(3)] if col else lo
    chi = [max(p[a] for t in col.values() for _, tt in t for p in tt) for a in range(3)] if col else hi
    if any(clo[a] < lo[a] - 0.05 * size[a] - 1 or chi[a] > hi[a] + 0.05 * size[a] + 1 for a in range(3)):
        bad.append("collision sticks out of the model")
    for im in g.doc.get("images", []):
        if "uri" not in im or not os.path.exists(os.path.join(os.path.dirname(path), im["uri"])):
            bad.append("texture missing: %s" % im)
    docks = ""
    if ship:
        for n in SHIP_NODES:
            if n not in g.nodes:
                bad.append("missing node " + n)
        if not bad:
            if fwd("Thruster_Main")[2] < 0.99:
                bad.append("Thruster_Main must point to +Z (backward)")
            for n in names:
                if n.startswith("Gun_Muzzle") and fwd(n)[2] > -0.99:
                    bad.append(n + " must point to -Z (forward)")
            if not (pos("Gun_Muzzle")[2] < pos("Cockpit_Eye")[2] < pos("Thruster_Main")[2]):
                bad.append("wrong way round: muzzle, eye, thruster along +Z")
            if not (pos("NavLight_L")[0] < 0 < pos("NavLight_R")[0]):
                bad.append("NavLight_L must be at -X")
            for n in names:
                m = re.match(r"RCS_\w+?_([LRUD])\d?$", n)
                want = {"L": (0, -1), "R": (0, 1), "U": (1, 1), "D": (1, -1)}.get(m.group(1)) if m else None
                if want and fwd(n)[want[0]] * want[1] < 0.5:
                    bad.append("%s exhaust direction %s" % (n, tuple(round(c, 2) for c in fwd(n))))
            if abs(lo[0] + hi[0]) > 0.35 * size[0] or abs(lo[2] + hi[2]) > 0.25 * size[2]:
                bad.append("origin is far from the centre")
        if not os.path.exists(os.path.join(ASSETS, "..", "resources", "ships", model + "_stats.tres")):
            bad.append("missing stats .tres")
    elif model == "gate":
        if tuple(round(c, 3) for c in pos("Gate_Portal")) != (0, 0, 0) or abs(fwd("Gate_Portal")[2] + 1) > 0.01:
            bad.append("Gate_Portal must sit at the origin facing -Z")
        if size[2] > 0.5 * size[0]:
            bad.append("the ring must lie in the XY plane")
        for label, ts in (("mesh", tris), ("collision", [x for t in col.values() for x in t])):
            r = min(min_radius(t) for _, t in ts)
            docks += " %s opening %.0f m" % (label, 2 * r)
            if 2 * r < 245:
                bad.append("%s opening only %.1f m" % (label, 2 * r))
    else:
        cnt = {"S": 0, "M": 0}
        for n in names:
            m = re.match(r"Dock_([SM])_\d+$", n)
            if not m:
                continue
            cnt[m.group(1)] += 1
            hw, hh, back, ahead = DOCK_CLEAR[m.group(1)]
            w = g.world[n]
            inv = [[w[j][i] for j in range(3)] for i in range(3)]
            o = pos(n)
            blo, bhi = (-hw, -hh, -ahead), (hw, hh, back)

            def loc(p):
                d = sub(p, o)
                return tuple(dot(inv[i], d) for i in range(3))
            for label, ts in (("mesh", tris), ("collision", [x for t in col.values() for x in t])):
                hits = [t for _, t in ts if clip_hits(tuple(loc(p) for p in t), blo, bhi)]
                if hits:
                    bad.append("%s: %d %s triangles in the clear box, first at %s" % (
                        n, len(hits), label, tuple(round(c, 1) for c in loc(hits[0][0]))))
            for cn, t in col.items():
                if all(dot(cross(sub(b, a), sub(c, a)), sub(o, a)) < 0 for _, (a, b, c) in t):
                    bad.append("%s is inside %s" % (n, cn))
        docks = " docks S%d M%d" % (cnt["S"], cnt["M"])
        if cnt["S"] < 2 or cnt["M"] < 1:
            bad.append("needs at least 2 Dock_S_* and 1 Dock_M_*")
        if sum(n.startswith("Light_") for n in names) < 4:
            bad.append("needs Light_* empties")
    for n in names:
        if n.startswith("Spin_") and g.parent[n] and not ship:
            bad.append(n + " should be a top-level node")
    print("%-4s %-12s %5.1f x %5.1f x %5.1f m  %6d tris  %d materials %2d surfaces  %2d Col  %5.2f MB%s" % (
        "FAIL" if bad else "ok", model, *size, len(tris), len(mats), draws, len(col), os.path.getsize(path) / 1e6, docks))
    for b in bad:
        print("       -", b)
    return not bad


def min_radius(t):
    """Smallest distance of a triangle to the Z axis (sampled along its edges, plus containment of the axis)."""
    p = [(q[0], q[1]) for q in t]
    d = [(p[(i + 1) % 3][0] - p[i][0]) * -p[i][1] - (p[(i + 1) % 3][1] - p[i][1]) * -p[i][0] for i in range(3)]
    if (all(x > 1e-6 for x in d) or all(x < -1e-6 for x in d)):
        return 0.0
    best = 1e9
    for i in range(3):
        (ax, ay), (bx, by) = p[i], p[(i + 1) % 3]
        dx, dy = bx - ax, by - ay
        k = max(0.0, min(1.0, -(ax * dx + ay * dy) / max(dx * dx + dy * dy, 1e-9)))
        best = min(best, math.hypot(ax + dx * k, ay + dy * k))
    return best


def main():
    want = [a for a in sys.argv[1:] if not a.startswith("-")] or list(MODELS)
    good = True
    for m in want:
        if not os.path.exists(os.path.join(ASSETS, MODELS[m][0] + ".glb")):
            print("%-4s %s: file missing" % ("--" if "--allow-missing" in sys.argv else "FAIL", m))
            good = good and "--allow-missing" in sys.argv
            continue
        good = check(m) and good
    total = sum(os.path.getsize(os.path.join(r, f)) for sub_dir in ("ships", "stations")
                for r, _, fs in os.walk(os.path.join(ASSETS, sub_dir)) for f in fs if "marlin" not in r)
    print("total fleet assets: %.1f MB" % (total / 1e6))
    sys.exit(0 if good else 1)


if __name__ == "__main__":
    main()
