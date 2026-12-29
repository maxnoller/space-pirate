"""Mesh kit: a small face-list builder whose primitives write metric UVs and vertex colours directly.

Everything is flat-shaded hard-surface geometry with one-segment chamfers; `to_object` adds weighted normals, so the
chamfers catch light like real machined edges at very few triangles.
Vertex colour = livery tint (linear) x baked ambient occlusion.
"""

import contextlib
import math
import random

import bmesh
import bpy
from mathutils import Matrix, Vector
from mathutils.bvhtree import BVHTree

from marlin import common
from marlin.common import TAU, rot_to
from marlin.texturing import srgb

from .tiles import ATLAS, METERS, ROWS, SWATCHES

PAINT, METAL = "Ship_Paint", "Ship_Metal"
SHULL, SMETAL, SOLAR = "Station_Hull", "Station_Metal", "Station_Solar"
LIGHTS, GLASS, GLOW = "Lights", "Canopy_Glass", "Engine_Glow"

NODES = []      # MB instances in creation order
MARKERS = []    # (name, matrix, props, parent)
COLS = []       # (name, verts, faces, parent node name or None)


def reset(seed=1):
    NODES.clear()
    MARKERS.clear()
    COLS.clear()
    random.seed(seed)


def col(r, g, b):
    """sRGB livery colour -> linear vertex tint. The paint texture averages about 0.78, so lift a little."""
    return tuple(float(min(c * 1.25, 1.0)) for c in srgb((r, g, b)))


WHITE = (1.0, 1.0, 1.0)
GREY = col(0.62, 0.63, 0.64)
DARK = col(0.27, 0.28, 0.30)
BLACK = col(0.13, 0.13, 0.14)
STEEL = (1.0, 1.0, 1.0)
# centre (u, v) and size in tile units of a featureless panel per texture set, for parts that must stay smooth
PLAIN = {PAINT: (0.093, 0.092, 0.16), METAL: (0.915, 0.455, 0.14), SHULL: (0.539, 0.725, 0.18), SMETAL: (0.779, 0.319, 0.08)}


class Row:
    """Face segment mapped onto a strip of the emissive atlas; `h` = strip height in metres (None: fit the face)."""

    def __init__(self, name, h=None, off=None):
        self.name, self.h = name, h
        self.off = random.random() if off is None else off


def swatch_uv(name):
    a, h = ROWS["swatch"]
    return ((SWATCHES.index(name) * 64 + 32) / ATLAS, (a + h / 2) / ATLAS)


