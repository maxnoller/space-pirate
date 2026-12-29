"""Modular station kit: docks, habitats, tanks, arrays, lattice, beacons. Blender frame: Z up (in the game: +Y)."""

import math
import random

from mathutils import Matrix, Vector

from .kit import (BLACK, DARK, GREY, LIGHTS, SHULL, SMETAL, SOLAR, STEEL, WHITE, Row, col, col_box, col_cyl, marker,
                  rx, ry, rz)

CREAM = col(0.74, 0.71, 0.64)
AMBER = col(0.72, 0.47, 0.15)
SLATE = col(0.30, 0.34, 0.39)
ASH = col(0.50, 0.51, 0.52)
MOSS = col(0.24, 0.38, 0.30)
RUSTY = col(0.44, 0.27, 0.19)
SAND = col(0.62, 0.54, 0.42)
_N = {}


def reset():
    _N.clear()


def seq(kind):
    _N[kind] = _N.get(kind, 0) + 1
    return _N[kind]


def frame_to(out, up=(0, 0, 1)):
    """3x3 with local +Y = out and local +Z close to up."""
    y = Vector(out).normalized()
    z = Vector(up)
    z = (z - y * z.dot(y)).normalized()
    return Matrix((y.cross(z), y, z)).transposed()


# ---------------------------------------------------------------------------- lights
def beacon(m, pos, color="red", normal=(0, 0, 1), s=1.6, mast=0.0, parent=None, spin=False):
    """Emissive lamp on a housing (optionally on a mast) plus a Light_* empty for the game."""
    p, n = Vector(pos), Vector(normal).normalized()
    if mast:
        m.beam(p, p + n * mast, 0.5, mat=SMETAL, tint=GREY)
        p = p + n * mast
    q = n.to_track_quat("Z", "Y").to_matrix()
    with m.at(p, q):
        m.lathe([(-0.3 * s, 0), (-0.3 * s, 0.75 * s), (0.25 * s, 0.6 * s), (0.25 * s, 0)], 8, axis=(0, 0, 1), mat=SMETAL, tint=DARK, plain=True)
        m.bulb((0, 0, 0.45 * s), 0.55 * s, color)
        w = m.M @ Vector((0, 0, 0.6 * s))
    if not spin:
        marker("Light_%02d" % seq("light"), w, m.M.to_3x3() @ n, {"color": color}, parent)


def flood(m, pos, direction, s=2.2, color="warm"):
    d = Vector(direction).normalized()
    with m.at(pos, d.to_track_quat("Y", "Z").to_matrix()):
        m.lathe([(-0.6 * s, 0), (-0.6 * s, 0.4 * s), (0.3 * s, 0.75 * s), (0.3 * s, 0.6 * s)], 8, mat=SMETAL, tint=DARK, plain=True)
        a = 0.52 * s
        m.quad((a, 0.25 * s, -a), (-a, 0.25 * s, -a), (-a, 0.25 * s, a), (a, 0.25 * s, a), row=color)


# ---------------------------------------------------------------------------- structure
def lattice(m, a, b, w, bay=None, bar=None, tint=GREY, h=None, col_name=None):
    m.truss(a, b, w, bay or w * 1.25, bar or w * 0.075, mat=SMETAL, tint=tint, h=h)
    if col_name:
        a, b = Vector(a), Vector(b)
        up = (0, 0, 1) if abs((b - a).normalized().z) < 0.9 else (0, 1, 0)
        col_box(col_name, (a + b) / 2, (w, (b - a).length, h or w), frame_to(b - a, up))


