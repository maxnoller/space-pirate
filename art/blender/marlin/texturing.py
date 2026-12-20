"""UV atlas packing, Cycles data-pass baking and numpy texture synthesis for the Marlin.

Pipeline per texture set (hull / wings / metal / cockpit):
  1. every part has metric "PanelUV" (loft/lathe parametrisation or box projection)
  2. UV islands of all parts in the set are shelf-packed at one uniform texel density -> "UVMap";
     "PartInfo" stores (chart id, part id) per loop
  3. Cycles bakes data passes into float images: coverage, PanelUV + chart, world position,
     world normal, (bevel edge, local cavity AO, ambient AO)
  4. numpy synthesises base colour (+AO), roughness/metal (ORM) and a height field
     (panel seams, hatches, rivets, chips) -> tangent-space normal map from the height gradient
  5. images are saved (JPEG colour/ORM, PNG normal) and wired into Principled BSDF materials
"""

import math
import os
import time

import bmesh
import bpy
import numpy as np
from mathutils import Vector

from . import common
from .common import MATS, PARTS, SET_MATERIAL, new_material, principled

SET_RES = {"hull": 4096, "wings": 2048, "metal": 2048, "cockpit": 2048}
PAD_PX = {4096: 8, 2048: 4, 1024: 3, 512: 2}


_T0 = time.time()


def log(*a):
    print(f"[tex {time.time() - _T0:6.1f}s]", *a, flush=True)


# ---------------------------------------------------------------------------
# UVs
# ---------------------------------------------------------------------------
def box_project(obj):
    me = obj.data
    bm = bmesh.new()
    bm.from_mesh(me)
    uv = bm.loops.layers.uv["PanelUV"]
    for f in bm.faces:
        n = f.normal
        ax = max(range(3), key=lambda i: abs(n[i]))
        sgn = 1 if n[ax] >= 0 else -1
        for loop in f.loops:
            p = loop.vert.co
            if ax == 0:
                loop[uv].uv = (sgn * p.y, p.z)
            elif ax == 1:
                loop[uv].uv = (-sgn * p.x, p.z)
            else:
                loop[uv].uv = (sgn * p.x, p.y)
    bm.to_mesh(me)
    bm.free()


def islands(me):
    """Faces grouped by UV connectivity of PanelUV. Returns list of face-index lists."""
    bm = bmesh.new()
    bm.from_mesh(me)
    uv = bm.loops.layers.uv["PanelUV"]
    parent = list(range(len(bm.faces)))

    def find(a):
        while parent[a] != a:
            parent[a] = parent[parent[a]]
            a = parent[a]
        return a

    bm.faces.ensure_lookup_table()
    for e in bm.edges:
        lf = e.link_loops
        if len(lf) != 2:
            continue
        l1, l2 = lf
        # l1 runs v0->v1, l2 runs v1->v0 (manifold)
        a1, b1 = l1[uv].uv, l1.link_loop_next[uv].uv
        a2, b2 = l2.link_loop_next[uv].uv, l2[uv].uv
        if (a1 - a2).length < 1e-5 and (b1 - b2).length < 1e-5:
            ra, rb = find(l1.face.index), find(l2.face.index)
            if ra != rb:
                parent[ra] = rb
    groups = {}
    for f in bm.faces:
        groups.setdefault(find(f.index), []).append(f.index)
    bm.free()
    return list(groups.values())