class MB:
    """One exported mesh node."""

    def __init__(self, name, origin=(0, 0, 0), parent=None, rot=None, uv_scale=1.0, props=None):
        self.name, self.parent, self.props = name, parent, props or {}
        self.matrix = Matrix.Translation(Vector(origin)) @ (rot.to_4x4() if rot is not None else Matrix.Identity(4))
        self.M = Matrix.Identity(4)
        self.uv_scale = uv_scale
        self._plain = False
        self.v, self.f, self.uv, self.m, self.c, self.sm = [], [], [], [], [], []
        NODES.append(self)

    # ---- transforms
    @contextlib.contextmanager
    def at(self, loc=(0, 0, 0), rot=None, scale=None):
        """Nested local frame. rot: Matrix (3x3/4x4) or None."""
        old = self.M
        m = Matrix.Translation(Vector(loc))
        if rot is not None:
            m = m @ rot.to_4x4()
        if scale is not None:
            m = m @ Matrix.Diagonal((*scale, 1.0))
        self.M = old @ m
        yield self
        self.M = old

    @contextlib.contextmanager
    def plain(self):
        """Solids made inside use a featureless panel of the texture (radiators, blades): no greeble noise."""
        self._plain = True
        yield self
        self._plain = False

    # ---- low level
    def emit(self, verts, faces, uvs=None, mat=PAINT, tint=WHITE, smooth=True, mats=None):
        """verts in the local frame, outward-wound faces, optional per-corner uvs (0..1 space)."""
        base = len(self.v)
        flip = self.M.determinant() < 0
        self.v += [self.M @ Vector(p) for p in verts]
        off = (random.random(), random.random())
        k = self.uv_scale / METERS.get(mat, 10.0)
        if self._plain and mat in PLAIN:
            vs = [Vector(p) for p in verts]
            c = sum(vs, Vector()) / len(vs)
            ext = max((p - c).length for p in vs)
            pu, pv, ps = PLAIN[mat]
            verts, k, off = vs, ps / (2 * ext), (pu, pv)
            self._shift = c
        else:
            self._shift = Vector()
        for fi, f in enumerate(faces):
            fmat = mats[fi] if mats else mat
            if uvs is not None and uvs[fi] is not None:
                uv = list(uvs[fi])
            elif isinstance(fmat, str) and fmat in METERS:
                uv = self._box_uv([Vector(verts[i]) - self._shift for i in f], self.uv_scale / METERS[fmat] if mats else k, off)
            else:
                uv = [(0.0, 0.0)] * len(f)
            idx = [base + i for i in f]
            if flip:
                idx.reverse()
                uv.reverse()
            self.f.append(idx)
            self.uv.append(uv)
            self.m.append(fmat)
            self.c.append(tint if not isinstance(tint, list) else tint[fi])
            self.sm.append(smooth)

    @staticmethod
    def _box_uv(ps, k, off):
        n = Vector((0, 0, 0))
        ps = [Vector(p) for p in ps]
        for i in range(1, len(ps) - 1):
            n += (ps[i] - ps[0]).cross(ps[i + 1] - ps[0])
        ax = max(range(3), key=lambda i: abs(n[i]) + (0.001 if i == 2 else 0))
        s = 1 if n[ax] >= 0 else -1
        if ax == 0:
            return [(s * p.y * k + off[0], p.z * k + off[1]) for p in ps]
        if ax == 1:
            return [(-s * p.x * k + off[0], p.z * k + off[1]) for p in ps]
        return [(s * p.x * k + off[0], p.y * k + off[1]) for p in ps]

    # ---- solids
    def solid(self, verts, faces, ch=0.0, mat=PAINT, tint=WHITE, drop=None):
        """Convex or concave closed polyhedron, chamfered. drop(normal, center) -> True removes a hidden face."""
        bm = bmesh.new()
        vs = [bm.verts.new(p) for p in verts]
        for f in faces:
            bm.faces.new([vs[i] for i in f])
        bmesh.ops.recalc_face_normals(bm, faces=bm.faces)
        if ch > 0:
            edges = [e for e in bm.edges if len(e.link_faces) == 2 and e.calc_face_angle(0) > math.radians(20)]
            bmesh.ops.bevel(bm, geom=edges, offset=ch, offset_type="OFFSET", segments=1, profile=0.5,
                            affect="EDGES", clamp_overlap=True)
        if drop:
            bm.normal_update()
            kill = [f for f in bm.faces if drop(f.normal, f.calc_center_median())]
            bmesh.ops.delete(bm, geom=kill, context="FACES")
        bm.verts.index_update()
        self.emit([v.co.copy() for v in bm.verts], [[v.index for v in f.verts] for f in bm.faces], mat=mat, tint=tint)
        bm.free()

    def box(self, c, s, ch=0.03, mat=PAINT, tint=WHITE, rot=None, top=(1, 1), shift=(0, 0), drop=None):
        """Box centre/size. top: x/y scale of the upper face, shift: offset of the upper face (tapered housings)."""
        x, y, z = (q / 2 for q in s)
        v = [(-x, -y, -z), (x, -y, -z), (x, y, -z), (-x, y, -z)]
        v += [(a * top[0] + shift[0], b * top[1] + shift[1], z) for a, b, _ in v]
        fs = [(3, 2, 1, 0), (4, 5, 6, 7), (0, 1, 5, 4), (1, 2, 6, 5), (2, 3, 7, 6), (3, 0, 4, 7)]
        with self.at(c, rot):
            self.solid(v, fs, min(ch, 0.24 * min(s)), mat, tint, drop)

    def prism(self, poly, t0, t1, axis="Y", ch=0.03, mat=PAINT, tint=WHITE, inset=(1.0, 1.0), pivot=(0, 0), drop=None):
        """Extrude a 2D polygon. axis X: poly = (y, z); Y: poly = (x, z); Z: poly = (x, y).
        inset: scale of the polygon at t0 / t1 about pivot."""
        def p3(a, b, t):
            return {"X": (t, a, b), "Y": (a, t, b), "Z": (a, b, t)}[axis]
        n = len(poly)
        v = []
        for t, k in ((t0, inset[0]), (t1, inset[1])):
            v += [p3(pivot[0] + (a - pivot[0]) * k, pivot[1] + (b - pivot[1]) * k, t) for a, b in poly]
        fs = [tuple(range(n)), tuple(range(2 * n - 1, n - 1, -1))]
        fs += [(i, i + n, (i + 1) % n + n, (i + 1) % n) for i in range(n)]
        self.solid(v, fs, ch, mat, tint, drop)

    def loft(self, sections, mat=PAINT, tint=WHITE, ch=0.0, caps=(True, True), tint_fn=None):
        """Skin between equal-length closed point loops (list of 3D points)."""
        n = len(sections[0])
        verts = [p for s in sections for p in s]
        fs = []
        if caps[0]:
            fs.append(tuple(range(n)))
        for r in range(len(sections) - 1):
            a, b = r * n, (r + 1) * n
            fs += [(a + i, a + (i + 1) % n, b + (i + 1) % n, b + i) for i in range(n)]
        if caps[1]:
            fs.append(tuple(range((len(sections) - 1) * n, len(sections) * n)))
        bm = bmesh.new()
        vs = [bm.verts.new(p) for p in verts]
        for f in fs:
            bm.faces.new([vs[i] for i in f])
        bmesh.ops.recalc_face_normals(bm, faces=bm.faces)
        if ch > 0:
            edges = [e for e in bm.edges if len(e.link_faces) == 2 and e.calc_face_angle(0) > math.radians(24)]
            bmesh.ops.bevel(bm, geom=edges, offset=ch, offset_type="OFFSET", segments=1, profile=0.5,
                            affect="EDGES", clamp_overlap=True)
        bmesh.ops.connect_verts_nonplanar(bm, angle_limit=math.radians(1.5), faces=bm.faces)
        bm.normal_update()
        bm.verts.index_update()
        t = tint
        if tint_fn:
            t = [tint_fn(f.calc_center_median(), f.normal) for f in bm.faces]
        self.emit([v.co.copy() for v in bm.verts], [[v.index for v in f.verts] for f in bm.faces], mat=mat, tint=t)
        bm.free()

    def lathe(self, profile, n=24, o=(0, 0, 0), axis=(0, 1, 0), mat=PAINT, tint=WHITE, segs=None, closed=False,
              arc=None, phase=0.0, ref=None, plain=False):
        """Revolve [(t, r)] about `axis`. Outward normals when the profile runs bottom centre -> outside -> top.
        segs: optional per-segment override: material string, (material, tint) or Row. arc: (a0, a1) partial sweep.
        plain: squeeze the UVs into a featureless panel (nozzles, shafts, pipes)."""
        ax = Vector(axis).normalized()
        q = ax.to_track_quat("Z", "Y").to_matrix() if ref is None else \
            Matrix((Vector(ref).normalized(), ax.cross(Vector(ref).normalized()), ax)).transposed()
        o = Vector(o)
        a0, a1 = arc or (0.0, TAU)
        full = arc is None
        cnt = n if full else n + 1
        angs = [phase + a0 + (a1 - a0) * i / n for i in range(cnt)]
        prof = list(profile) + ([profile[0]] if closed else [])
        rows = len(profile)
        verts, index = [], []
        for (t, r) in profile:
            if r < 1e-6:
                index.append([len(verts)] * (n + 1))
                verts.append(o + ax * t)
                continue
            s = len(verts)
            verts += [o + q @ Vector((r * math.cos(a), r * math.sin(a), t)) for a in angs]
            index.append([s + (i % cnt) for i in range(n + 1)])
        rref = max(r for _, r in profile)
        vv = [0.0]
        for i in range(1, len(prof)):
            vv.append(vv[-1] + math.hypot(prof[i][0] - prof[i - 1][0], prof[i][1] - prof[i - 1][1]))
        faces, uvs, mats, tints = [], [], [], []
        ox, oy = random.random(), random.random()
        for j in range(len(prof) - 1):
            seg = segs[j] if segs else None
            m, tn, row = mat, tint, None
            if isinstance(seg, Row):
                m, row = LIGHTS, seg
            elif isinstance(seg, tuple):
                m, tn = seg
            elif isinstance(seg, str):
                m = seg
            A, B = index[j], index[(j + 1) % rows]
            (t0, r0), (t1, r1) = prof[j], prof[j + 1]
            flat = abs(t1 - t0) < 0.35 * abs(r1 - r0)
            rseg = rref if abs(r0 - r1) > 0.3 * rref else (r0 + r1) / 2
            for i in range(n):
                f = [A[i], A[i + 1], B[i + 1], B[i]]
                aa, ab = (a1 - a0) * i / n + a0, (a1 - a0) * (i + 1) / n + a0
                if row is not None:
                    y0, h = ROWS[row.name]
                    hm = row.h or (vv[j + 1] - vv[j])
                    ku = h / (hm * ATLAS)
                    va, vb = (y0 + 1.0) / ATLAS, (y0 + h - 1.0) / ATLAS
                    c = [(aa * rseg * ku + row.off, va), (ab * rseg * ku + row.off, va),
                         (ab * rseg * ku + row.off, vb), (aa * rseg * ku + row.off, vb)]
                elif m in METERS:
                    k = self.uv_scale / METERS[m]
                    if plain:
                        pu, pv, ps = PLAIN[m]
                        k = ps / max(TAU * rref, vv[-1])
                        ox, oy = pu - (0.0 if flat else TAU * rref * k / 2), pv - (0.0 if flat else vv[-1] * k / 2)
                    if flat:
                        c = [(math.cos(w) * r * k + ox, math.sin(w) * r * k + oy)
                             for w, r in ((aa, r0), (ab, r0), (ab, r1), (aa, r1))]
                    else:
                        c = [(aa * rseg * k + ox, vv[j] * k + oy), (ab * rseg * k + ox, vv[j] * k + oy),
                             (ab * rseg * k + ox, vv[j + 1] * k + oy), (aa * rseg * k + ox, vv[j + 1] * k + oy)]
                else:
                    c = [(0, 0)] * 4
                keep = [x for x in range(4) if f[x] not in f[:x]]
                if len(keep) < 3:
                    continue
                faces.append([f[x] for x in keep])
                uvs.append([c[x] for x in keep])
                mats.append(m)
                tints.append(tn)
        self.emit(verts, faces, uvs, mat, tints, mats=mats)

    def cyl(self, p0, p1, r0, r1=None, n=12, ch=None, mat=METAL, tint=WHITE, caps=True, plain=True):
        r1 = r0 if r1 is None else r1
        p0, p1 = Vector(p0), Vector(p1)
        L = (p1 - p0).length
        if not caps:
            prof = [(0, r0), (L, r1)]
        elif ch:
            prof = [(0, 0), (0, r0 - ch), (ch, r0), (L - ch, r1), (L, r1 - ch), (L, 0)]
        else:
            prof = [(0, 0), (0, r0), (L, r1), (L, 0)]
        self.lathe(prof, n, p0, p1 - p0, mat, tint, plain=plain and mat in PLAIN)

    def sphere(self, c, r, n=20, rings=10, axis=(0, 0, 1), mat=PAINT, tint=WHITE, squash=1.0, segs=None):
        prof = [(-r * squash * math.cos(math.pi * i / rings), r * math.sin(math.pi * i / rings)) for i in range(rings + 1)]
        prof[0], prof[-1] = (prof[0][0], 0), (prof[-1][0], 0)
        self.lathe(prof, n, c, axis, mat, tint, segs=segs)

    def capsule(self, p0, p1, r, n=16, rings=4, mat=PAINT, tint=WHITE, squash=0.7):
        """Pressure tank: domed ends inside p0..p1."""
        p0, p1 = Vector(p0), Vector(p1)
        L = (p1 - p0).length
        h = r * squash
        prof = [(h - h * math.cos(math.pi / 2 * i / rings), r * math.sin(math.pi / 2 * i / rings)) for i in range(rings + 1)]
        prof[0] = (0, 0)
        prof += [(L - t, rr) for t, rr in reversed(prof)]
        self.lathe(prof, n, p0, p1 - p0, mat, tint)

    def tube(self, pts, r, n=6, mat=METAL, tint=WHITE, caps=False):
        pts = [Vector(p) for p in pts]
        verts, faces, uvs = [], [], []
        k = self.uv_scale / METERS[mat] if mat in METERS else 1
        acc = 0.0
        prev = None
        off = random.random()
        for i, p in enumerate(pts):
            d = (pts[min(i + 1, len(pts) - 1)] - pts[max(i - 1, 0)]).normalized()
            if prev is None:
                u = d.orthogonal().normalized()
            else:
                u = (prev - d * prev.dot(d)).normalized()
            prev = u
            w = d.cross(u)
            verts += [p + (u * math.cos(TAU * j / n) + w * math.sin(TAU * j / n)) * r for j in range(n)]
            if i:
                L = (p - pts[i - 1]).length
                a, b = (i - 1) * n, i * n
                for j in range(n):
                    faces.append((a + j, a + (j + 1) % n, b + (j + 1) % n, b + j))
                    u0, u1 = TAU * r * j / n * k + off, TAU * r * (j + 1) / n * k + off
                    uvs.append([(u0, acc * k), (u1, acc * k), (u1, (acc + L) * k), (u0, (acc + L) * k)])
                acc += L
        if caps:
            faces += [tuple(range(n - 1, -1, -1)), tuple(range(len(verts) - n, len(verts)))]
            uvs += [None, None]
        self.emit(verts, faces, uvs, mat, tint)

    def beam(self, p0, p1, w, h=None, mat=METAL, tint=WHITE, up=(0, 0, 1), caps=False):
        """Square bar, 8 triangles (12 with caps)."""
        p0, p1 = Vector(p0), Vector(p1)
        d = p1 - p0
        L = d.length
        d.normalize()
        up = Vector(up)
        if abs(d.dot(up)) > 0.95:
            up = Vector((0, 1, 0)) if abs(d.y) < 0.9 else Vector((1, 0, 0))
        s = d.cross(up).normalized()
        u = s.cross(d)
        R = Matrix((s, d, u)).transposed()
        x, z = w / 2, (h or w) / 2
        v = [(-x, 0, -z), (x, 0, -z), (x, 0, z), (-x, 0, z), (-x, L, -z), (x, L, -z), (x, L, z), (-x, L, z)]
        fs = [(0, 4, 5, 1), (1, 5, 6, 2), (2, 6, 7, 3), (3, 7, 4, 0)]
        if caps:
            fs += [(0, 1, 2, 3), (7, 6, 5, 4)]
        with self.at(p0, R):
            self.emit(v, [tuple(reversed(f)) for f in fs], mat=mat, tint=tint)

    def truss(self, p0, p1, w, bay=None, bar=None, mat=METAL, tint=WHITE, h=None, up=(0, 0, 1), braces=True):
        """Square lattice girder along p0 -> p1."""
        p0, p1 = Vector(p0), Vector(p1)
        d = p1 - p0
        L = d.length
        d.normalize()
        upv = Vector(up)
        if abs(d.dot(upv)) > 0.95:
            upv = Vector((1, 0, 0))
        s = d.cross(upv).normalized()
        u = s.cross(d)
        h = h or w
        bay = bay or w
        bar = bar or w * 0.09
        n = max(1, round(L / bay))
        cs = [(s * a * w / 2 + u * b * h / 2) for a, b in ((-1, -1), (1, -1), (1, 1), (-1, 1))]
        for c in cs:
            self.beam(p0 + c, p1 + c, bar * 1.35, mat=mat, tint=tint, up=u, caps=True)
        for i in range(n + 1):
            q = p0 + d * (L * i / n)
            for j in range(4):
                self.beam(q + cs[j], q + cs[(j + 1) % 4], bar, mat=mat, tint=tint, up=d)
        if braces:
            for i in range(n):
                q, q2 = p0 + d * (L * i / n), p0 + d * (L * (i + 1) / n)
                for j in range(4):
                    a, b = (j, (j + 1) % 4) if (i + j) % 2 == 0 else ((j + 1) % 4, j)
                    self.beam(q + cs[a], q2 + cs[b], bar * 0.75, mat=mat, tint=tint, up=d)

    # ---- surface dressing
    def quad(self, p0, p1, p2, p3, mat=PAINT, tint=WHITE, row=None, two_sided=False):
        """p0 -> p1 is the horizontal direction (u), p0 -> p3 is up. Normal by right hand."""
        ps = [Vector(p) for p in (p0, p1, p2, p3)]
        uv = None
        if row is not None:
            if isinstance(row, str):          # solid swatch
                uv = [[swatch_uv(row)] * 4]
            else:
                y0, h = ROWS[row.name]
                H = row.h or (ps[3] - ps[0]).length
                ku = h / (H * ATLAS)
                L = (ps[1] - ps[0]).length
                va, vb = (y0 + 1.0) / ATLAS, (y0 + h - 1.0) / ATLAS
                uv = [[(row.off, va), (row.off + L * ku, va), (row.off + L * ku, vb), (row.off, vb)]]
            mat = LIGHTS
        self.emit(ps, [(0, 1, 2, 3)], uv, mat, tint)
        if two_sided:
            self.emit(ps, [(3, 2, 1, 0)], [list(reversed(uv[0]))] if uv else None, mat, tint)

    def screen(self, p0, p1, p2, p3, page):
        """Cockpit display page 0..7 stretched over a quad."""
        y0, h = ROWS["screens"]
        u0, u1 = (page * 128 + 2) / ATLAS, (page * 128 + 126) / ATLAS
        v0, v1 = (y0 + 2) / ATLAS, (y0 + h - 2) / ATLAS
        self.emit([p0, p1, p2, p3], [(0, 1, 2, 3)], [[(u0, v0), (u1, v0), (u1, v1), (u0, v1)]], LIGHTS)

    def lamp(self, c, s, color, rot=None):
        """Emissive block of one swatch colour."""
        x, y, z = (q / 2 for q in s)
        v = [(-x, -y, -z), (x, -y, -z), (x, y, -z), (-x, y, -z), (-x, -y, z), (x, -y, z), (x, y, z), (-x, y, z)]
        fs = [(3, 2, 1, 0), (4, 5, 6, 7), (0, 1, 5, 4), (1, 2, 6, 5), (2, 3, 7, 6), (3, 0, 4, 7)]
        with self.at(c, rot):
            self.emit(v, fs, [[swatch_uv(color)] * 4] * 6, LIGHTS)

    def bulb(self, c, r, color, n=8):
        prof = [(-r, 0), (-0.6 * r, 0.8 * r), (0.3 * r, 0.95 * r), (r, 0)]
        k = len(self.uv)
        self.lathe(prof, n, c, (0, 0, 1), LIGHTS)
        for i in range(k, len(self.uv)):
            self.uv[i] = [swatch_uv(color)] * len(self.uv[i])

    def text(self, string, c, right, up, height, tint=WHITE, mat=PAINT, lit=None, off=0.02):
        """Lettering as real triangles, `off` metres above the surface: crisp at any distance, no extra material."""
        right, up = Vector(right).normalized(), Vector(up).normalized()
        n = right.cross(up)
        pts, tris = text_mesh(string)
        c = Vector(c) + n * off
        ps = [c + right * (x * height) + up * (y * height) for x, y in pts]
        uv = [[swatch_uv(lit)] * 3] * len(tris) if lit else None
        self.emit(ps, tris, uv, LIGHTS if lit else mat, tint)

    def stripes(self, c, right, up, w, h, count, tint, off=0.02, slant=1.0, mat=PAINT):
        """Hazard stripes: `count` parallelograms inside a w x h field."""
        right, up = Vector(right).normalized(), Vector(up).normalized()
        n = right.cross(up)
        c = Vector(c) + n * off
        p = w / (count + 0.0)
        for i in range(count):
            x0 = -w / 2 + p * i
            sh = min(slant * h, p * 0.5)
            a = [(x0, -h / 2), (x0 + p * 0.5, -h / 2), (x0 + p * 0.5 + sh, h / 2), (x0 + sh, h / 2)]
            self.quad(*[c + right * u + up * v for u, v in a], mat=mat, tint=tint)


