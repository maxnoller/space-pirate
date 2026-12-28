"""Parts shared by the ships: engines, RCS blocks, lamps, crew cab, containers, plumbing."""

import math
import random

from mathutils import Matrix, Vector

from .kit import (BLACK, DARK, GLASS, GLOW, GREY, METAL, PAINT, STEEL, WHITE, Row, col, marker, rx, ry, rz)

RUBBER = col(0.07, 0.07, 0.075)
HOT = (0.80, 0.66, 0.56)


def nozzle(m, pos, r, length=None, name=None, n=20, petals=True, tint=STEEL, direction=(0, -1, 0)):
    """Bell nozzle at `pos` (exit plane centre). Glow disc is recessed; marker sits on the exit plane."""
    pos, d = Vector(pos), Vector(direction).normalized()
    L = length or r * 1.7
    o = pos - d * L
    prof = [(0.0, 0.62 * r), (0.10 * L, 0.86 * r), (0.16 * L, 0.90 * r), (0.16 * L, 0.80 * r), (0.45 * L, 0.90 * r),
            (0.92 * L, 1.0 * r), (1.0 * L, 1.0 * r), (1.0 * L, 0.91 * r), (0.45 * L, 0.70 * r), (0.30 * L, 0.55 * r)]
    m.lathe(prof, n, o, d, METAL, tint, segs=[None] * 5 + [(METAL, HOT)] * 2 + [(METAL, DARK)] * 2, plain=True)
    m.lathe([(0.32 * L, 0.0), (0.32 * L, 0.56 * r)], n, o, d, GLOW)
    # flip the disc to face the exit
    k = n
    for i in range(len(m.f) - k, len(m.f)):
        m.f[i].reverse()
        m.uv[i].reverse()
    if petals:
        q = d.to_track_quat("Y", "Z").to_matrix()
        cnt = max(8, n // 2)
        for i in range(cnt):
            a = 2 * math.pi * i / cnt
            with m.at(o, q @ Matrix.Rotation(a, 3, "Y")):
                m.box((0, 0.68 * L, 0.985 * r), (0.30 * r, 0.50 * L, 0.06 * r), 0.015 * r, METAL, col(0.40, 0.40, 0.42), rx(4))
        for i in range(4):
            a = 2 * math.pi * (i + 0.5) / 4
            with m.at(o, q @ Matrix.Rotation(a, 3, "Y")):
                m.beam((0, 0.02 * L, 0.95 * r), (0, 0.55 * L, 1.02 * r), 0.07 * r, tint=STEEL)
    if name:
        marker(name, pos, d, {"radius": round(r * 0.9, 2), "points": "exhaust direction"})


def rcs(m, pos, normal, name, s=0.5, dirs=None, tint=DARK, parent=None):
    """Thruster quad: block on the hull with one short nozzle per exhaust direction. names: name + suffix."""
    pos, nrm = Vector(pos), Vector(normal).normalized()
    q = nrm.to_track_quat("Z", "Y").to_matrix()
    m.box(pos, (s, s, s * 0.7), 0.12 * s, METAL, tint, q, top=(0.75, 0.75))
    for suffix, d in (dirs or {"": nrm}).items():
        d = Vector(d).normalized()
        c = pos + nrm * (0.12 * s)
        r = 0.20 * s
        tip = c + d * (0.72 * s)
        m.lathe([(0, 0.6 * r), (0.45 * s, r), (0.45 * s, 0.8 * r), (0.12 * s, 0.35 * r), (0.12 * s, 0)], 8,
                c + d * (0.27 * s), d, METAL, STEEL, segs=[None, None, (METAL, BLACK), (METAL, BLACK)])
        marker(name + suffix, tip, d, {"points": "exhaust direction"}, parent)


def nav_light(m, pos, normal, color, name=None, s=0.2, parent=None):
    pos, nrm = Vector(pos), Vector(normal).normalized()
    q = nrm.to_track_quat("Z", "Y").to_matrix()
    with m.at(pos, q):
        m.lathe([(-0.2 * s, 0), (-0.2 * s, 1.0 * s), (0.5 * s, 0.8 * s), (0.5 * s, 0)], 8, axis=(0, 0, 1), mat=METAL, tint=DARK)
        m.bulb((0, 0, 0.75 * s), 0.55 * s, color)
    if name:
        marker(name, pos + nrm * s, nrm, {"color": color}, parent)


def floodlight(m, pos, direction, s=0.35):
    pos, d = Vector(pos), Vector(direction).normalized()
    q = d.to_track_quat("Y", "Z").to_matrix()
    with m.at(pos, q):
        m.lathe([(-0.5 * s, 0), (-0.5 * s, 0.35 * s), (0.4 * s, 0.6 * s), (0.4 * s, 0.5 * s)], 10, mat=METAL, tint=DARK)
        m.quad((0.42 * s, 0.33 * s, -0.42 * s), (-0.42 * s, 0.33 * s, -0.42 * s), (-0.42 * s, 0.33 * s, 0.42 * s),
               (0.42 * s, 0.33 * s, 0.42 * s), row="warm")
        m.beam((0, 0, -0.35 * s), (0, -0.1 * s, -1.1 * s), 0.16 * s)


def ladder(m, p0, p1, right, w=0.5, step=0.35, bar=0.05, tint=STEEL):
    p0, p1, r = Vector(p0), Vector(p1), Vector(right).normalized() * w / 2
    m.beam(p0 - r, p1 - r, bar, tint=tint)
    m.beam(p0 + r, p1 + r, bar, tint=tint)
    n = max(2, int((p1 - p0).length / step))
    for i in range(n):
        c = p0.lerp(p1, (i + 0.5) / n)
        m.beam(c - r, c + r, bar * 0.8, tint=tint)


def handrail(m, pts, normal, h=0.16, r=0.022, tint=None):
    nrm = Vector(normal).normalized() * h
    pts = [Vector(p) for p in pts]
    m.tube([pts[0]] + [p + nrm for p in pts] + [pts[-1]], r, 5, PAINT, tint or col(0.80, 0.55, 0.12))
    for p in pts[1:-1]:
        m.beam(p, p + nrm, r * 1.6, mat=PAINT, tint=tint or col(0.80, 0.55, 0.12))


def bent_pipe(m, pts, r, tint=STEEL, n=7, bend=None, clamps=0):
    """Pipe with rounded elbows and optional clamps."""
    pts = [Vector(p) for p in pts]
    b = bend or r * 3
    out = [pts[0]]
    for i in range(1, len(pts) - 1):
        a, c = (pts[i - 1] - pts[i]), (pts[i + 1] - pts[i])
        k = min(b, a.length * 0.45, c.length * 0.45)
        a.normalize()
        c.normalize()
        out += [pts[i] + a * k, pts[i] + (a + c) * k * 0.27, pts[i] + c * k]
    out.append(pts[-1])
    m.tube(out, r, n, METAL, tint)
    for i in range(len(pts) - 1):
        for j in range(clamps):
            f = (j + 0.5) / clamps
            p, d = pts[i].lerp(pts[i + 1], f), (pts[i + 1] - pts[i])
            if d.length > 6 * r:
                m.cyl(p - d.normalized() * r * 0.5, p + d.normalized() * r * 0.5, r * 1.45, n=8, tint=DARK)


def dish(m, pos, direction, r, tint=GREY, n=18):
    pos, d = Vector(pos), Vector(direction).normalized()
    prof = [(0.0, 0), (0.02 * r, 0.25 * r), (0.16 * r, 0.7 * r), (0.34 * r, 1.0 * r), (0.38 * r, 1.0 * r),
            (0.20 * r, 0.68 * r), (0.07 * r, 0.24 * r), (0.06 * r, 0)]
    m.lathe(prof, n, pos, d, PAINT, tint)
    tip = pos + d * r * 0.85
    q = d.to_track_quat("Z", "Y").to_matrix()
    for i in range(3):
        a = 2 * math.pi * i / 3
        m.beam(pos + q @ Vector((0.8 * r * math.cos(a), 0.8 * r * math.sin(a), 0.26 * r)), tip, 0.035 * r)
    m.cyl(tip - d * 0.06 * r, tip + d * 0.08 * r, 0.07 * r, n=8)
    m.cyl(pos - d * 0.25 * r, pos, 0.16 * r, n=10, tint=DARK)


def whip(m, p, d, L, r=0.03):
    p, d = Vector(p), Vector(d).normalized()
    m.cyl(p, p + d * L * 0.16, r * 2.2, r * 1.6, 6, tint=DARK)
    m.cyl(p + d * L * 0.16, p + d * L, r, r * 0.4, 5)


def radiator(m, root, out, along, w, h, tint=WHITE, ribs=6, thick=0.10, mat=METAL):
    """Cooling fin: slab with raised coolant tubes. root = centre of the attached edge."""
    root, o, a = Vector(root), Vector(out).normalized(), Vector(along).normalized()
    n = a.cross(o).normalized()
    q = Matrix((a, o, n)).transposed()
    if q.determinant() < 0:
        q = Matrix((-a, o, n)).transposed()
    with m.at(root, q):
        with m.plain():
            m.prism([(-w / 2, 0), (w / 2, 0), (w / 2, h * 0.8), (w * 0.36, h), (-w * 0.36, h), (-w / 2, h * 0.8)],
                    -thick / 2, thick / 2, "Z", 0.02, mat, tint)
        for i in range(ribs):
            y = h * (i + 0.7) / (ribs + 0.4)
            ww = w * (0.94 if y < h * 0.78 else 0.74)
            for s in (-1, 1):
                m.beam((-ww / 2, y, s * thick * 0.55), (ww / 2, y, s * thick * 0.55), h * 0.045, thick * 0.9, tint=DARK)
        for x in (-w * 0.5, w * 0.5):
            m.beam((x, 0, 0), (x, h * 0.8, 0), thick * 1.7, tint=STEEL, caps=True)


def container(m, L, w, h, tint, label, stripe=None, ribs=9):
    """Cargo container centred at the origin, long axis Y: corrugated walls, corner castings, doors on both ends."""
    fr = 0.16
    m.box((0, 0, 0), (w - 0.16, L - 0.16, h - 0.16), 0.02, PAINT, tuple(c * 0.86 for c in tint))
    for x in (-1, 1):
        for z in (-1, 1):
            m.beam((x * (w - fr) / 2, -L / 2 + 0.1, z * (h - fr) / 2), (x * (w - fr) / 2, L / 2 - 0.1, z * (h - fr) / 2), fr,
                   mat=PAINT, tint=tint)
            for y in (-1, 1):
                m.box((x * (w - 0.26) / 2, y * (L - 0.26) / 2, z * (h - 0.26) / 2), (0.30, 0.30, 0.30), 0.0, METAL, DARK)
    for y in (-1, 1):
        for x in (-1, 1):
            m.beam((x * (w - fr) / 2, y * (L - fr) / 2, -h / 2 + 0.1), (x * (w - fr) / 2, y * (L - fr) / 2, h / 2 - 0.1), fr,
                   mat=PAINT, tint=tint)
        for z in (-1, 1):
            m.beam((-w / 2 + 0.1, y * (L - fr) / 2, z * (h - fr) / 2), (w / 2 - 0.1, y * (L - fr) / 2, z * (h - fr) / 2), fr,
                   mat=PAINT, tint=tint)
        for x in (-0.33, -0.11, 0.11, 0.33):      # locking rods
            m.beam((x * w, y * (L / 2 - 0.03), -h * 0.42), (x * w, y * (L / 2 - 0.03), h * 0.42), 0.055, tint=GREY)
    rib = (L - 0.7) / ribs
    for i in range(ribs):
        y = -L / 2 + 0.35 + rib * (i + 0.5)
        if abs(y) < rib * 2.2:
            continue        # smooth label field
        for s in (-1, 1):
            m.box((s * (w / 2 - 0.06), y, 0), (0.09, rib * 0.5, h - 0.42), 0.0, PAINT, tint, drop=lambda n, c, s=s: n.x * s < -0.9)
            m.box((0, y, s * (h / 2 - 0.06)), (w - 0.42, rib * 0.5, 0.09), 0.0, PAINT, tint, drop=lambda n, c, s=s: n.z * s < -0.9)
    ink = stripe or col(0.88, 0.86, 0.78)
    for s in (-1, 1):
        m.text(label, (s * (w / 2 - 0.08), 0, 0.25), (0, s, 0), (0, 0, 1), h * 0.17, ink)
        m.quad(*[(s * (w / 2 - 0.055), s * a, z) for a, z in ((-rib * 1.3, -h * 0.17), (rib * 1.3, -h * 0.17), (rib * 1.3, -h * 0.12), (-rib * 1.3, -h * 0.12))],
               tint=ink)


def crew_cab(m, glass, w=3.6, l=3.6, h=2.35, tint=WHITE, frame=DARK, seats=2, eye=None, roof_tint=None):
    """Glazed cab in the current local frame: floor centre at the origin, forward +Y.
    `glass` must share the frame of `m`. Returns the eye position in the local frame of `m`."""
    x, yf, yb, sill = w / 2, l / 2, -l / 2, 0.92
    yt = yf - 0.95                                 # top edge of the raked windscreen
    glass.M = m.M.copy()
    wall = 0.12
    inner = col(0.30, 0.32, 0.34)
    # tub: outer skin and inner lining
    m.box((0, 0, -0.06), (w, l, 0.12), 0.0, METAL, DARK)
    m.box((0, yf - wall / 2, sill / 2), (w, wall, sill), 0.02, PAINT, tint)
    for s in (-1, 1):
        m.box((s * (x - wall / 2), 0, sill / 2), (wall, l, sill), 0.02, PAINT, tint)
    m.box((0, yb + 0.15, h / 2), (w, 0.30, h), 0.03, PAINT, tint)
    m.box((0, yb + 0.33, 1.05), (0.95, 0.08, 1.95), 0.05, METAL, GREY)         # rear hatch, inside
    m.box((0, (yb + yt) / 2, h + 0.02), (w + 0.06, yt - yb + 0.10, 0.18), 0.06, PAINT, roof_tint or tint)
    m.box((0, (yb + yt) / 2, h - 0.12), (w * 0.5, (yt - yb) * 0.6, 0.12), 0.04, METAL, DARK)   # overhead console
    m.box((0, yt + 0.02, h - 0.03), (w + 0.10, 0.16, 0.16), 0.03, METAL, frame)
    # window frame: sill rail, corner posts, centre posts
    for s in (-1, 1):
        m.beam((s * (x - 0.05), yf - 0.05, sill), (s * (x - 0.05), yt, h), 0.13, tint=frame)
        m.beam((s * w * 0.17, yf - 0.05, sill), (s * w * 0.17, yt, h), 0.07, tint=frame)
        m.beam((s * (x - 0.05), yb + 0.2, sill + 0.03), (s * (x - 0.05), yf, sill + 0.03), 0.12, 0.09, tint=frame, caps=True)
        m.beam((s * (x - 0.05), yt - 0.55, sill), (s * (x - 0.05), yt - 0.55, h), 0.10, tint=frame)
        m.beam((s * (x - 0.05), yb + 0.7, sill), (s * (x - 0.05), yb + 0.7, h), 0.14, tint=frame)
        glass.quad(*[(s * (x - 0.04), a, b) for a, b in ((yb + 0.3, sill), (yf - 0.05, sill), (yt, h), (yb + 0.3, h))], mat=GLASS)
    m.beam((-x, yf - 0.04, sill + 0.03), (x, yf - 0.04, sill + 0.03), 0.12, 0.09, tint=frame, caps=True)
    glass.quad((-x + 0.05, yf - 0.03, sill), (x - 0.05, yf - 0.03, sill), (x - 0.05, yt + 0.02, h), (-x + 0.05, yt + 0.02, h), mat=GLASS)
    # dashboard with screens, side consoles, seats
    m.prism([(yf - 0.15, sill - 0.02), (yf - 0.15, 0.35), (yf - 0.55, 0.35), (yf - 0.95, 0.62), (yf - 0.62, sill - 0.05)],
            -x + 0.15, x - 0.15, "X", 0.02, METAL, inner)
    dn = Vector((0, -(sill - 0.05 - 0.62), 0.33)).normalized() * 0.012
    n = max(3, int((w - 0.5) / 0.62))
    for i in range(n):
        cx = -(w - 0.5) / 2 + (w - 0.5) * (i + 0.5) / n
        a, b = Vector((0, yf - 0.93, 0.635)), Vector((0, yf - 0.64, sill - 0.065))
        hw = (w - 0.5) / n * 0.44
        m.screen(Vector((cx - hw, a.y, a.z)) + dn, Vector((cx + hw, a.y, a.z)) + dn, Vector((cx + hw, b.y, b.z)) + dn,
                 Vector((cx - hw, b.y, b.z)) + dn, (i * 3 + 1) % 8)
    for s in (-1, 1):
        m.box((s * (x - 0.32), 0.0, 0.36), (0.36, l - 1.3, 0.70), 0.03, METAL, inner)
        for i in range(5):
            m.lamp((s * (x - 0.32) + 0.10 * ((i % 2) - 0.5), -0.5 + i * 0.2, 0.72), (0.05, 0.05, 0.03),
                   ("amber", "green", "dimwarm", "red", "dimblue")[i])
    leather = col(0.16, 0.13, 0.11)
    sx = [0.0] if seats == 1 else [-w * 0.21, w * 0.21]
    ye = yf - 1.55
    for q in sx:
        m.box((q, ye - 0.05, 0.50), (0.56, 0.58, 0.16), 0.05, METAL, leather)
        m.box((q, ye - 0.40, 0.95), (0.54, 0.16, 0.85), 0.06, METAL, leather, rx(-8))
        m.box((q, ye - 0.47, 1.45), (0.30, 0.13, 0.24), 0.04, METAL, leather)
        m.cyl((q, ye - 0.05, 0.0), (q, ye - 0.05, 0.42), 0.09, n=8)
        m.beam((q + 0.36, ye + 0.05, 0.55), (q + 0.36, ye + 0.15, 0.78), 0.05, tint=BLACK)
    for (px, pz) in ((-0.3, 0), (0.3, 0)):
        m.lamp((px * w, (yb + yt) / 2, h - 0.19), (0.35, 0.10, 0.02), "dimwarm")
    return m.M @ Vector((sx[0], ye - 0.10, 1.42))


def vent_block(m, c, s, normal, slats=5, tint=DARK):
    """Louvred intake box on a surface: s = (width, height, depth)."""
    nrm = Vector(normal).normalized()
    q = nrm.to_track_quat("Z", "Y").to_matrix()
    with m.at(c, q):
        w, h, d = s
        for sy in (-1, 1):
            m.box((0, sy * (h / 2 - 0.05 * h), 0), (w, 0.1 * h, d), 0.02, METAL, tint)
        for sx in (-1, 1):
            m.box((sx * (w / 2 - 0.04 * w), 0, 0), (0.08 * w, h, d), 0.02, METAL, tint)
        m.quad((-w / 2, -h / 2, 0.02), (w / 2, -h / 2, 0.02), (w / 2, h / 2, 0.02), (-w / 2, h / 2, 0.02), METAL, BLACK)
        for i in range(slats):
            y = -h / 2 + h * (i + 0.8) / (slats + 0.6)
            m.box((0, y, d * 0.22), (w * 0.86, 0.045 * h, d * 0.42), 0.0, METAL, GREY, rx(35))


def equipment(m, c, size, normal, seed, tint=GREY, n=5, up=(0, 0, 1)):
    """Deliberate-looking equipment bay: a base plate with boxes, a bottle and pipes between them."""
    rnd = random.Random(seed)
    nrm = Vector(normal).normalized()
    q = nrm.to_track_quat("Z", "Y").to_matrix()
    w, h, d = size
    with m.at(c, q):
        m.box((0, 0, 0.05 * d), (w, h, 0.10 * d), 0.02, METAL, DARK)
        x = -w / 2
        centers = []
        for i in range(n):
            ww = w / n * rnd.uniform(0.6, 0.86)
            hh, dd = h * rnd.uniform(0.35, 0.82), d * rnd.uniform(0.35, 0.95)
            cx, cy = x + w / n / 2, (h - hh) / 2 * rnd.uniform(-0.8, 0.8)
            if rnd.random() < 0.3:
                m.capsule((cx, cy - hh / 2, 0.1 * d + ww * 0.42), (cx, cy + hh / 2, 0.1 * d + ww * 0.42), ww * 0.42, 10, 2, PAINT, tint)
                dd = ww * 0.8
            else:
                m.box((cx, cy, 0.1 * d + dd / 2), (ww, hh, dd), 0.05 * min(ww, hh), METAL if rnd.random() < 0.5 else PAINT, tint)
            centers.append((cx, cy, 0.1 * d + dd * 0.5))
            x += w / n
        r = 0.035 * min(w, h)
        for a, b in zip(centers, centers[1:]):
            y = rnd.uniform(-0.45, 0.45) * h
            m.tube([(a[0], y, a[2] * 0.8), ((a[0] + b[0]) / 2, y, max(a[2], b[2]) + 0.1 * d), (b[0], y, b[2] * 0.8)], r, 6)


__all__ = [k for k in dir() if not k.startswith("_")]
_ = (Row, ry, rz)