def pack_set(parts, res):
    """Shelf-pack all islands of `parts` into a res x res atlas at one density (px per meter)."""
    pad = PAD_PX.get(res, max(2, res // 512))
    charts = []   # (part, face_indices, umin, vmin, w, h)
    for part in parts:
        me = part.obj.data
        puv = np.zeros(len(me.loops) * 2, dtype=np.float64)
        me.uv_layers["PanelUV"].data.foreach_get("uv", puv)
        puv = puv.reshape(-1, 2)
        loop_start = np.zeros(len(me.polygons), dtype=np.int64)
        loop_total = np.zeros(len(me.polygons), dtype=np.int64)
        me.polygons.foreach_get("loop_start", loop_start)
        me.polygons.foreach_get("loop_total", loop_total)
        for faces in islands(me):
            idx = np.concatenate([np.arange(loop_start[f], loop_start[f] + loop_total[f]) for f in faces])
            pts = puv[idx]
            lo, hi = pts.min(axis=0), pts.max(axis=0)
            charts.append([part, faces, idx, lo[0], lo[1], max(hi[0] - lo[0], 1e-4), max(hi[1] - lo[1], 1e-4)])

    def try_pack(s):
        order = sorted(range(len(charts)), key=lambda i: -charts[i][6])
        x = y = shelf_h = 0
        place = {}
        for i in order:
            w = int(math.ceil(charts[i][5] * s)) + 2 * pad
            h = int(math.ceil(charts[i][6] * s)) + 2 * pad
            if w > res:
                return None
            if x + w > res:
                x, y = 0, y + shelf_h
                shelf_h = 0
            if y + h > res:
                return None
            place[i] = (x, y)
            x += w
            shelf_h = max(shelf_h, h)
        return place

    total = sum(c[5] * c[6] for c in charts)
    hi_s = res / math.sqrt(total) * 1.2
    lo_s = 0.5
    best = None
    for _ in range(22):
        mid = (lo_s + hi_s) / 2
        pl = try_pack(mid)
        if pl is None:
            hi_s = mid
        else:
            lo_s, best = mid, (mid, pl)
    if best is None:
        raise RuntimeError(f"could not pack {len(charts)} charts into {res}^2")
    s, place = best
    # write UVMap + PartInfo
    by_part = {}
    for ci, (part, faces, idx, u0, v0, w, h) in enumerate(charts):
        by_part.setdefault(part, []).append((ci, idx, u0, v0))
    for part, items in by_part.items():
        me = part.obj.data
        n = len(me.loops)
        puv = np.zeros(n * 2)
        me.uv_layers["PanelUV"].data.foreach_get("uv", puv)
        puv = puv.reshape(-1, 2)
        out = np.zeros((n, 2))
        info = np.zeros((n, 2))
        for (ci, idx, u0, v0) in items:
            x, y = place[ci]
            out[idx, 0] = ((puv[idx, 0] - u0) * s + x + pad) / res
            out[idx, 1] = ((puv[idx, 1] - v0) * s + y + pad) / res
            info[idx, 0] = ci
            info[idx, 1] = part.pid
        me.uv_layers["UVMap"].data.foreach_set("uv", out.ravel())
        me.uv_layers["PartInfo"].data.foreach_set("uv", info.ravel())
    log(f"packed {len(charts)} charts (pad {pad}) at {s:.1f} px/m into {res}^2")
    return s


# ---------------------------------------------------------------------------
# Baking
# ---------------------------------------------------------------------------
def setup_cycles():
    scene = bpy.context.scene
    scene.render.engine = "CYCLES"
    try:
        prefs = bpy.context.preferences.addons["cycles"].preferences
        prefs.compute_device_type = "CUDA"
        prefs.get_devices()
        for d in prefs.devices:
            d.use = d.type == "CUDA"
        scene.cycles.device = "GPU"
        log("Cycles device: CUDA GPU")
    except Exception as exc:  # noqa: BLE001
        scene.cycles.device = "CPU"
        log("Cycles device: CPU", exc)
    scene.cycles.use_denoising = False
    scene.render.bake.margin = 0
    scene.render.bake.use_clear = True


def bake_material(name):
    mat = bpy.data.materials.new(name)
    try:
        mat.use_nodes = True
    except AttributeError:
        pass
    nt = mat.node_tree
    for n in list(nt.nodes):
        nt.nodes.remove(n)
    out = nt.nodes.new("ShaderNodeOutputMaterial")
    emit = nt.nodes.new("ShaderNodeEmission")
    nt.links.new(emit.outputs[0], out.inputs["Surface"])
    img = nt.nodes.new("ShaderNodeTexImage")
    nt.nodes.active = img
    return mat, nt, emit, img


def node_uv(nt, name):
    n = nt.nodes.new("ShaderNodeUVMap")
    n.uv_map = name
    return n


def mix_vec(nt, a, scale, offset):
    """a * scale + offset (vector math)."""
    m = nt.nodes.new("ShaderNodeVectorMath")
    m.operation = "MULTIPLY_ADD"
    nt.links.new(a, m.inputs[0])
    m.inputs[1].default_value = scale
    m.inputs[2].default_value = offset
    return m.outputs[0]


def combine(nt, r, g, b):
    c = nt.nodes.new("ShaderNodeCombineXYZ")
    for sock, val in zip(c.inputs, (r, g, b)):
        if isinstance(val, (int, float)):
            sock.default_value = val
        else:
            nt.links.new(val, sock)
    return c.outputs[0]


def separate(nt, vec):
    s = nt.nodes.new("ShaderNodeSeparateXYZ")
    nt.links.new(vec, s.inputs[0])
    return s.outputs


def bake_set(tset, parts, res):
    """Returns dict of numpy arrays (res, res, k)."""
    scene = bpy.context.scene
    mat, nt, emit, img_node = bake_material("BAKE_" + tset)
    puv = separate(nt, node_uv(nt, "PanelUV").outputs["UV"])
    info = separate(nt, node_uv(nt, "PartInfo").outputs["UV"])
    geo = nt.nodes.new("ShaderNodeNewGeometry")
    bevel = nt.nodes.new("ShaderNodeBevel")
    bevel.inputs["Radius"].default_value = 0.012
    bevel.samples = 8
    dot = nt.nodes.new("ShaderNodeVectorMath")
    dot.operation = "DOT_PRODUCT"
    nt.links.new(bevel.outputs["Normal"], dot.inputs[0])
    nt.links.new(geo.outputs["Normal"], dot.inputs[1])
    cav = nt.nodes.new("ShaderNodeAmbientOcclusion")
    cav.inputs["Distance"].default_value = 0.035
    cav.samples = 16
    amb = nt.nodes.new("ShaderNodeAmbientOcclusion")
    amb.inputs["Distance"].default_value = 0.5
    amb.samples = 16

    def scaled(sock, k, o=0.0):
        m = nt.nodes.new("ShaderNodeMath")
        m.operation = "MULTIPLY_ADD"
        nt.links.new(sock, m.inputs[0])
        m.inputs[1].default_value = k
        m.inputs[2].default_value = o
        return m.outputs[0]

    passes = {
        "mask": (lambda: combine(nt, 1.0, 1.0, 1.0), 1),
        "uv": (lambda: combine(nt, scaled(puv[0], 0.01, 0.5), scaled(puv[1], 0.01, 0.5), scaled(info[0], 1e-4)), 1),
        "pid": (lambda: combine(nt, scaled(info[1], 1e-3), 0.0, 0.0), 1),
        "pos": (lambda: mix_vec(nt, geo.outputs["Position"], (0.05, 0.05, 0.05), (0.5, 0.5, 0.5)), 1),
        "nrm": (lambda: mix_vec(nt, geo.outputs["Normal"], (0.5, 0.5, 0.5), (0.5, 0.5, 0.5)), 1),
        "occ": (lambda: combine(nt, dot.outputs["Value"], cav.outputs["AO"], amb.outputs["AO"]), 24),
    }
    saved = []
    for p in parts:
        saved.append(p.obj.data.materials[0])
        p.obj.data.materials[0] = mat
    hidden = [o for o in bpy.data.objects if o.type == "MESH" and any(
        m and m.name in ("Canopy_Glass",) for m in o.data.materials)]
    for o in hidden:
        o.hide_render = True
    bpy.ops.object.select_all(action="DESELECT")
    for p in parts:
        p.obj.select_set(True)
    bpy.context.view_layer.objects.active = parts[0].obj
    result = {}
    for name, (make, samples) in passes.items():
        img = bpy.data.images.new(f"bake_{tset}_{name}", res, res, alpha=False, float_buffer=True)
        img.colorspace_settings.name = "Non-Color"
        img_node.image = img
        for l in list(emit.inputs["Color"].links):
            nt.links.remove(l)
        nt.links.new(make(), emit.inputs["Color"])
        scene.cycles.samples = samples
        bpy.ops.object.bake(type="EMIT", margin=0, use_clear=True)
        arr = np.empty(res * res * 4, dtype=np.float32)
        img.pixels.foreach_get(arr)
        result[name] = arr.reshape(res, res, 4)[:, :, :3].copy()
        bpy.data.images.remove(img)
        log(f"baked {tset}/{name}")
    for p, m in zip(parts, saved):
        p.obj.data.materials[0] = m
    for o in hidden:
        o.hide_render = False
    bpy.data.materials.remove(mat)
    return result


# ---------------------------------------------------------------------------
# numpy helpers: noise, colour, text
# ---------------------------------------------------------------------------
def _hash(ix, iy, iz, seed):
    h = (ix.astype(np.uint32) * np.uint32(0x8DA6B343)) ^ (iy.astype(np.uint32) * np.uint32(0xD8163841)) \
        ^ (iz.astype(np.uint32) * np.uint32(0xCB1AB31F)) ^ np.uint32((seed * 0x9E3779B9) & 0xFFFFFFFF)
    h ^= h >> np.uint32(15)
    h *= np.uint32(0x2C1B3C6D)
    h ^= h >> np.uint32(12)
    h *= np.uint32(0x297A2D39)
    h ^= h >> np.uint32(15)
    return (h & np.uint32(0xFFFFFF)).astype(np.float32) / np.float32(0xFFFFFF)


def vnoise(x, y, z, seed=0):
    xi, yi, zi = np.floor(x), np.floor(y), np.floor(z)
    xf, yf, zf = (x - xi).astype(np.float32), (y - yi).astype(np.float32), (z - zi).astype(np.float32)
    ix, iy, iz = xi.astype(np.int64), yi.astype(np.int64), zi.astype(np.int64)
    u, v, w = xf * xf * (3 - 2 * xf), yf * yf * (3 - 2 * yf), zf * zf * (3 - 2 * zf)
    out = np.zeros_like(xf)
    for dx in (0, 1):
        for dy in (0, 1):
            for dz in (0, 1):
                wgt = (u if dx else 1 - u) * (v if dy else 1 - v) * (w if dz else 1 - w)
                out += wgt * _hash(ix + dx, iy + dy, iz + dz, seed)
    return out


def fbm(P, freq, octaves=4, seed=0, stretch=(1.0, 1.0, 1.0)):
    out = np.zeros(P.shape[0], dtype=np.float32)
    amp, tot = 1.0, 0.0
    f = freq
    for o in range(octaves):
        out += amp * vnoise(P[:, 0] * f * stretch[0], P[:, 1] * f * stretch[1], P[:, 2] * f * stretch[2], seed + o * 31)
        tot += amp
        amp *= 0.5
        f *= 2.03
    return out / tot


def cell_hash(a, b, seed=0):
    return _hash(np.floor(a).astype(np.int64), np.floor(b).astype(np.int64), np.zeros(a.shape, np.int64), seed)


def smooth(e0, e1, x):
    t = np.clip((x - e0) / (e1 - e0), 0.0, 1.0)
    return t * t * (3 - 2 * t)


def srgb(c):
    """sRGB triple (0..1) -> linear numpy array."""
    c = np.asarray(c, dtype=np.float32)
    return np.where(c <= 0.04045, c / 12.92, ((c + 0.055) / 1.055) ** 2.4)


def to_srgb(lin):
    lin = np.clip(lin, 0.0, 1.0)
    return np.where(lin <= 0.0031308, lin * 12.92, 1.055 * np.power(lin, 1 / 2.4) - 0.055)


def lerp(a, b, t):
    t = t[:, None] if np.ndim(t) == 1 and np.ndim(a) == 2 else t
    return a + (b - a) * t


_TEXT_CACHE = {}


def text_mask(text, px=48):
    """Rasterise Blender's built-in font into a (h, w) coverage mask (antialiased)."""
    key = (text, px)
    if key in _TEXT_CACHE:
        return _TEXT_CACHE[key]
    cu = bpy.data.curves.new("txt", "FONT")
    cu.body = text
    cu.align_x = "CENTER"
    cu.offset = 0.012
    ob = bpy.data.objects.new("txt", cu)
    bpy.context.scene.collection.objects.link(ob)
    dg = bpy.context.evaluated_depsgraph_get()
    me = ob.evaluated_get(dg).to_mesh()
    bm = bmesh.new()
    bm.from_mesh(me)
    bmesh.ops.triangulate(bm, faces=bm.faces)
    tris = np.array([[(l.vert.co.x, l.vert.co.y) for l in f.loops] for f in bm.faces], dtype=np.float64)
    bm.free()
    ob.evaluated_get(dg).to_mesh_clear()
    bpy.data.objects.remove(ob)
    bpy.data.curves.remove(cu)
    lo = tris.reshape(-1, 2).min(axis=0) - 0.05
    hi = tris.reshape(-1, 2).max(axis=0) + 0.05
    ss = 4
    H = int(px * ss)
    scale = H / (hi[1] - lo[1])
    W = int(math.ceil((hi[0] - lo[0]) * scale))
    m = np.zeros((H, W), dtype=np.float32)
    for t in tris:
        q = (t - lo) * scale
        x0, y0 = np.floor(q.min(axis=0)).astype(int)
        x1, y1 = np.ceil(q.max(axis=0)).astype(int)
        x0, y0 = max(x0, 0), max(y0, 0)
        x1, y1 = min(x1, W - 1), min(y1, H - 1)
        if x1 < x0 or y1 < y0:
            continue
        gx, gy = np.meshgrid(np.arange(x0, x1 + 1) + 0.5, np.arange(y0, y1 + 1) + 0.5)
        (ax, ay), (bx, by), (cx, cy) = q
        d = (by - cy) * (ax - cx) + (cx - bx) * (ay - cy)
        if abs(d) < 1e-12:
            continue
        l1 = ((by - cy) * (gx - cx) + (cx - bx) * (gy - cy)) / d
        l2 = ((cy - ay) * (gx - cx) + (ax - cx) * (gy - cy)) / d
        inside = (l1 >= 0) & (l2 >= 0) & (l1 + l2 <= 1)
        m[y0:y1 + 1, x0:x1 + 1] = np.maximum(m[y0:y1 + 1, x0:x1 + 1], inside.astype(np.float32))
    m = m[: H - H % ss, : W - W % ss].reshape(H // ss, ss, W // ss, ss).mean(axis=(1, 3))
    _TEXT_CACHE[key] = m
    return m


def stripes_mask(px=48, ratio=6.0, period=0.5):
    H = px
    W = int(px * ratio)
    y, x = np.mgrid[0:H, 0:W].astype(np.float32) / H
    return ((np.floor((x + y) / period) % 2) == 0).astype(np.float32)


def sample_mask(m, s, t):
    """s, t in 0..1 (t up). Bilinear."""
    H, W = m.shape
    x = np.clip(s * (W - 1), 0, W - 1)
    y = np.clip(t * (H - 1), 0, H - 1)
    x0, y0 = np.floor(x).astype(int), np.floor(y).astype(int)
    x1, y1 = np.minimum(x0 + 1, W - 1), np.minimum(y0 + 1, H - 1)
    fx, fy = x - x0, y - y0
    return (m[y0, x0] * (1 - fx) * (1 - fy) + m[y0, x1] * fx * (1 - fy) + m[y1, x0] * (1 - fx) * fy
            + m[y1, x1] * fx * fy)


def apply_decals(P, N, decals, color, rough, height, metal=None, wear=None):
    """World-space planar decals. Each decal: dict(mask, c, s, t, h, col, n, depth, rough)."""
    for d in decals:
        m = d["mask"]
        aspect = m.shape[1] / m.shape[0]
        c, s_dir, t_dir, n_dir = (np.asarray(d[k], dtype=np.float32) for k in ("c", "s", "t", "n"))
        rel = P - c
        ls = rel @ s_dir / d["h"]
        lt = rel @ t_dir / d["h"]
        ln = rel @ n_dir
        sel = (np.abs(ls) < aspect / 2) & (np.abs(lt) < 0.5) & (np.abs(ln) < d.get("depth", 0.3)) \
            & ((N @ n_dir) > d.get("facing", 0.35))
        if not sel.any():
            continue
        a = sample_mask(m, ls[sel] / aspect + 0.5, lt[sel] + 0.5) * d.get("alpha", 0.95)
        if wear is not None:
            a = a * (1 - 0.85 * wear[sel])
        col = srgb(d["col"])
        color[sel] = color[sel] * (1 - a[:, None]) + col * a[:, None]
        if "rough" in d:
            rough[sel] = rough[sel] * (1 - a) + d["rough"] * a
        if metal is not None:
            metal[sel] = metal[sel] * (1 - a)
        height[sel] += a * 0.00004


# ---------------------------------------------------------------------------
# Panel layouts
# ---------------------------------------------------------------------------
def groove(d, width):
    return np.exp(-(d / width) ** 2)


def seam_lines(coord, positions, width):
    d = np.full(coord.shape, 9.0, dtype=np.float32)
    for p in positions:
        d = np.minimum(d, np.abs(coord - p))
    return d


def rivet_rows(along, across, rows, spacing, radius):
    """Distance field to rivet heads placed on lines across == r for r in rows, every `spacing` along."""
    best = np.full(along.shape, 9.0, dtype=np.float32)
    for r in rows:
        da = (np.mod(along, spacing) - spacing / 2)
        dist = np.sqrt(da * da + (across - r) ** 2)
        best = np.minimum(best, dist)
    return best


def rounded_rect_sdf(u, v, u0, v0, u1, v1, r):
    cu, cv = (u0 + u1) / 2, (v0 + v1) / 2
    hu, hv = (u1 - u0) / 2 - r, (v1 - v0) / 2 - r
    qu, qv = np.abs(u - cu) - hu, np.abs(v - cv) - hv
    out = np.sqrt(np.maximum(qu, 0) ** 2 + np.maximum(qv, 0) ** 2) + np.minimum(np.maximum(qu, qv), 0)
    return out - r


# ---------------------------------------------------------------------------
# Texture synthesis per set
# ---------------------------------------------------------------------------
PAINT_RED = (0.53, 0.055, 0.045)
PAINT_WHITE = (0.80, 0.77, 0.69)
PAINT_GUNMETAL = (0.13, 0.135, 0.145)
PRIMER = (0.30, 0.31, 0.28)
BARE = (0.62, 0.62, 0.62)
SOOT = (0.025, 0.022, 0.02)
GRIME = (0.10, 0.085, 0.07)


def synth(tset, data, kinds_by_pid, density, ctx):
    res = data["mask"].shape[0]
    valid = data["mask"][:, :, 0] > 0.5
    data["occ"] = masked_blur(data["occ"], valid, 2)      # take the grain out of the AO/bevel bakes
    idx = np.nonzero(valid.ravel())[0]
    n = idx.size
    flat = {k: v.reshape(-1, 3)[idx] for k, v in data.items()}
    pu = (flat["uv"][:, 0] - 0.5) * 100.0
    pv = (flat["uv"][:, 1] - 0.5) * 100.0
    chart = np.rint(flat["uv"][:, 2] * 1e4).astype(np.int32)
    pid = np.rint(flat["pid"][:, 0] * 1e3).astype(np.int32)
    P = ((flat["pos"] - 0.5) * 20.0).astype(np.float32)
    N = flat["nrm"] * 2.0 - 1.0
    N /= np.maximum(np.linalg.norm(N, axis=1, keepdims=True), 1e-6)
    edge = np.clip((1.0 - flat["occ"][:, 0]) * 6.0, 0, 1)
    cavity = flat["occ"][:, 1]
    ao = flat["occ"][:, 2]
    kind_names = sorted(set(kinds_by_pid.values()))
    kind_id = {k: i for i, k in enumerate(kind_names)}
    lut = np.zeros(max(kinds_by_pid) + 2, dtype=np.int32)
    for p, k in kinds_by_pid.items():
        lut[p] = kind_id[k]
    kid = lut[np.clip(pid, 0, len(lut) - 1)]

    def is_kind(*names):
        m = np.zeros(n, dtype=bool)
        for nm in names:
            if nm in kind_id:
                m |= kid == kind_id[nm]
        return m

    log(f"synth {tset}: {n} texels")
    height = np.zeros(n, dtype=np.float32)
    color = np.zeros((n, 3), dtype=np.float32)
    rough = np.zeros(n, dtype=np.float32)
    metal = np.zeros(n, dtype=np.float32)
    big = fbm(P, 0.6, 4, seed=1)
    mid = fbm(P, 4.0, 4, seed=2)
    fine = fbm(P, 40.0, 3, seed=3)
    chipn = fbm(P, 18.0, 4, seed=4)

    # ---- painted sets ------------------------------------------------------
    if tset in ("hull", "wings"):
        base = np.tile(srgb(PAINT_RED), (n, 1))
        seam_d = np.full(n, 9.0, dtype=np.float32)
        rivet_d = np.full(n, 9.0, dtype=np.float32)
        hatch_d = np.full(n, 9.0, dtype=np.float32)
        panel_key = np.zeros(n, dtype=np.float32)

        if tset == "hull":
            f = is_kind("fuselage")
            vs = [5.15, 4.30, 3.40, 2.45, 1.52, -0.50, -1.10, -1.75]
            us = [-1.55, -1.05, -0.58, -0.24, 0.24, 0.58, 1.05, 1.55]
            sd = np.minimum(seam_lines(pv, vs, 1), seam_lines(pu, us, 1))
            seam_d[f] = sd[f]
            rd = np.minimum(rivet_rows(pu, pv, [s + o for s in vs for o in (-0.022, 0.022)], 0.06, 0.0),
                            rivet_rows(pv, pu, [s + o for s in us for o in (-0.022, 0.022)], 0.06, 0.0))
            rivet_d[f] = rd[f]
            panel_key[f] = cell_hash(np.searchsorted(sorted(vs), pv)[f] * 1.0, np.searchsorted(us, pu)[f] * 1.0, 7)
            hatches = [(0.28, 3.50, 0.56, 4.15), (-0.56, 3.50, -0.28, 4.15), (0.80, -1.65, 1.20, -1.15),
                       (-1.20, -1.65, -0.80, -1.15), (0.62, 2.55, 0.98, 2.95), (-0.98, 2.55, -0.62, 2.95),
                       (-0.16, -1.42, 0.16, -1.02)]
            for (u0, v0, u1, v1) in hatches:
                sdf = rounded_rect_sdf(pu, pv, u0, v0, u1, v1, 0.035)
                hatch_d[f] = np.minimum(hatch_d[f], np.abs(sdf[f]))
                inner = rounded_rect_sdf(pu, pv, u0 + 0.025, v0 + 0.025, u1 - 0.025, v1 - 0.025, 0.02)
                fast = np.minimum(rivet_rows(pu, inner * 0 + pv, [v0 + 0.018, v1 - 0.018], 0.08, 0),
                                  rivet_rows(pv, pu, [u0 + 0.018, u1 - 0.018], 0.08, 0))
                inbox = (sdf < 0.0) & f
                rivet_d[inbox] = np.minimum(rivet_d[inbox], fast[inbox])
            # fuel cap
            cap = np.sqrt(pu ** 2 + (pv + 1.75 + 0.30) ** 2)
            hatch_d[f] = np.minimum(hatch_d[f], np.abs(cap - 0.06)[f])
            # belly doors in world XY (downward faces)
            down = (N[:, 2] < -0.35) & f
            for (x0, y0, x1, y1) in ((-0.17, 3.30, 0.17, 4.25), (0.20, -0.25, 0.55, 1.05), (-0.55, -0.25, -0.20, 1.05)):
                sdf = rounded_rect_sdf(P[:, 0], P[:, 1], x0, y0, x1, y1, 0.03)
                hatch_d[down] = np.minimum(hatch_d[down], np.abs(sdf[down]) * 0.8)
            door_mid = down & (np.abs(P[:, 0]) < 0.004) & (P[:, 1] > 3.30) & (P[:, 1] < 4.25)
            hatch_d[door_mid] = 0.0

            # generic grids for the other painted parts
            for kname, su, sv in (("cowl", 0.85, 0.55), ("fin", 9.0, 0.32), ("pylon", 9.0, 9.0),
                                  ("gunpod", 0.7, 0.6), ("pod", 0.5, 0.45), ("intake", 9.0, 9.0),
                                  ("fairing", 9.0, 0.5), ("strake", 9.0, 0.6), ("collar", 0.6, 9.0)):
                m = is_kind(kname)
                if not m.any():
                    continue
                du = np.abs(np.mod(pu + su / 2, su) - su / 2)
                dv = np.abs(np.mod(pv + sv / 2, sv) - sv / 2)
                seam_d[m] = np.minimum(du, dv)[m]
                rivet_d[m] = np.minimum(np.sqrt((np.mod(pu, 0.07) - 0.035) ** 2 + (dv - 0.022) ** 2),
                                        np.sqrt((np.mod(pv, 0.07) - 0.035) ** 2 + (du - 0.022) ** 2))[m]
                panel_key[m] = cell_hash(np.floor(pu / su), np.floor(pv / sv), 9)[m]

            # livery
            white = np.zeros(n, dtype=bool)
            white |= f & (P[:, 1] > 5.05)
            stripe_w = 0.075 - 0.035 * np.clip((pv - 1.6) / 3.6, 0, 1)
            stripe = f & (pv > 1.58) & (pv < 5.05) & (np.abs(pu) < stripe_w)
            pin = f & (pv > 1.58) & (pv < 5.05) & (np.abs(np.abs(pu) - stripe_w - 0.018) < 0.007)
            white |= stripe
            white |= is_kind("fin") & ((P[:, 2] > 1.22) | (P[:, 2] < -0.98))
            white |= is_kind("pod") & (P[:, 1] > -2.86)
            dark = (f | is_kind("gunpod")) & (N[:, 2] < -0.55) & (P[:, 1] < 1.35) & (P[:, 1] > -2.6)
            cowl_in = is_kind("cowl") & ((N[:, 0] * P[:, 0] + N[:, 2] * (P[:, 2] - common.ENGINE_Z)) < 0)
            base[white] = srgb(PAINT_WHITE)
            base[dark | cowl_in] = srgb(PAINT_GUNMETAL)
            base[pin] = srgb((0.05, 0.05, 0.05))
        else:   # wings
            w = is_kind("wing")
            t = np.clip((pu + 0.25) / (common.WING_SPAN + 0.25), 0, 1)
            chord = 1.48 - 0.58 * t
            frac = np.abs(pv) / chord
            ribs = [0.35, 1.25, 2.15, 3.05]
            sd = np.minimum(seam_lines(pu, ribs, 1), np.abs(frac - 0.74) * chord)
            sd = np.where((frac > 0.74) & (pu > 1.25), np.minimum(sd, np.abs(pu - 1.25)), sd)
            seam_d[w] = sd[w]
            spars = np.minimum(np.abs(frac - 0.22), np.abs(frac - 0.62)) * chord
            rivet_d[w] = np.minimum(np.sqrt((np.mod(pu, 0.065) - 0.0325) ** 2 + spars ** 2),
                                    rivet_rows(pv, pu, [r + o for r in ribs for o in (-0.02, 0.02)], 0.065, 0))[w]
            panel_key[w] = cell_hash(np.searchsorted(ribs, pu) * 1.0, (frac > 0.74) * 1.0, 11)[w]
            top = w & (pv < 0)
            walk = top & (pu > 0.15) & (pu < 1.05) & (frac > 0.30) & (frac < 0.70)
            walk_edge = walk & ((np.abs(pu - 0.15) < 0.012) | (np.abs(pu - 1.05) < 0.012)
                                | (np.abs(frac - 0.30) * chord < 0.012) | (np.abs(frac - 0.70) * chord < 0.012))
            base[walk] = srgb((0.09, 0.085, 0.08))
            base[walk_edge] = srgb((0.75, 0.72, 0.62))
            ep = is_kind("endplate")
            base[ep] = srgb(PAINT_WHITE)
            band = ep & (np.abs(P[:, 2] - 0.135) > 0.30)
            base[band] = srgb(PAINT_RED)
            le = w & (frac < 0.035)
            ctx["le_erosion"] = le

        # paint variation
        tint = (panel_key - 0.5)[:, None] * np.array([0.10, 0.06, 0.06], dtype=np.float32)
        base = base * (1.0 + tint)
        fade = smooth(0.35, 0.75, big) * 0.22 + np.clip(N[:, 2], 0, 1) * 0.08
        base = lerp(base, base * 0.55 + srgb((0.62, 0.52, 0.48)) * 0.45, fade)
        base *= (0.92 + 0.16 * mid)[:, None]

        # height: seams, hatches, rivets
        height -= 0.0015 * groove(seam_d, 0.0042)
        height -= 0.0018 * groove(hatch_d, 0.0045)
        height += 0.0007 * (1 - smooth(0.003, 0.0065, rivet_d))
        line = np.maximum(groove(seam_d, 0.0035), groove(hatch_d, 0.0038))

        # wear: chips on convex edges, along seams and at the leading edges
        expo = np.clip(edge * 1.2, 0, 1) * smooth(0.6, 0.95, cavity)
        expo += 0.45 * groove(seam_d, 0.010) + 0.55 * groove(hatch_d, 0.012)
        expo += 0.35 * np.clip(N[:, 1], 0, 1) * (P[:, 1] > 3.0)
        if "le_erosion" in ctx:
            expo += 0.45 * ctx["le_erosion"]
        expo *= 0.6 + 0.8 * smooth(0.45, 0.75, big)          # wear clusters in patches, not everywhere
        wv = chipn + 0.38 * np.clip(expo, 0, 1.4) - 0.12
        chips = smooth(0.67, 0.70, wv)
        bare = smooth(0.73, 0.76, wv)
        color[:] = base * (1 - 0.35 * line)[:, None]
        color = lerp(color, np.broadcast_to(srgb(PRIMER), color.shape), chips * 0.9)
        color = lerp(color, np.broadcast_to(srgb(BARE), color.shape), bare)
        metal[:] = bare * 0.9
        height -= 0.00025 * chips
        rough[:] = 0.36 + 0.10 * mid + 0.06 * fine
        rough = np.where(bare > 0.5, 0.32 + 0.1 * fine, rough)
        rough = np.where((chips > 0.5) & (bare < 0.5), 0.75, rough)
        if tset == "hull":
            rough[pin] = 0.4
        wear = chips
    elif tset == "metal":
        base = np.tile(srgb((0.20, 0.205, 0.215)), (n, 1))
        brushed = fbm(np.stack([pu * 0.3, pv * 25.0, np.zeros(n, np.float32)], 1), 6.0, 3, seed=12)
        base *= (0.85 + 0.3 * brushed)[:, None]
        dark_parts = is_kind("bore", "duct", "switch")
        base[dark_parts] = srgb((0.035, 0.035, 0.04))
        eng = is_kind("engine")
        su, sv = 0.55, 0.35
        du = np.abs(np.mod(pu + su / 2, su) - su / 2)
        dv = np.abs(np.mod(pv + sv / 2, sv) - sv / 2)
        seam_d = np.where(eng, np.minimum(du, dv), 9.0)
        rivet_d = np.where(eng, np.sqrt((np.mod(pu, 0.06) - 0.03) ** 2 + (dv - 0.02) ** 2), 9.0)
        height -= 0.001 * groove(seam_d, 0.0025)
        height += 0.0005 * (1 - smooth(0.002, 0.0045, rivet_d))
        # heat tint toward the nozzle
        heat = smooth(-3.3, -3.95, P[:, 1]) * is_kind("engine", "nozzle", "petals", "metal")
        tint = np.stack([0.9 - 0.5 * heat, 0.75 - 0.55 * heat, 0.55 + 0.35 * heat], 1)
        base = lerp(base, base * tint * 1.4, heat * 0.8)
        bar = is_kind("barrel")
        mz = smooth(5.6, 6.5, P[:, 1]) * bar
        base = lerp(base, base * np.array([1.2, 0.95, 1.4], dtype=np.float32), mz * 0.6)
        wear_edge = np.clip(edge * 2.0, 0, 1) * smooth(0.5, 0.9, cavity)
        color[:] = lerp(base, np.broadcast_to(srgb((0.55, 0.55, 0.56)), base.shape),
                        wear_edge * (0.4 + 0.6 * smooth(0.4, 0.7, chipn)))
        metal[:] = 0.92
        metal[dark_parts] = 0.4
        rough[:] = 0.42 + 0.12 * mid - 0.15 * wear_edge + 0.05 * brushed
        wear = wear_edge * 0
    else:   # cockpit
        base = np.tile(srgb((0.20, 0.215, 0.23)), (n, 1))
        kinds_col = {
            "seat": (0.085, 0.08, 0.075), "strap": (0.34, 0.32, 0.22), "yellow": (0.85, 0.62, 0.05),
            "boot": (0.04, 0.04, 0.04), "grip": (0.06, 0.06, 0.06), "hood": (0.05, 0.05, 0.055),
            "bezel": (0.06, 0.065, 0.07), "wiring": (0.05, 0.05, 0.05), "panel": (0.15, 0.16, 0.17),
            "seatframe": (0.17, 0.18, 0.19), "frame": (0.24, 0.25, 0.26),
        }
        for k, c in kinds_col.items():
            m = is_kind(k)
            base[m] = srgb(c)
        yel = is_kind("yellow")
        stripes = (np.mod(P[:, 0] * 14 + P[:, 1] * 14 + P[:, 2] * 14, 1.0) < 0.5) & yel
        base[stripes] = srgb((0.03, 0.03, 0.03))
        wire = is_kind("wiring")
        bands = wire & (np.mod(P[:, 1] * 3.0, 1.0) < 0.06)
        base[bands] = srgb((0.6, 0.1, 0.05))
        floor = is_kind("tub") & (P[:, 2] < -0.30)
        tread = floor & (np.sqrt((np.mod(P[:, 0], 0.03) - 0.015) ** 2 + (np.mod(P[:, 1], 0.03) - 0.015) ** 2) < 0.006)
        height += 0.0006 * tread
        base[floor] *= 0.6
        seat = is_kind("seat")
        stitch = seat & (np.abs(np.mod(pu + 0.06, 0.12) - 0.06) < 0.003)
        height -= 0.0008 * seat * groove(np.abs(np.mod(pu + 0.06, 0.12) - 0.06), 0.004)
        base[stitch] = srgb((0.3, 0.28, 0.25))
        weave = is_kind("strap") * (np.mod(pv * 300, 1.0) < 0.5)
        height += 0.00015 * weave
        tubp = is_kind("tub", "panel")
        su = 0.35
        du = np.abs(np.mod(pu + su / 2, su) - su / 2)
        dv = np.abs(np.mod(pv + su / 2, su) - su / 2)
        sd = np.where(tubp, np.minimum(du, dv), 9.0)
        height -= 0.0008 * groove(sd, 0.002)
        height += 0.0004 * tubp * (1 - smooth(0.0015, 0.0035, np.sqrt((np.mod(pu, 0.05) - 0.025) ** 2 + (dv - 0.012) ** 2)))
        base *= (0.9 + 0.2 * mid)[:, None]
        wear_edge = np.clip(edge * 2.0, 0, 1) * smooth(0.6, 0.95, cavity) * smooth(0.45, 0.6, chipn)
        soft = is_kind("seat", "strap", "boot", "grip", "wiring")
        wear_edge[soft] = 0
        color[:] = lerp(base, np.broadcast_to(srgb((0.5, 0.5, 0.5)), base.shape), wear_edge)
        metal[:] = wear_edge * 0.9
        rough[:] = 0.55 + 0.15 * mid
        rough[soft] = 0.85
        rough[is_kind("hood")] = 0.92
        rough[yel] = 0.45
        wear = wear_edge

    # ---- common: grime, AO, scorch, decals ----------------------------------
    grime = np.clip((1 - cavity) * 1.6 + (1 - ao) * 0.7, 0, 1) * (0.55 + 0.45 * mid)
    if tset in ("hull", "wings"):
        streak = fbm(P, 3.0, 3, seed=21, stretch=(9.0, 0.6, 9.0))
        grime += 0.35 * smooth(0.55, 0.85, streak) * smooth(0.4, 0.8, mid)
        grime += 0.25 * groove(np.minimum(seam_d, hatch_d), 0.01)
    grime = np.clip(grime, 0, 1)
    color = lerp(color, np.broadcast_to(srgb(GRIME), color.shape), grime * 0.55)
    rough = rough + 0.2 * grime
    for (src, radius, k) in ctx.get("scorch", []):
        d = np.linalg.norm(P - np.asarray(src, dtype=np.float32), axis=1)
        s = (1 - smooth(radius * 0.2, radius, d)) * (0.6 + 0.4 * fbm(P, 9.0, 2, seed=33)) * k
        color = lerp(color, np.broadcast_to(srgb(SOOT), color.shape), np.clip(s, 0, 0.95))
        rough = rough + 0.25 * s
        metal = metal * (1 - 0.6 * s)
    decals = [d for d in ctx.get("decals", []) if d.get("set", "hull") == tset]
    apply_decals(P, N, decals, color, rough, height, metal, wear)
    occl = np.clip(0.35 + 0.65 * ao, 0, 1) * np.clip(0.55 + 0.45 * cavity / 0.9, 0, 1)
    color = color * occl[:, None]

    out = {}
    out["color"] = scatter(idx, to_srgb(color), res, 3)
    orm = np.stack([occl, np.clip(rough, 0.04, 1.0), np.clip(metal, 0, 1)], 1)
    out["orm"] = scatter(idx, orm, res, 3)
    out["normal"] = normal_from_height(scatter(idx, height[:, None], res, 1)[:, :, 0],
                                       scatter(idx, chart[:, None].astype(np.float32) + 1, res, 1)[:, :, 0],
                                       valid, density, res)
    for k in out:
        out[k] = dilate(out[k], valid, PAD_PX.get(res, max(2, res // 512)) + 2)
    return out


def masked_blur(img, valid, passes):
    """3x3 box blur restricted to covered texels (normalised convolution)."""
    w = valid.astype(np.float32)[:, :, None]
    acc = img * w
    for _ in range(passes):
        a = acc.copy()
        ww = w.copy()
        for dy, dx in ((0, 1), (0, -1), (1, 0), (-1, 0), (1, 1), (1, -1), (-1, 1), (-1, -1)):
            a += np.roll(np.roll(acc, dy, 0), dx, 1)
            ww += np.roll(np.roll(w, dy, 0), dx, 1)
        acc = a / np.maximum(ww, 1e-6) * w
    return np.where(valid[:, :, None], acc, img)


def scatter(idx, values, res, ch):
    img = np.zeros((res * res, ch), dtype=np.float32)
    img[idx] = values
    return img.reshape(res, res, ch)


def normal_from_height(h, chart, valid, density, res):
    """Tangent-space normal from a metric height map. Gradient only within a chart."""
    gx = np.zeros_like(h)
    gy = np.zeros_like(h)
    same_r = (chart[:, 1:] == chart[:, :-1]) & valid[:, 1:] & valid[:, :-1]
    dxf = np.where(same_r, h[:, 1:] - h[:, :-1], 0.0)
    gx[:, 1:-1] = 0.5 * (dxf[:, 1:] + dxf[:, :-1])
    gx[:, 0] = dxf[:, 0]
    gx[:, -1] = dxf[:, -1]
    same_u = (chart[1:, :] == chart[:-1, :]) & valid[1:, :] & valid[:-1, :]
    dyf = np.where(same_u, h[1:, :] - h[:-1, :], 0.0)
    gy[1:-1, :] = 0.5 * (dyf[1:, :] + dyf[:-1, :])
    gy[0, :] = dyf[0, :]
    gy[-1, :] = dyf[-1, :]
    gx *= density
    gy *= density
    n = np.stack([-gx, -gy, np.ones_like(h)], -1)
    n /= np.linalg.norm(n, axis=-1, keepdims=True)
    return n * 0.5 + 0.5


def dilate(img, valid, steps):
    img = img.copy()
    filled = valid.copy()
    for _ in range(steps):
        new = filled.copy()
        for dy, dx in ((0, 1), (0, -1), (1, 0), (-1, 0)):
            src = np.roll(np.roll(filled, dy, 0), dx, 1)
            take = src & ~new
            if take.any():
                img[take] = np.roll(np.roll(img, dy, 0), dx, 1)[take]
                new |= take
        filled = new
    return img


# ---------------------------------------------------------------------------
# Image IO + materials
# ---------------------------------------------------------------------------
def save_image(name, arr, path, colorspace, fmt):
    res = arr.shape[0]
    img = bpy.data.images.get(name) or bpy.data.images.new(name, res, res, alpha=False)
    if img.size[0] != res:
        img.scale(res, res)
    # colourspace first: changing it on a generated image regenerates (blanks) the pixel buffer
    img.colorspace_settings.name = colorspace
    rgba = np.ones((res, res, 4), dtype=np.float32)
    rgba[:, :, :3] = arr
    img.pixels.foreach_set(rgba.ravel())
    img.update()
    img.filepath_raw = path
    img.file_format = fmt
    try:
        img.save(filepath=path, quality=92)
    except TypeError:
        img.save(filepath=path)
    img.source = "FILE"
    img.filepath = path
    img.reload()
    img.colorspace_settings.name = colorspace
    return img


def textured_material(name, color_img, orm_img, normal_img, clearcoat=0.0, normal_strength=1.0):
    mat = new_material(name)
    nt = mat.node_tree
    b = principled(mat)
    for l in list(nt.links):
        if l.to_node == b and l.to_socket.name in ("Base Color", "Roughness", "Metallic", "Normal"):
            nt.links.remove(l)
    tc = nt.nodes.new("ShaderNodeTexImage")
    tc.image = color_img
    to = nt.nodes.new("ShaderNodeTexImage")
    to.image = orm_img
    tn = nt.nodes.new("ShaderNodeTexImage")
    tn.image = normal_img
    sep = nt.nodes.new("ShaderNodeSeparateColor")
    nm = nt.nodes.new("ShaderNodeNormalMap")
    nm.uv_map = "UVMap"
    nm.inputs["Strength"].default_value = normal_strength
    nt.links.new(tc.outputs["Color"], b.inputs["Base Color"])
    nt.links.new(to.outputs["Color"], sep.inputs["Color"])
    nt.links.new(sep.outputs["Green"], b.inputs["Roughness"])
    nt.links.new(sep.outputs["Blue"], b.inputs["Metallic"])
    nt.links.new(tn.outputs["Color"], nm.inputs["Color"])
    nt.links.new(nm.outputs["Normal"], b.inputs["Normal"])
    if clearcoat:
        b.inputs["Coat Weight"].default_value = clearcoat
        b.inputs["Coat Roughness"].default_value = 0.3
    return mat


def make_screen_atlas(path, size=512):
    """3x3 grid of display pages + colour swatches for indicator lights."""
    import numpy as np  # noqa: F811
    y, x = np.mgrid[0:size, 0:size].astype(np.float32)
    c = size / 3.0
    cx, cy = np.floor(x / c), np.floor(y / c)
    lx, ly = (x - cx * c) / c * 2 - 1, (y - cy * c) / c * 2 - 1     # -1..1 within a cell
    img = np.zeros((size, size, 3), dtype=np.float32)
    img[:] = (0.004, 0.018, 0.016)
    teal = np.array([0.15, 1.0, 0.7], np.float32)
    dim = np.array([0.03, 0.35, 0.25], np.float32)
    amber = np.array([1.0, 0.55, 0.08], np.float32)
    red = np.array([1.0, 0.08, 0.05], np.float32)
    white = np.array([0.9, 0.95, 1.0], np.float32)

    def put(mask, col):
        img[mask] = col

    border = (np.abs(lx) > 0.96) | (np.abs(ly) > 0.96)
    r = np.hypot(lx, ly)
    a = np.arctan2(ly, lx)
    # (0,2) PFD: horizon + pitch ladder + heading tape
    m = (cx == 0) & (cy == 2)
    put(m & (ly < 0.1 * lx - 0.05), (0.03, 0.07, 0.03))
    put(m & (np.abs(ly - 0.1 * lx + 0.05) < 0.012), teal)
    for k in (-0.5, -0.25, 0.25, 0.5):
        put(m & (np.abs(ly - 0.1 * lx + 0.05 - k) < 0.008) & (np.abs(lx) < 0.25), dim * 2)
    put(m & (np.abs(ly + 0.05) < 0.012) & (np.abs(lx) < 0.3) & (np.abs(lx) > 0.08), amber)
    put(m & (ly > 0.78) & (np.mod((lx + 1) * 12, 1) < 0.1), teal)
    put(m & (np.abs(lx) > 0.72) & (np.abs(lx) < 0.92) & (np.abs(ly) < 0.6) & (np.mod((ly + 1) * 10, 1) < 0.1), dim * 2)
    # (1,2) radar
    m = (cx == 1) & (cy == 2)
    for rr in (0.3, 0.6, 0.9):
        put(m & (np.abs(r - rr) < 0.012), dim * 1.5)
    put(m & ((np.abs(lx) < 0.006) | (np.abs(ly) < 0.006)) & (r < 0.9), dim)
    sweep = np.mod(a - 0.9, 2 * np.pi)
    sw = m & (r < 0.9) & (sweep < 0.7)
    img[sw] = teal * (0.15 + 0.6 * (1 - sweep[sw] / 0.7))[:, None]
    for (bx, by, col) in ((0.3, 0.4, amber), (-0.5, 0.2, amber), (0.1, -0.6, red), (-0.2, -0.3, teal)):
        put(m & (np.hypot(lx - bx, ly - by) < 0.045), col)
    # (2,2) engine page: bars + arcs
    m = (cx == 2) & (cy == 2)
    vals = [0.72, 0.55, 0.9, 0.35]
    for i, v in enumerate(vals):
        x0 = -0.8 + i * 0.42
        bar = m & (lx > x0) & (lx < x0 + 0.26) & (ly > -0.8) & (ly < -0.8 + 1.3 * v)
        put(bar, amber if v > 0.85 else teal)
        put(m & (lx > x0) & (lx < x0 + 0.26) & (np.abs(ly + 0.82) < 0.01), dim * 2)
    put(m & (np.abs(np.hypot(lx, ly - 0.55) - 0.3) < 0.015) & (ly > 0.55), teal)
    # (0,1) systems text
    m = (cx == 0) & (cy == 1)
    row = np.floor((ly + 1) * 7)
    frac = np.mod((ly + 1) * 7, 1)
    length = 0.4 + 0.5 * np.mod(row * 0.37, 1)
    glyph = np.mod(np.floor((lx + 1) * 22), 5) != 4
    put(m & (frac > 0.3) & (frac < 0.7) & (lx > -0.85) & (lx < -0.85 + 1.7 * length) & glyph,
        np.where((np.mod(row, 3) == 0)[..., None], amber, teal)[m & (frac > 0.3) & (frac < 0.7) & (lx > -0.85)
                                                                  & (lx < -0.85 + 1.7 * length) & glyph])
    # (1,1) nav map
    m = (cx == 1) & (cy == 1)
    put(m & ((np.mod((lx + 1) * 5, 1) < 0.04) | (np.mod((ly + 1) * 5, 1) < 0.04)), dim * 0.6)
    pts = [(-0.7, -0.6), (-0.2, -0.1), (0.3, 0.0), (0.6, 0.6)]
    for (ax, ay), (bx, by) in zip(pts, pts[1:]):
        t = np.clip(((lx - ax) * (bx - ax) + (ly - ay) * (by - ay)) / ((bx - ax) ** 2 + (by - ay) ** 2), 0, 1)
        d = np.hypot(lx - (ax + t * (bx - ax)), ly - (ay + t * (by - ay)))
        put(m & (d < 0.015), amber)
    put(m & (np.abs(lx + 0.2) < 0.05) & (np.abs(ly + 0.1) < 0.05), white)
    # (2,1) round gauge
    m = (cx == 2) & (cy == 1)
    put(m & (np.abs(r - 0.8) < 0.02), dim * 2)
    ticks = (np.mod((a + np.pi) / (2 * np.pi) * 24, 1) < 0.12) & (r > 0.66) & (r < 0.78)
    put(m & ticks, teal)
    needle = m & (np.abs(np.sin(a - 0.6)) * r < 0.02) & (np.cos(a - 0.6) > 0) & (r < 0.7)
    put(needle, amber)
    # (1,0) label strip, (2,0) warning grid
    m = (cx == 2) & (cy == 0)
    gx, gy = np.floor((lx + 1) * 2), np.floor((ly + 1) * 3)
    cell_on = np.mod(gx * 3 + gy, 4)
    cell_in = (np.mod((lx + 1) * 2, 1) > 0.1) & (np.mod((lx + 1) * 2, 1) < 0.9) & \
              (np.mod((ly + 1) * 3, 1) > 0.15) & (np.mod((ly + 1) * 3, 1) < 0.85)
    put(m & cell_in & (cell_on == 0), amber * 0.9)
    put(m & cell_in & (cell_on == 1), (0.05, 0.25, 0.1))
    put(m & cell_in & (cell_on >= 2), (0.08, 0.06, 0.04))
    # solid swatches in the bottom-left corner (u, v in 0..0.32 x 0..0.08)
    u, v = x / size, y / size
    for (u0, col) in ((0.02, amber), (0.10, red), (0.18, np.array([0.1, 1.0, 0.3], np.float32)), (0.26, white)):
        put((u >= u0) & (u <= u0 + 0.04) & (v >= 0.02) & (v <= 0.06), col)
    put(border & ~((cx == 0) & (cy == 0)), (0.02, 0.12, 0.09))
    # scanline texture
    img *= (0.85 + 0.15 * (np.mod(y, 3) < 2))[..., None]
    arr = to_srgb(img)
    return save_image("Screen_Atlas", arr, path, "sRGB", "PNG")


def hook_screen_material(img):
    mat = MATS["Screen_Glow"]
    nt = mat.node_tree
    b = principled(mat)
    tex = nt.nodes.new("ShaderNodeTexImage")
    tex.image = img
    nt.links.new(tex.outputs["Color"], b.inputs["Emission Color"])
    b.inputs["Emission Strength"].default_value = 1.8
    b.inputs["Roughness"].default_value = 0.25


# ---------------------------------------------------------------------------
def run(out_dir, ctx, scale=1.0):
    os.makedirs(out_dir, exist_ok=True)
    setup_cycles()
    for p in PARTS:
        if p.tset and p.uv == "box":
            box_project(p.obj)
    stats = {}
    for tset in ("hull", "wings", "metal", "cockpit"):
        parts = [p for p in PARTS if p.tset == tset]
        res = int(SET_RES[tset] * scale)
        density = pack_set(parts, res)
        data = bake_set(tset, parts, res)
        kinds = {p.pid: p.kind for p in parts}
        out = synth(tset, data, kinds, density, ctx)
        del data
        name = SET_MATERIAL[tset]
        ci = save_image(f"{name}_BaseColor", out["color"], os.path.join(out_dir, f"{name}_BaseColor.jpg"), "sRGB", "JPEG")
        oi = save_image(f"{name}_ORM", out["orm"], os.path.join(out_dir, f"{name}_ORM.jpg"), "Non-Color", "JPEG")
        ni = save_image(f"{name}_Normal", out["normal"], os.path.join(out_dir, f"{name}_Normal.png"), "Non-Color", "PNG")
        textured_material(name, ci, oi, ni, clearcoat=0.25 if tset in ("hull", "wings") else 0.0)
        stats[tset] = (res, density)
        log(f"{tset}: {res}px, {density:.0f} px/m")
    atlas = make_screen_atlas(os.path.join(out_dir, "Screen_Atlas.png"))
    hook_screen_material(atlas)
    return stats