# ---------------------------------------------------------------------------- lettering
_TXT = {}


def text_mesh(string):
    if string in _TXT:
        return _TXT[string]
    cu = bpy.data.curves.new("t", "FONT")
    cu.body = string
    cu.align_x, cu.align_y = "CENTER", "CENTER"
    cu.resolution_u = 2
    cu.offset = 0.012
    ob = bpy.data.objects.new("t", cu)
    bpy.context.scene.collection.objects.link(ob)
    dg = bpy.context.evaluated_depsgraph_get()
    ev = ob.evaluated_get(dg)
    me = ev.to_mesh()
    bm = bmesh.new()
    bm.from_mesh(me)
    bmesh.ops.remove_doubles(bm, verts=bm.verts, dist=1e-4)
    bmesh.ops.dissolve_limit(bm, angle_limit=0.05, verts=bm.verts, edges=bm.edges)
    bmesh.ops.triangulate(bm, faces=bm.faces)
    bm.normal_update()
    bm.verts.index_update()
    k = 1.0 / 0.72      # cap height of the built-in font
    pts = [(v.co.x * k, v.co.y * k) for v in bm.verts]
    tris = [tuple(v.index for v in f.verts) if f.normal.z > 0 else tuple(v.index for v in reversed(f.verts))
            for f in bm.faces]
    bm.free()
    ev.to_mesh_clear()
    bpy.data.objects.remove(ob)
    bpy.data.curves.remove(cu)
    _TXT[string] = (pts, tris)
    return _TXT[string]