def block(m, c, s, tint=CREAM, ch=1.2, windows=(), rows=1, row="win_warm", h=9.0, base=0.0, rot=None, top=(1, 1), mat=SHULL):
    """Pressurised module: chamfered box with lit deck strips. windows: subset of '+x', '-x', '+y', '-y'."""
    c = Vector(c)
    m.box(c, s, ch, mat, tint, rot, top=top)
    if not windows:
        return
    x, y, z = (q / 2 for q in s)
    with m.at(c, rot):
        for r in range(rows):
            zc = base + (r - (rows - 1) / 2) * (s[2] - 2 * ch) / rows
            off = 0.18
            for w in windows:
                d = 1 if w[0] == "+" else -1
                if w[1] == "x":
                    L, p = y - ch * 1.5, x + off
                    k = 1 - (1 - top[0]) * (zc / s[2] + 0.5)
                    p = x * k + off
                    ps = [(d * p, -d * L, zc - h / 2), (d * p, d * L, zc - h / 2), (d * p, d * L, zc + h / 2), (d * p, -d * L, zc + h / 2)]
                else:
                    L = x - ch * 1.5
                    k = 1 - (1 - top[1]) * (zc / s[2] + 0.5)
                    p = y * k + off
                    ps = [(d * L, d * p, zc - h / 2), (-d * L, d * p, zc - h / 2), (-d * L, d * p, zc + h / 2), (d * L, d * p, zc + h / 2)]
                m.quad(*ps, row=Row(row, h))


def drum(m, o, axis, r, h, tint=CREAM, bands=("win_warm",), n=32, band_h=9.0, dome=0.0, trim=DARK, trim_mat=SMETAL):
    """Cylindrical habitat: rim bevels, recessed window decks, optional domed ends. o = centre."""
    prof, segs = [(-h / 2 - dome, 0.0)], []

    def add(t, rr, seg=None):
        prof.append((t, rr))
        segs.append(seg)
    b = min(r * 0.12, h * 0.10)
    if dome:
        add(-h / 2 - dome * 0.72, r * 0.52)
    add(-h / 2, r - b, None)
    add(-h / 2 + b, r)
    k = len(bands)
    if k:
        for i, row in enumerate(bands):
            zc = -h / 2 + h * (i + 1) / (k + 1)
            add(zc - band_h / 2 - 1.2, r)
            add(zc - band_h / 2, r - 1.6, (trim_mat, trim))
            add(zc + band_h / 2, r - 1.6, Row(row, band_h))
            add(zc + band_h / 2 + 1.2, r, (trim_mat, trim))
    add(h / 2 - b, r)
    add(h / 2, r - b)
    if dome:
        add(h / 2 + dome * 0.72, r * 0.52)
    add(h / 2 + dome, 0.0)
    m.lathe(prof, n, o, axis, SHULL, tint, segs=segs)


def ring(m, R, w, h, n=48, tint=CREAM, outer="win_warm", inner="win_cool", top=None, z=0.0, ch=None, trim=DARK, arc=None):
    """Habitat torus around local Z with a chamfered rectangular section w (radial) x h, window decks out and in."""
    c = ch or min(w, h) * 0.22
    a, b = R - w / 2, R + w / 2
    q = h / 2
    wb = min(9.0, (h - 2 * c) * 0.55)
    pr = [(z - q, a + c), (z - q, b - c), (z - q + c, b), (z - wb / 2, b), (z - wb / 2, b - 0.8), (z + wb / 2, b - 0.8), (z + wb / 2, b),
          (z + q - c, b), (z + q, b - c), (z + q, a + c), (z + q - c, a), (z + wb / 2, a), (z + wb / 2, a + 0.8), (z - wb / 2, a + 0.8),
          (z - wb / 2, a), (z - q + c, a)]
    t = (SMETAL, trim)
    segs = [None, None, None, t, Row(outer, wb), t, None, None, Row(top) if top else None, None, None, t, Row(inner, wb), t, None, None]
    m.lathe(pr, n, (0, 0, 0), (0, 0, 1), SHULL, tint, segs=segs, closed=True, arc=arc, ref=(1, 0, 0))


def ring_modules(m, R, w, h, count, tint, length, phase=0.0, z=0.0, mat=SHULL, ch=1.0):
    """Collars around a ring so it reads as assembled segments."""
    for i in range(count):
        a = phase + math.tau * i / count
        m.box((R * math.cos(a), R * math.sin(a), z), (w, length, h), ch, mat, tint, Matrix.Rotation(a, 3, "Z"))