# ---------------------------------------------------------------------------- markers and collision
def marker(name, pos, direction=(0, 1, 0), props=None, parent=None):
    """Empty whose Blender local +Y (in the game: local -Z) points along `direction`; world coordinates."""
    m = Matrix.Translation(Vector(pos)) @ rot_to(direction).to_matrix().to_4x4()
    MARKERS.append((name, m, props or {}, parent))


def col_box(name, c, s, rot=None, parent=None):
    x, y, z = (q / 2 for q in s)
    r = rot.to_3x3() if rot is not None else Matrix.Identity(3)
    v = [Vector(c) + r @ Vector((a * x, b * y, d * z)) for d in (-1, 1) for a, b in ((-1, -1), (1, -1), (1, 1), (-1, 1))]
    COLS.append((name, v, [(3, 2, 1, 0), (4, 5, 6, 7), (0, 1, 5, 4), (1, 2, 6, 5), (2, 3, 7, 6), (3, 0, 4, 7)], parent))


def col_hull(name, pts, parent=None):
    bm = bmesh.new()
    for p in pts:
        bm.verts.new(p)
    r = bmesh.ops.convex_hull(bm, input=bm.verts)
    junk = [g for g in r["geom_interior"] + r["geom_unused"] if isinstance(g, bmesh.types.BMVert)]
    bmesh.ops.delete(bm, geom=list(set(junk)), context="VERTS")
    bm.verts.index_update()
    COLS.append((name, [v.co.copy() for v in bm.verts], [[v.index for v in f.verts] for f in bm.faces], parent))
    bm.free()


def col_cyl(name, p0, p1, r, n=10, r1=None):
    p0, p1 = Vector(p0), Vector(p1)
    q = (p1 - p0).to_track_quat("Z", "Y")
    r1 = r if r1 is None else r1
    k = 1 / math.cos(math.pi / n)
    col_hull(name, [p + q @ Vector((rr * k * math.cos(TAU * i / n), rr * k * math.sin(TAU * i / n), 0))
                    for p, rr in ((p0, r), (p1, r1)) for i in range(n)])


def transform_all(rot):
    """Turn the finished model (root nodes, markers, collision) about the origin."""
    r = rot.to_4x4()
    for node in NODES:
        if node.parent is None:
            node.matrix = r @ node.matrix
    MARKERS[:] = [(n, r @ m, p, q) for n, m, p, q in MARKERS]
    COLS[:] = [(n, [r @ Vector(p) for p in v], f, q) for n, v, f, q in COLS]


# ---------------------------------------------------------------------------- finishing
def make_materials():
    common.make_flat_materials()
    for name in METERS:
        common.flat_material(name, (0.5, 0.5, 0.5))
    common.flat_material(LIGHTS, (0.05, 0.05, 0.05), roughness=0.35, emission=(1, 1, 1), strength=1.0)
    common.flat_material(GLASS, (0.10, 0.13, 0.14), roughness=0.06, alpha=0.25, double_sided=True)
    common.flat_material("Collision", (1.0, 0.0, 1.0))