def tank(m, a, b, r, tint=CREAM, bands=2, n=18, col_name=None, trim=DARK):
    a, b = Vector(a), Vector(b)
    m.capsule(a, b, r, n, 4, SHULL, tint)
    d = (b - a).normalized()
    L = (b - a).length
    for i in range(bands):
        t = r * 0.7 + (L - 1.4 * r) * (i + 0.5) / bands
        m.lathe([(-0.9, r), (-0.9, r + 0.6), (0.9, r + 0.6), (0.9, r)], n, a + d * t, d, SMETAL, trim, plain=True)
    if col_name:
        col_cyl(col_name, a + d * r * 0.2, b - d * r * 0.2, r, 8)


def sphere_tank(m, c, r, tint=CREAM, n=24, col_name=None, legs=True, down=(0, 0, -1)):
    c = Vector(c)
    m.sphere(c, r, n, 12, (0, 0, 1), SHULL, tint)
    m.lathe([(-1.0, r), (-1.0, r + 0.9), (1.0, r + 0.9), (1.0, r)], n, c, (0, 0, 1), SMETAL, DARK, plain=True)
    m.cyl(c + Vector((0, 0, r * 0.93)), c + Vector((0, 0, r * 1.10)), r * 0.22, n=10, mat=SMETAL, tint=GREY)
    if legs:
        d = Vector(down)
        for i in range(4):
            a = math.tau * (i + 0.5) / 4
            e = Vector((math.cos(a), math.sin(a), 0)) * r * 0.90
            m.beam(c + e + d * r * 0.1, c + e * 0.95 + d * r * 1.25, r * 0.08, mat=SMETAL, tint=GREY)
    if col_name:
        import itertools
        k = r / math.sqrt(3) * 1.18
        from .kit import col_hull
        col_hull(col_name, [c + Vector(v) * k for v in itertools.product((-1, 1), repeat=3)]
                 + [c + Vector(v) * r for v in ((1, 0, 0), (-1, 0, 0), (0, 1, 0), (0, -1, 0), (0, 0, 1), (0, 0, -1))])