def world_matrix(node):
    m = node.matrix
    p = node.parent
    while p is not None:
        pn = next(n for n in NODES if n.name == p)
        m = pn.matrix @ m
        p = pn.parent
    return m


def bake_ao(dist, rays=40, strength=0.85, floor=0.30):
    """Per-vertex ambient occlusion into the vertex colours (all nodes occlude each other)."""
    allv, allf, owner = [], [], []
    for node in NODES:
        wm = world_matrix(node)
        b = len(allv)
        allv += [wm @ v for v in node.v]
        for i, f in enumerate(node.f):
            if node.m[i] == GLASS:
                continue
            allf.append([b + k for k in f])
    bvh = BVHTree.FromPolygons(allv, allf, epsilon=0.0)
    del owner
    rnd = random.Random(3)
    dirs = []
    g = math.pi * (3 - math.sqrt(5))
    for i in range(rays * 2):       # full sphere; the half facing the normal is used
        z = 1 - (2 * i + 1) / (rays * 2)
        r = math.sqrt(1 - z * z)
        a = g * i + rnd.random() * 0.1
        dirs.append(Vector((r * math.cos(a), r * math.sin(a), z)))
    out = {}
    for node in NODES:
        wm = world_matrix(node)
        r3 = wm.to_3x3()
        pos = [wm @ v for v in node.v]
        # per (vertex, coarse face direction): hard edges keep separate values on both sides
        cache = {}
        vals = []
        for fi, f in enumerate(node.f):
            p = [node.v[k] for k in f]
            n = Vector((0, 0, 0))
            for i in range(1, len(p) - 1):
                n += (p[i] - p[0]).cross(p[i + 1] - p[0])
            n = r3 @ n
            if n.length < 1e-12:
                vals.append([1.0] * len(f))
                continue
            n.normalize()
            key_n = (round(n.x * 2), round(n.y * 2), round(n.z * 2))
            c = sum((pos[k] for k in f), Vector()) / len(f)
            res = []
            for k in f:
                key = (k, key_n)
                if key not in cache:
                    o = pos[k] + (c - pos[k]) * 0.04 + n * dist * 0.004
                    occ = tot = 0.0
                    for d in dirs:
                        w = d.dot(n)
                        if w <= 0.05:
                            continue
                        tot += w
                        hit, hn, _, hd = bvh.ray_cast(o, d, dist)
                        if hit is not None and hn.dot(d) < 0:
                            occ += w * (1 - hd / dist) ** 0.8
                    cache[key] = max(floor, 1 - strength * occ / max(tot, 1e-6))
                res.append(cache[key])
            vals.append(res)
        out[node.name] = vals
    return out


def to_objects(ao=None):
    """Create the Blender objects for all nodes, markers and collision pieces."""
    objs = {}
    for node in NODES:
        me = bpy.data.meshes.new(node.name)
        me.from_pydata([tuple(v) for v in node.v], [], node.f)
        names = []
        for m in node.m:
            if m not in names:
                names.append(m)
        for m in names:
            me.materials.append(bpy.data.materials[m])
        me.polygons.foreach_set("material_index", [names.index(m) for m in node.m])
        uv = me.uv_layers.new(name="UVMap")
        uv.data.foreach_set("uv", [c for f in node.uv for p in f for c in p])
        ca = me.color_attributes.new("Color", "FLOAT_COLOR", "CORNER")
        vals = ao.get(node.name) if ao else None
        flat = []
        for i, f in enumerate(node.f):
            t = node.c[i]
            for j in range(len(f)):
                a = vals[i][j] if vals and node.m[i] != LIGHTS else 1.0
                flat += [t[0] * a, t[1] * a, t[2] * a, 1.0]
        ca.data.foreach_set("color", flat)
        me.color_attributes.active_color = ca
        me.validate(verbose=False)
        me.shade_smooth()
        me.set_sharp_from_angle(angle=math.radians(50))
        ob = bpy.data.objects.new(node.name, me)
        bpy.context.scene.collection.objects.link(ob)
        for k, v in node.props.items():
            ob[k] = v
        mod = ob.modifiers.new("WN", "WEIGHTED_NORMAL")
        mod.keep_sharp = True
        mod.weight = 90
        objs[node.name] = ob
    for node in NODES:
        ob = objs[node.name]
        if node.parent:
            ob.parent = objs[node.parent]
        ob.matrix_local = node.matrix
    bpy.context.view_layer.update()
    for name, m, props, parent in MARKERS:
        e = bpy.data.objects.new(name, None)
        bpy.context.scene.collection.objects.link(e)
        for k, v in props.items():
            e[k] = v
        if parent:
            e.parent = objs[parent]
            e.matrix_local = objs[parent].matrix_world.inverted() @ m
        else:
            e.matrix_local = m
        objs[name] = e
    for name, v, f, parent in COLS:
        if parent:
            inv = objs[parent].matrix_world.inverted()
            v = [inv @ Vector(p) for p in v]
        assert name not in objs, name
        me = bpy.data.meshes.new(name)
        me.from_pydata([tuple(p) for p in v], [], f)
        me.materials.append(bpy.data.materials["Collision"])
        ob = bpy.data.objects.new(name, me)
        bpy.context.scene.collection.objects.link(ob)
        if parent:
            ob.parent = objs[parent]
        objs[name] = ob
    return objs


def rx(a):
    return Matrix.Rotation(math.radians(a), 4, "X")


def ry(a):
    return Matrix.Rotation(math.radians(a), 4, "Y")


def rz(a):
    return Matrix.Rotation(math.radians(a), 4, "Z")


MIRROR = Matrix.Diagonal((-1, 1, 1, 1))