def pipe(m, pts, r, tint=GREY, n=7, flanges=True):
    pts = [Vector(p) for p in pts]
    out = [pts[0]]
    for i in range(1, len(pts) - 1):
        a, c = pts[i - 1] - pts[i], pts[i + 1] - pts[i]
        k = min(r * 3, a.length * 0.45, c.length * 0.45)
        a.normalize()
        c.normalize()
        out += [pts[i] + a * k, pts[i] + (a + c) * k * 0.27, pts[i] + c * k]
    out.append(pts[-1])
    m.tube(out, r, n, SMETAL, tint)
    if flanges:
        for a, b in zip(pts, pts[1:]):
            L = (b - a).length
            d = (b - a).normalized()
            for i in range(int(L // (r * 22)) + 1):
                p = a + d * L * (i + 0.5) / (int(L // (r * 22)) + 1)
                m.cyl(p - d * r * 0.3, p + d * r * 0.3, r * 1.4, n=n, mat=SMETAL, tint=DARK)


def solar_panel(m, c, w, l, rot=None, frame=GREY, thick=0.8, both=False):
    """One framed array in the local XY plane: cells on +Z, ribbed back."""
    with m.at(c, rot):
        x, y, t = w / 2, l / 2, thick / 2
        v = random.uniform(0.72, 1.0)
        m.quad((-x, -y, t), (x, -y, t), (x, y, t), (-x, y, t), SOLAR, (v, v, v * 0.96))
        if both:
            m.quad((x, -y, -t), (-x, -y, -t), (-x, y, -t), (x, y, -t), SOLAR)
        else:
            m.quad((x, -y, -t), (-x, -y, -t), (-x, y, -t), (x, y, -t), SMETAL, DARK)
        for s in (-1, 1):
            m.beam((s * x, -y, 0), (s * x, y, 0), thick * 2.2, mat=SMETAL, tint=frame, caps=True)
            m.beam((-x, s * y, 0), (x, s * y, 0), thick * 2.2, mat=SMETAL, tint=frame)
        m.beam((0, -y, -thick * 1.2), (0, y, -thick * 1.2), thick * 2.6, mat=SMETAL, tint=frame)
        k = max(2, int(l / 28))
        for i in range(1, k):
            yy = -y + l * i / k
            m.beam((-x, yy, -thick), (x, yy, -thick), thick * 1.4, mat=SMETAL, tint=frame)


def fin(m, root, out, along, w, h, tint=WHITE, ribs=8, thick=1.2):
    """Heat radiator."""
    root, o, a = Vector(root), Vector(out).normalized(), Vector(along).normalized()
    n = a.cross(o).normalized()
    with m.at(root, Matrix((a, o, n)).transposed()):
        with m.plain():
            m.prism([(-w / 2, 0), (w / 2, 0), (w / 2, h * 0.86), (w * 0.40, h), (-w * 0.40, h), (-w / 2, h * 0.86)], -thick / 2, thick / 2, "Z", 0.2, SMETAL, tint)
        for x in (-w / 2, w / 2):
            m.beam((x, 0, 0), (x, h * 0.86, 0), thick * 1.8, mat=SMETAL, tint=GREY, caps=True)
        m.beam((0, 0, 0), (0, h, 0), thick * 2.2, mat=SMETAL, tint=GREY, caps=True)
        for i in range(ribs):
            y = h * (i + 0.6) / (ribs + 0.6)
            ww = w * (0.96 if y < h * 0.84 else 0.8)
            for s in (-1, 1):
                m.beam((-ww / 2, y, s * thick * 0.6), (ww / 2, y, s * thick * 0.6), h * 0.034, thick * 0.9, mat=SMETAL, tint=DARK)


def antenna_farm(m, c, s, seed, h=30.0, tint=GREY):
    """Cluster of whips and one dish on a small pad."""
    rnd = random.Random(seed)
    c = Vector(c)
    m.box(c, (s, s, 2.0), 0.4, SMETAL, DARK)
    for i in range(4):
        p = c + Vector((rnd.uniform(-0.4, 0.4) * s, rnd.uniform(-0.4, 0.4) * s, 1.0))
        L = h * rnd.uniform(0.35, 1.0)
        m.cyl(p, p + Vector((0, 0, L * 0.4)), 0.7, n=6, mat=SMETAL, tint=tint)
        m.cyl(p + Vector((0, 0, L * 0.4)), p + Vector((0, 0, L)), 0.35, 0.12, 5, mat=SMETAL, tint=tint)


def big_dish(m, pos, direction, r, tint=CREAM, n=22):
    pos, d = Vector(pos), Vector(direction).normalized()
    prof = [(0.0, 0), (0.02 * r, 0.25 * r), (0.16 * r, 0.7 * r), (0.34 * r, r), (0.38 * r, r), (0.20 * r, 0.68 * r), (0.07 * r, 0.24 * r), (0.06 * r, 0)]
    m.lathe(prof, n, pos, d, SHULL, tint)
    q = d.to_track_quat("Z", "Y").to_matrix()
    tip = pos + d * r * 0.85
    for i in range(3):
        a = math.tau * i / 3
        m.beam(pos + q @ Vector((0.8 * r * math.cos(a), 0.8 * r * math.sin(a), 0.26 * r)), tip, 0.03 * r, mat=SMETAL)
    m.cyl(tip - d * 0.06 * r, tip + d * 0.08 * r, 0.07 * r, n=8, mat=SMETAL)
    m.cyl(pos - d * 0.35 * r, pos + d * 0.02 * r, 0.14 * r, 0.2 * r, n=10, mat=SMETAL, tint=DARK)


def containers(m, c, nx, ny, nz, seed, size=(7.5, 20.0, 7.5), tints=(AMBER, RUSTY, SLATE, MOSS, ASH, CREAM), fill=0.85, rot=None):
    """Stack of cargo boxes, corner at the centre of the footprint, growing up."""
    rnd = random.Random(seed)
    sx, sy, sz = size
    with m.at(c, rot):
        for i in range(nx):
            for j in range(ny):
                for k in range(nz):
                    if rnd.random() > fill - 0.15 * k:
                        break
                    m.box(((i - (nx - 1) / 2) * sx * 1.12, (j - (ny - 1) / 2) * sy * 1.08, sz * (k + 0.5) * 1.04), (sx, sy, sz), 0.0, SHULL, rnd.choice(tints))


def chimney(m, base, r, h, top="orange", tint=ASH, stripes=True):
    x, y, z = base
    prof = [(0, 0), (0, r * 1.5), (h * 0.06, r * 1.5), (h * 0.10, r * 1.1), (h * 0.70, r), (h * 0.78, r), (h * 0.86, r), (h * 0.94, r),
            (h * 0.955, r * 1.18), (h, r * 1.18), (h, r * 0.85), (h * 0.95, r * 0.8), (h * 0.95, 0)]
    red = col(0.55, 0.13, 0.10)
    seg = [None, None, None, None, (SHULL, red) if stripes else None, None, (SHULL, red) if stripes else None, (SMETAL, DARK), (SMETAL, DARK),
           (SMETAL, DARK), (SMETAL, DARK), Row("furnace", r * 2)]
    m.lathe(prof, 14, (x, y, z), (0, 0, 1), SHULL, tint, segs=seg)
    if top:
        beacon(m, (x + r * 1.18, y, z + h * 0.97), "red", (1, 0, 0), 1.6)


# ---------------------------------------------------------------------------- docks
def _dock_marker(frame, size, o, up_frame, clear):
    n = seq("dock" + size)
    m4 = frame @ Matrix.Translation(o) @ up_frame.to_4x4()
    from .kit import MARKERS
    MARKERS.append(("Dock_%s_%d" % (size, n), m4, {"size": size, "clear_width": clear[0], "clear_height": clear[1],
                                                   "points": "out of the bay"}, None))
    return n


def dock_s(m, root, out, tint=CREAM, accent=AMBER, up=(0, 0, 1)):
    """Small hangar for ships up to about 25 m. `root` is the centre of the back wall; the marker is 18 m further out.
    Clear box: 26 x 14 m, open towards `out`."""
    R = frame_to(out, up)
    root = Vector(root)
    o = root + Vector(out).normalized() * 18.0
    k = _dock_marker(m.M, "S", o, R, (26, 14))
    with m.at(o, R):
        m.box((0, 0, -9.2), (35, 36, 3.6), 0.6, SHULL, tint)                               # floor
        m.box((0, -3.0, 9.2), (35, 30, 3.6), 0.6, SHULL, tint)                             # roof
        m.box((0, -16.4, 0), (35, 3.2, 16.0), 0.3, SMETAL, GREY)                           # back wall
        for s in (-1, 1):
            m.box((s * 15.2, -5.0, 0), (3.6, 24, 15.6), 0.4, SHULL, tint)                  # side walls
            m.box((s * 15.4, 9.5, 0), (3.2, 2.4, 15.8), 0.4, SMETAL, accent)               # portal posts
            m.quad((s * 13.35, s * 6.8, 2.2), (s * 13.35, -s * 14.6, 2.2), (s * 13.35, -s * 14.6, 5.2), (s * 13.35, s * 6.8, 5.2), row=Row("strip", 3.0))
            m.box((s * 8.0, 0.5, -7.33), (0.7, 27, 0.12), 0, SHULL, accent)                # floor lines
            for i in range(5):
                m.lamp((s * 13.9, -11 + i * 6.7, -7.25), (0.6, 1.6, 0.35), "cyan")
            m.beam((s * 16.4, 17.0, -8.5), (s * 16.4, 27.0, -8.5), 1.2, mat=SMETAL, tint=GREY, caps=True)
            m.lamp((s * 16.4, 27.6, -8.5), (1.8, 1.2, 1.8), "green" if s > 0 else "red")
            m.stripes((s * 11.0, 18.05, -9.2), (-1, 0, 0), (0, 0, 1), 9, 2.6, 4, BLACK, off=0.06, mat=SHULL)
        m.quad((12.4, -14.7, -6.4), (-12.4, -14.7, -6.4), (-12.4, -14.7, 6.0), (12.4, -14.7, 6.0), row=Row("bay", 12.4))
        for y in (-9.0, 1.0):
            m.box((0, y, 7.55), (26, 0.9, 0.5), 0, SMETAL, DARK)
            m.lamp((0, y + 1.2, 7.36), (18, 0.7, 0.2), "warm")
        m.box((0, 12.2, 9.8), (24, 1.2, 4.6), 0.3, SMETAL, DARK)
        m.text("%02d" % k, (-7.6, 12.85, 9.4), (-1, 0, 0), (0, 0, 1), 3.6, lit="amber", off=0.1)
        m.quad((10.5, 12.95, 8.4), (-3.5, 12.95, 8.4), (-3.5, 12.95, 10.4), (10.5, 12.95, 10.4), row=Row("dash", 2.0))
        m.box((9.0, -6.0, 12.6), (9, 12, 4.0), 0.5, SMETAL, GREY)
        m.box((-8.0, -9.0, 12.0), (7, 8, 3.0), 0.4, SMETAL, DARK)
        m.box((0, 0, -12.0), (18, 22, 3.0), 0.6, SMETAL, DARK)
    q = R.to_4x4()
    for name, c, s in (("Floor", (0, 0, -9.2), (35, 36, 3.6)), ("Roof", (0, -3, 9.2), (35, 30, 3.6)), ("Back", (0, -16.4, 0), (35, 3.2, 16)),
                       ("L", (-15.2, -3.5, 0), (3.6, 27, 15.6)), ("R", (15.2, -3.5, 0), (3.6, 27, 15.6))):
        wo = m.M @ (o + R @ Vector(c))
        col_box("Col_DockS%d_%s" % (k, name), wo, s, (m.M.to_3x3() @ R).to_4x4())
    del q
    return o


def dock_m(m, root, out, tint=CREAM, accent=AMBER, up=(0, 0, 1)):
    """Open berth for medium ships (up to about 60 m): deck, side gantries, control bridge at the back.
    `root` is the centre of the back wall; the marker is 36 m further out. Clear box: 52 x 28 m."""
    R = frame_to(out, up)
    o = Vector(root) + Vector(out).normalized() * 36.0
    k = _dock_marker(m.M, "M", o, R, (52, 28))
    with m.at(o, R):
        m.box((0, 2, -17.5), (64, 72, 6.4), 1.0, SHULL, tint)
        m.box((0, 2, -22.5), (40, 60, 5), 1.0, SMETAL, DARK)
        m.box((0, -33.5, 0), (64, 5, 36), 0.8, SHULL, tint)
        m.quad((23, -30.9, -12.5), (-23, -30.9, -12.5), (-23, -30.9, 3.5), (23, -30.9, 3.5), row=Row("bay", 16.0))
        m.quad((26, -30.85, 6.5), (-26, -30.85, 6.5), (-26, -30.85, 13.5), (26, -30.85, 13.5), row=Row("win_big", 7.0))
        m.box((0, -33.0, 20.5), (30, 12, 7), 1.0, SHULL, accent)
        m.quad((13, -26.9, 18.8), (-13, -26.9, 18.8), (-13, -26.9, 22.4), (13, -26.9, 22.4), row=Row("win_cool", 3.6))
        for s in (-1, 1):
            for y in (-16.0, 8.0, 32.0):
                m.box((s * 30.2, y, 0.5), (4.0, 4.0, 30), 0.6, SMETAL, accent)
                m.box((s * 28.4, y, 16.5), (8.5, 4.4, 4.0), 0.6, SMETAL, GREY)
                m.lamp((s * 26.8, y, 14.35), (3.4, 2.6, 0.3), "white")
            m.beam((s * 30.2, -31, 16.5), (s * 30.2, 36, 16.5), 2.6, mat=SMETAL, tint=GREY, caps=True)
            m.beam((s * 30.2, -31, 2.0), (s * 30.2, 36, 2.0), 1.6, mat=SMETAL, tint=GREY, caps=True)
            m.beam((s * 30.2, -14, -13), (s * 30.2, 7, 15), 1.2, mat=SMETAL, tint=GREY)
            m.beam((s * 30.2, 10, -13), (s * 30.2, 31, 15), 1.2, mat=SMETAL, tint=GREY)
            for i in range(8):
                m.lamp((s * 27.4, -26 + i * 8.6, -14.1), (0.9, 2.6, 0.5), "cyan")
            m.box((s * 14.0, 2, -14.22), (1.0, 58, 0.16), 0, SHULL, accent)
            m.beam((s * 31, 38, -17), (s * 31, 56, -17), 2.0, mat=SMETAL, tint=GREY, caps=True)
            m.lamp((s * 31, 57.4, -17), (3.0, 2.6, 3.0), "green" if s > 0 else "red")
            m.stripes((s * 20, 38.05, -17.5), (-1, 0, 0), (0, 0, 1), 22, 4.6, 5, BLACK, off=0.08, mat=SHULL)
        m.text("M%d" % k, (0, 38.05, -17.5), (-1, 0, 0), (0, 0, 1), 4.6, BLACK, SHULL, off=0.1)
        m.text("M%d" % k, (0, -22.0, -14.25), (1, 0, 0), (0, 1, 0), 9.0, accent, SHULL, off=0.08)
    for name, c, s in (("Floor", (0, 2, -19.0), (64, 72, 9)), ("Back", (0, -33.5, 3), (64, 6, 42)), ("L", (-30.2, 2, 0), (4.4, 72, 37)),
                       ("R", (30.2, 2, 0), (4.4, 72, 37))):
        col_box("Col_DockM%d_%s" % (k, name), m.M @ (o + R @ Vector(c)), s, (m.M.to_3x3() @ R).to_4x4())
    return o


def crane(m, base, reach, h, yaw, tint=AMBER, lift=18.0):
    """Slewing crane: mast, truss jib, counterweight, hoist."""
    with m.at(base, Matrix.Rotation(math.radians(yaw), 3, "Z")):
        m.cyl((0, 0, 0), (0, 0, h), 2.4, 2.0, 10, mat=SMETAL, tint=GREY)
        m.box((0, 0, h + 2), (7, 7, 5), 0.8, SHULL, tint)
        m.quad((-2.5, 3.65, h + 1), (2.5, 3.65, h + 1), (2.5, 3.65, h + 3.4), (-2.5, 3.65, h + 3.4), row="cyan")
        m.truss((0, 3, h + 5), (0, reach, h + 5), 3.4, 5.5, 0.42, SMETAL, tint)
        m.beam((0, -3, h + 5), (0, -reach * 0.3, h + 5), 3.0, mat=SMETAL, tint=tint, caps=True)
        m.box((0, -reach * 0.3, h + 3.5), (6, 5, 6), 0.6, SMETAL, DARK)
        m.beam((0, 0, h + 4), (0, 0, h + 13), 1.4, mat=SMETAL, tint=GREY)
        m.beam((0, 0, h + 13), (0, reach * 0.8, h + 6.6), 0.4, mat=SMETAL, tint=STEEL)
        m.beam((0, 0, h + 13), (0, -reach * 0.28, h + 6.4), 0.4, mat=SMETAL, tint=STEEL)
        t = reach * 0.86
        m.box((0, t, h + 2.8), (3.6, 4, 1.8), 0.3, SMETAL, DARK)
        m.beam((0, t, h + 2), (0, t, h + 2 - lift), 0.35, mat=SMETAL, tint=STEEL)
        m.box((0, t, h + 1.6 - lift), (2.4, 2.4, 1.6), 0.3, SMETAL, tint)


__all__ = [k for k in dir() if not k.startswith("__")]
_ = (LIGHTS, rx, ry, rz)
