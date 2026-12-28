"""Shared tiling PBR texture sets (numpy only, no Cycles bake).

One set covers `meters` of surface in both directions and is mapped by metric box projection, so nothing is ever
stretched and every ship/station shares the same few images. Livery and ambient occlusion come from vertex colours.
Image row 0 is v = 0 (bottom), so "down" (streaks, drips) means lower rows.
"""

import math
import os

import numpy as np

from marlin.texturing import groove, save_image, smooth, srgb, text_mask, to_srgb

# material name -> (file stem, metres per tile)
METERS = {"Ship_Paint": 12.0, "Ship_Metal": 6.0, "Station_Hull": 56.0, "Station_Metal": 36.0, "Station_Solar": 24.0}


# ---------------------------------------------------------------------------- periodic noise / filters
def pnoise(res, fx, fy, seed):
    """Value noise with fx * fy cells over the tile, wrapping."""
    g = np.random.default_rng(seed).random((fy, fx), dtype=np.float32)

    def axis(n, f):
        x = np.arange(n, dtype=np.float32) * f / n
        i = np.floor(x).astype(int)
        t = x - i
        return i % f, (i + 1) % f, t * t * (3 - 2 * t)
    x0, x1, tx = axis(res, fx)
    y0, y1, ty = axis(res, fy)
    a = g[:, x0] * (1 - tx) + g[:, x1] * tx
    return a[y0] * (1 - ty)[:, None] + a[y1] * ty[:, None]


def pfbm(res, fx, fy, octaves, seed):
    out = np.zeros((res, res), dtype=np.float32)
    amp, tot = 1.0, 0.0
    for o in range(octaves):
        if max(fx, fy) << o > res:
            break
        out += amp * pnoise(res, fx << o, fy << o, seed + 17 * o)
        tot += amp
        amp *= 0.5
    return out / tot


def pblur(a, r, passes=2):
    """Periodic box blur of radius r (pixels)."""
    for _ in range(passes):
        for ax in (0, 1):
            pad = [(0, 0)] * a.ndim
            pad[ax] = (r + 1, r)
            c = np.cumsum(np.pad(a, pad, mode="wrap"), axis=ax, dtype=np.float64)
            n = a.shape[ax]
            hi = np.take(c, np.arange(2 * r + 1, n + 2 * r + 1), axis=ax)
            lo = np.take(c, np.arange(0, n), axis=ax)
            a = ((hi - lo) / (2 * r + 1)).astype(np.float32)
    return a


def drip(src, decay):
    """Smear a mask downwards (towards lower rows) with exponential decay, wrapping."""
    acc = src[0].copy()
    out = src.copy()
    n = src.shape[0]
    for k in range(2 * n):
        i = (-k) % n
        acc = np.maximum(acc * decay, src[i])
        out[i] = np.maximum(out[i], acc)
    return out


# ---------------------------------------------------------------------------- panel layout
def bsp(rng, x0, y0, x1, y1, lo, hi, out):
    w, h = x1 - x0, y1 - y0
    split_x = w > hi or (w >= 2 * lo and rng.random() < 0.55 and w >= h)
    split_y = h > hi or (h >= 2 * lo and rng.random() < 0.55 and h > w)
    if split_x and (w >= h or not split_y) and w >= 2 * lo:
        c = x0 + int(rng.integers(lo, w - lo + 1))
        bsp(rng, x0, y0, c, y1, lo, hi, out)
        bsp(rng, c, y0, x1, y1, lo, hi, out)
    elif split_y and h >= 2 * lo:
        c = y0 + int(rng.integers(lo, h - lo + 1))
        bsp(rng, x0, y0, x1, c, lo, hi, out)
        bsp(rng, x0, c, x1, y1, lo, hi, out)
    else:
        out.append((x0, y0, x1, y1))


class Tile:
    """Canvas: metric height, base value, tint, roughness, metalness."""

    def __init__(self, res, meters, unit, value, rough, metal, seed):
        self.res, self.m, self.d, self.k = res, meters, res / meters, unit
        self.h = np.zeros((res, res), np.float32)
        self.val = np.full((res, res), value, np.float32)
        self.tint = np.zeros((res, res), np.float32)       # -1 cold .. +1 warm
        self.r = np.full((res, res), rough, np.float32)
        self.mt = np.full((res, res), metal, np.float32)
        self.seam = np.zeros((res, res), np.float32)
        self.rng = np.random.default_rng(seed)

    def win(self, x0, y0, x1, y1):
        """Slices + metric coordinates of a rect given in metres (no wrapping: panels stay inside the tile)."""
        a = [int(round(v * self.d)) for v in (x0, y0, x1, y1)]
        a = [min(max(v, 0), self.res) for v in a]
        s = (slice(a[1], a[3]), slice(a[0], a[2]))
        x = (np.arange(a[0], a[2]) + 0.5) / self.d
        y = (np.arange(a[1], a[3]) + 0.5) / self.d
        return s, x[None, :].astype(np.float32), y[:, None].astype(np.float32)

    @staticmethod
    def sdf(x, y, x0, y0, x1, y1, r=0.0):
        qx = np.abs(x - (x0 + x1) / 2) - (x1 - x0) / 2 + r
        qy = np.abs(y - (y0 + y1) / 2) - (y1 - y0) / 2 + r
        return np.sqrt(np.maximum(qx, 0) ** 2 + np.maximum(qy, 0) ** 2) + np.minimum(np.maximum(qx, qy), 0) - r

    def raised(self, x0, y0, x1, y1, height, r=0.02, edge=None, val=None, rough=None, metal=None):
        """Rounded block (height > 0) or recess (< 0) with a bevelled edge."""
        k = self.k
        s, x, y = self.win(x0 - 0.02 * k, y0 - 0.02 * k, x1 + 0.02 * k, y1 + 0.02 * k)
        d = self.sdf(x, y, x0, y0, x1, y1, min(r * k, (x1 - x0) / 2.01, (y1 - y0) / 2.01))
        m = 1 - smooth(-(edge or 0.012 * k), 0.0, d)
        self.h[s] += height * m
        if val is not None:
            self.val[s] = self.val[s] * (1 - m) + val * m
        if rough is not None:
            self.r[s] = self.r[s] * (1 - m) + rough * m
        if metal is not None:
            self.mt[s] = self.mt[s] * (1 - m) + metal * m

    def outline(self, x0, y0, x1, y1, depth, r=0.03, w=None):
        k = self.k
        s, x, y = self.win(x0 - 0.03 * k, y0 - 0.03 * k, x1 + 0.03 * k, y1 + 0.03 * k)
        g = groove(self.sdf(x, y, x0, y0, x1, y1, r * k), w or max(0.007 * k, 1.1 / self.d))
        self.h[s] -= depth * g
        self.seam[s] = np.maximum(self.seam[s], g)

    def bolts(self, pts, rad, height):
        for (px, py) in pts:
            s, x, y = self.win(px - 1.6 * rad, py - 1.6 * rad, px + 1.6 * rad, py + 1.6 * rad)
            if self.h[s].size == 0:
                continue
            d = np.sqrt((x - px) ** 2 + (y - py) ** 2)
            self.h[s] += height * (1 - smooth(0.6 * rad, 1.1 * rad, d))
            self.val[s] *= 1 - 0.25 * groove(d - rad * 1.2, rad * 0.35)

    def rivet_border(self, x0, y0, x1, y1, inset, spacing, rad, height):
        s, x, y = self.win(x0, y0, x1, y1)
        for along, across, e0, e1 in ((x, y, y0 + inset, y1 - inset), (y, x, x0 + inset, x1 - inset)):
            da = np.mod(along, spacing) - spacing / 2
            for e in (e0, e1):
                d = np.sqrt(da * da + (across - e) ** 2)
                self.h[s] += height * (1 - smooth(0.55 * rad, 1.1 * rad, d))

    def text(self, x, y, h, string, val, alpha=0.8):
        m = text_mask(string, 48)
        w = h * m.shape[1] / m.shape[0]
        s, gx, gy = self.win(x, y, x + w, y + h)
        if self.h[s].size == 0:
            return
        ix = np.clip(((gx[0] - x) / w * m.shape[1]).astype(int), 0, m.shape[1] - 1)
        iy = np.clip(((gy[:, 0] - y) / h * m.shape[0]).astype(int), 0, m.shape[0] - 1)
        a = m[np.ix_(iy, ix)] * alpha
        self.val[s] = self.val[s] * (1 - a) + val * a


# ---------------------------------------------------------------------------- panel features (all metric, unit k)
def f_hatch(t, x0, y0, x1, y1):
    k, g = t.k, t.rng
    t.raised(x0, y0, x1, y1, -0.006 * k, 0.05)
    t.outline(x0, y0, x1, y1, 0.012 * k, 0.05)
    t.raised(x0 + 0.05 * k, y0 + 0.05 * k, x1 - 0.05 * k, y1 - 0.05 * k, 0.004 * k, 0.04)
    c = 0.028 * k
    t.bolts([(x0 + c, y0 + c), (x1 - c, y0 + c), (x0 + c, y1 - c), (x1 - c, y1 - c)], 0.011 * k, 0.004 * k)
    ym = (y0 + y1) / 2
    t.raised(x1 - 0.14 * k, ym - 0.05 * k, x1 - 0.075 * k, ym + 0.05 * k, -0.012 * k, 0.01, val=0.22)
    if g.random() < 0.6:
        t.text(x0 + 0.08 * k, y1 - 0.16 * k, 0.06 * k, str(g.choice(["LOX", "AUX 2", "PWR", "TEST", "FUEL", "VENT"])), 0.12)


def f_louver(t, x0, y0, x1, y1):
    k = t.k
    t.raised(x0 - 0.03 * k, y0 - 0.03 * k, x1 + 0.03 * k, y1 + 0.03 * k, 0.008 * k, 0.03)
    s, x, y = t.win(x0, y0, x1, y1)
    p = 0.075 * k
    f = np.mod(y - y0, p) / p
    t.h[s] += (-0.022 + 0.026 * f) * k * np.ones_like(x)
    t.val[s] *= 0.25 + 0.75 * smooth(0.0, 0.55, f)
    t.mt[s] = 0.5


def f_plate(t, x0, y0, x1, y1):
    k = t.k
    t.raised(x0, y0, x1, y1, 0.010 * k, 0.06, val=float(t.val.flat[0]) * float(t.rng.uniform(0.82, 1.08)))
    c = 0.045 * k
    nx, ny = max(2, int((x1 - x0) / (0.30 * k))), max(2, int((y1 - y0) / (0.30 * k)))
    pts = [(x0 + c + (x1 - x0 - 2 * c) * i / (nx - 1), yy) for i in range(nx) for yy in (y0 + c, y1 - c)]
    pts += [(xx, y0 + c + (y1 - y0 - 2 * c) * i / (ny - 1)) for i in range(1, ny - 1) for xx in (x0 + c, x1 - c)]
    t.bolts(pts, 0.014 * k, 0.005 * k)


def f_pipes(t, x0, y0, x1, y1):
    k, g = t.k, t.rng
    s, x, y = t.win(x0, y0, x1, y1)
    t.h[s] -= 0.02 * k
    t.val[s] *= 0.45
    horiz = (x1 - x0) > (y1 - y0)
    a, c0, c1 = (y, y0, y1) if horiz else (x, x0, x1)
    c = c0 + 0.03 * k
    while c < c1 - 0.05 * k:
        r = float(g.uniform(0.016, 0.045)) * k
        if c + 2 * r > c1 - 0.02 * k:
            break
        d = (a - c - r) / r
        prof = np.sqrt(np.clip(1 - d * d, 0, 1))
        m = (np.abs(d) < 1).astype(np.float32)
        v = float(g.choice([0.36, 0.46, 0.52, 0.42]))
        t.h[s] += prof * r * 0.9 * np.ones_like(t.h[s])
        t.val[s] = t.val[s] * (1 - m) + v * m
        t.mt[s] = np.maximum(t.mt[s], 0.6 * m)
        t.tint[s] += m * float(g.uniform(-0.5, 0.9))
        c += 2 * r + float(g.uniform(0.012, 0.05)) * k
    n = max(1, int((max(x1 - x0, y1 - y0)) / (0.7 * k)))
    for i in range(n):
        f = (i + 0.5) / n
        if horiz:
            xc = x0 + (x1 - x0) * f
            t.raised(xc - 0.025 * k, y0 + 0.01 * k, xc + 0.025 * k, y1 - 0.01 * k, 0.02 * k, 0.01, val=0.3, metal=0.7)
        else:
            yc = y0 + (y1 - y0) * f
            t.raised(x0 + 0.01 * k, yc - 0.025 * k, x1 - 0.01 * k, yc + 0.025 * k, 0.02 * k, 0.01, val=0.3, metal=0.7)


def f_grid(t, x0, y0, x1, y1):
    k = t.k
    t.raised(x0 - 0.03 * k, y0 - 0.03 * k, x1 + 0.03 * k, y1 + 0.03 * k, 0.01 * k, 0.03)
    s, x, y = t.win(x0, y0, x1, y1)
    p = 0.085 * k
    d = np.minimum(np.abs(np.mod(x - x0, p) - p / 2), np.abs(np.mod(y - y0, p) - p / 2))
    m = smooth(0.012 * k, 0.022 * k, p / 2 - np.maximum(np.abs(np.mod(x - x0, p) - p / 2), np.abs(np.mod(y - y0, p) - p / 2)))
    del d
    t.h[s] -= 0.03 * k * m
    t.val[s] *= 1 - 0.75 * m
    t.mt[s] = 0.7


def f_ribs(t, x0, y0, x1, y1):
    k = t.k
    horiz = (x1 - x0) < (y1 - y0)
    L0, L1 = (y0, y1) if horiz else (x0, x1)
    n = max(2, int((L1 - L0) / (0.22 * k)))
    for i in range(n):
        c = L0 + (L1 - L0) * (i + 0.5) / n
        a = (x0, c - 0.03 * k, x1, c + 0.03 * k) if horiz else (c - 0.03 * k, y0, c + 0.03 * k, y1)
        t.raised(*a, 0.016 * k, 0.015)


def f_fan(t, x0, y0, x1, y1):
    k = t.k
    cx, cy, R = (x0 + x1) / 2, (y0 + y1) / 2, min(x1 - x0, y1 - y0) / 2
    s, x, y = t.win(cx - R, cy - R, cx + R, cy + R)
    r = np.sqrt((x - cx) ** 2 + (y - cy) ** 2) / R
    a = np.arctan2(y - cy, x - cx)
    ring = smooth(1.0, 0.94, r) * smooth(0.80, 0.86, r)
    inner = smooth(0.84, 0.80, r)
    blades = (0.5 + 0.5 * np.sin(a * 9 + r * 5)) * inner * smooth(0.22, 0.27, r)
    hub = smooth(0.24, 0.20, r)
    t.h[s] += k * (0.012 * ring - 0.035 * inner + 0.022 * blades + 0.03 * hub)
    t.val[s] *= 1 - inner * (0.8 - 0.4 * blades - 0.4 * hub)
    t.mt[s] = np.maximum(t.mt[s], inner * 0.7)


def f_boxes(t, x0, y0, x1, y1):
    """Cluster of machinery blocks."""
    k, g = t.k, t.rng
    s, _, _ = t.win(x0, y0, x1, y1)
    t.h[s] -= 0.015 * k
    t.val[s] *= 0.55
    G = 0.09 * k
    cells = []
    bsp(g, 0, 0, max(2, int((x1 - x0) / G)), max(2, int((y1 - y0) / G)), 1, 5, cells)
    for (a, b, c, d) in cells:
        if g.random() < 0.18:
            continue
        r = (x0 + a * G + 0.008 * k, y0 + b * G + 0.008 * k, x0 + c * G - 0.008 * k, y0 + d * G - 0.008 * k)
        t.raised(*r, float(g.uniform(0.01, 0.05)) * k, 0.012, val=float(g.uniform(0.25, 0.62)), metal=0.55)
        if g.random() < 0.3 and c - a > 1 and d - b > 1:
            f_grid(t, r[0] + 0.03 * k, r[1] + 0.03 * k, r[2] - 0.03 * k, r[3] - 0.03 * k)


def f_stencil(t, x0, y0, x1, y1):
    k, g = t.k, t.rng
    t.text(x0, y0, min(0.10 * k, (y1 - y0) * 0.6), str(g.choice(
        ["CAUTION", "NO STEP", "GROUND HERE", "LIFT POINT", "SECTION 4", "BAY C-12", "PRESSURE", "REF 0417"])), 0.10)


def f_none(t, x0, y0, x1, y1):
    pass


FEATURES = {"hatch": (f_hatch, 0.4, 1.3), "louver": (f_louver, 0.4, 1.4), "plate": (f_plate, 0.4, 2.5),
            "pipes": (f_pipes, 0.22, 9.0), "grid": (f_grid, 0.3, 1.2), "ribs": (f_ribs, 0.4, 3.0),
            "fan": (f_fan, 0.5, 1.3), "boxes": (f_boxes, 0.4, 9.0), "stencil": (f_stencil, 0.35, 2.0),
            "none": (f_none, 0.0, 9.0)}


def make_panels(res, meters, unit, value, rough, metal, seed, grid, lo, hi, weights, level=0.004, seam=0.010,
                rivets=0.5, chip=0.5, streaks=0.5, variation=0.10):
    t = Tile(res, meters, unit, value, rough, metal, seed)
    g, k = t.rng, unit
    rects = []
    bsp(g, 0, 0, grid, grid, lo, hi, rects)
    cell = meters / grid
    names, w = list(weights), np.array(list(weights.values()), float)
    w /= w.sum()
    edge_mask = np.zeros((res, res), np.float32)
    seam_w = max(0.006 * k, 1.0 / t.d)
    for (a, b, c, d) in rects:
        x0, y0, x1, y1 = a * cell, b * cell, c * cell, d * cell
        s, x, y = t.win(x0, y0, x1, y1)
        dist = np.minimum(np.minimum(x - x0, x1 - x), np.minimum(y - y0, y1 - y))
        t.val[s] *= 1 + variation * float(g.uniform(-1, 0.7))
        t.tint[s] += float(g.uniform(-0.5, 0.5))
        t.r[s] += float(g.uniform(-0.06, 0.06))
        t.h[s] += float(g.uniform(0, level)) * k * smooth(0, 2 * seam_w, dist) - seam * k * groove(dist, seam_w)
        t.seam[s] = np.maximum(t.seam[s], groove(dist, seam_w * 1.1))
        edge_mask[s] = np.maximum(edge_mask[s], np.exp(-dist / (0.05 * k)))
        pw, ph = x1 - x0, y1 - y0
        if g.random() < rivets and min(pw, ph) > 0.3 * k:
            t.rivet_border(x0, y0, x1, y1, 0.045 * k, 0.11 * k, max(0.010 * k, 1.3 / t.d), 0.0035 * k)
        name = str(g.choice(names, p=w))
        fn, fmin, fmax = FEATURES[name]
        m = 0.10 * k
        aw, ah = pw - 2 * m, ph - 2 * m
        if min(aw, ah) < fmin * k:
            continue
        fw = min(aw, float(g.uniform(0.55, 1.0)) * aw if aw > 2 * fmin * k else aw, fmax * k)
        fh = min(ah, float(g.uniform(0.55, 1.0)) * ah if ah > 2 * fmin * k else ah, fmax * k)
        fx = x0 + m + float(g.uniform(0, 1)) * (aw - fw)
        fy = y0 + m + float(g.uniform(0, 1)) * (ah - fh)
        fn(t, fx, fy, fx + fw, fy + fh)
    return finish(t, edge_mask, chip, streaks, seed)


def finish(t, edge_mask, chip, streaks, seed):
    res, k = t.res, t.k
    big = pfbm(res, 4, 4, 4, seed + 1)
    fine = pfbm(res, 64, 64, 4, seed + 2)
    mid = pfbm(res, 16, 16, 4, seed + 3)
    # chipped paint: along panel edges, clustered
    wv = fine * 0.75 + mid * 0.35 + 0.30 * edge_mask * smooth(0.40, 0.65, big)
    chips = smooth(0.80, 0.84, wv) * chip
    core = smooth(0.86, 0.89, wv) * chip
    val = t.val * (0.93 + 0.14 * mid)
    val = val * (1 - chips) + 0.30 * chips
    val = val * (1 - core) + 0.52 * core
    t.mt = np.maximum(t.mt, core * 0.85)
    t.h -= chips * 0.0012 * k
    # grime: recesses, plus streaks running down from seams and vents
    cav = np.clip((pblur(t.h, max(2, int(0.05 * k * t.d))) - t.h) / (0.012 * k), 0, 1)
    src = np.clip(t.seam * smooth(0.52, 0.72, pfbm(res, 96, 12, 3, seed + 5)) + 0.7 * smooth(0.6, 1.0, cav), 0, 1)
    run = pblur(drip(src, math.exp(-1.0 / (0.45 * k * t.d))), 1, 1) * (0.35 + 0.65 * pfbm(res, 128, 4, 3, seed + 6))
    grime = np.clip(0.75 * cav + streaks * run + 0.30 * smooth(0.5, 0.8, big) * mid, 0, 1)
    col = np.repeat(val[:, :, None], 3, 2)
    warm = np.array([0.035, 0.0, -0.045], np.float32)
    col = col * (1 + t.tint[:, :, None] * warm)
    grimec = np.array([0.105, 0.085, 0.066], np.float32)
    col = col * (1 - 0.72 * grime[:, :, None]) + grimec * 0.72 * grime[:, :, None]
    rough = np.clip(t.r + 0.10 * (mid - 0.5) + 0.22 * grime - 0.10 * core + 0.12 * (fine - 0.5), 0.08, 1)
    ao = np.clip(1 - 0.75 * cav, 0, 1)
    orm = np.stack([ao, rough, np.clip(t.mt * (1 - 0.5 * grime), 0, 1)], -1)
    # the synthesis works on perceptual values: store them as sRGB directly
    return {"color": np.clip(col, 0, 1), "orm": orm, "normal": normal(t.h, t.d)}


def normal(h, density):
    gx = (np.roll(h, -1, 1) - np.roll(h, 1, 1)) * 0.5 * density
    gy = (np.roll(h, -1, 0) - np.roll(h, 1, 0)) * 0.5 * density
    n = np.stack([-gx, -gy, np.ones_like(h)], -1)
    return n / np.linalg.norm(n, axis=-1, keepdims=True) * 0.5 + 0.5


def solar(res, seed=5):
    """24 m of photovoltaic cells: 2 m cells in 8 m framed modules."""
    m = METERS["Station_Solar"]
    d = res / m
    x = (np.arange(res) + 0.5)[None, :] / d
    y = (np.arange(res) + 0.5)[:, None] / d
    fr = np.maximum(np.abs(np.mod(x, 8.0) - 4.0), np.abs(np.mod(y, 8.0) - 4.0))
    frame = smooth(3.80, 3.86, fr)
    ce = np.maximum(np.abs(np.mod(x, 2.0) - 1.0), np.abs(np.mod(y, 2.0) - 1.0))
    gap = smooth(0.94, 0.97, ce)
    bus = groove(np.abs(np.mod(x, 1.0) - 0.5), 0.02)
    fing = 0.5 + 0.5 * np.cos(y * math.tau * 6)
    g = np.random.default_rng(seed)
    cv = np.kron(g.random((12, 12)), np.ones((res // 12 + 1, res // 12 + 1)))[:res, :res].astype(np.float32)
    mv = np.kron(g.random((3, 3)), np.ones((res // 3 + 1, res // 3 + 1)))[:res, :res].astype(np.float32)
    cell = np.stack([0.085 + 0.045 * cv, 0.17 + 0.075 * cv + 0.04 * mv, 0.40 + 0.17 * cv + 0.07 * mv], -1)
    cell *= (0.92 + 0.08 * fing)[..., None]
    col = cell * (1 - 0.6 * gap[..., None])
    b = (bus * 0.5)[..., None]
    col = col * (1 - b) + np.array([0.45, 0.47, 0.52]) * b
    col = col * (1 - frame[..., None]) + np.array([0.52, 0.53, 0.55]) * frame[..., None]
    dust = pfbm(res, 6, 6, 5, seed + 9)
    col = col * (1 - 0.10 * dust[..., None]) + 0.10 * dust[..., None] * np.array([0.35, 0.32, 0.28])
    rough = 0.20 + 0.16 * dust + 0.30 * frame + 0.1 * gap
    orm = np.stack([1 - 0.3 * gap, rough, 0.35 + 0.35 * frame], -1)
    h = (0.05 * frame - 0.012 * gap + 0.004 * cv).astype(np.float32)
    return {"color": np.clip(col, 0, 1).astype(np.float32), "orm": orm.astype(np.float32), "normal": normal(h, d)}


# ---------------------------------------------------------------------------- emissive atlas
# rows of the 1024 px "Lights" atlas: name -> (first px row, rows, strip height in metres when mapped at 1:1)
ROWS = {"win_warm": (0, 64), "win_cool": (64, 64), "win_deck": (128, 128), "win_big": (256, 64), "strip": (320, 32),
        "dash": (352, 32), "green": (384, 128), "furnace": (512, 128), "portal": (640, 64), "screens": (704, 128),
        "bay": (832, 64), "swatch": (960, 64)}
SWATCHES = ["red", "green", "white", "amber", "blue", "warm", "cyan", "dark", "orange", "magenta", "dimwarm", "dimblue", "softcyan", "softwarm"]
SWATCH_COL = {"red": (1.0, 0.03, 0.02), "green": (0.03, 1.0, 0.16), "white": (1.0, 0.96, 0.9), "amber": (1.0, 0.5, 0.06),
              "blue": (0.12, 0.45, 1.0), "warm": (0.9, 0.62, 0.32), "cyan": (0.12, 0.85, 1.0), "dark": (0, 0, 0),
              "orange": (1.0, 0.26, 0.03), "magenta": (0.8, 0.10, 0.75), "dimwarm": (0.22, 0.13, 0.05),
              "dimblue": (0.03, 0.09, 0.2), "softcyan": (0.05, 0.36, 0.46), "softwarm": (0.42, 0.28, 0.14)}
ATLAS = 1024


def lights():
    """(base colour, emission), both linear, ATLAS^2."""
    n = ATLAS
    g = np.random.default_rng(77)
    base = np.full((n, n, 3), 0.035, np.float32)
    em = np.zeros((n, n, 3), np.float32)

    def windows(y0, ph, cw, gap, mx, my, cols, lit, seed, mull=0):
        r = np.random.default_rng(seed)
        base[y0:y0 + ph] = 0.10
        cnt = n // cw
        for i in range(cnt):
            if gap and i % gap == gap - 1:
                continue
            on = r.random() < lit
            c = np.array(cols[int(r.integers(len(cols)))], np.float32) * float(r.uniform(0.35, 1.0))
            ys, xs = slice(y0 + my, y0 + ph - my), slice(i * cw + mx, (i + 1) * cw - mx)
            base[ys, xs] = 0.015
            if on:
                grad = np.linspace(0.65, 1.1, ys.stop - ys.start, dtype=np.float32)[:, None, None]
                em[ys, xs] = c * grad
                if r.random() < 0.35:     # furniture / people silhouettes
                    w = xs.stop - xs.start
                    a = xs.start + int(r.integers(0, max(1, w // 2)))
                    em[y0 + my:y0 + my + (ph - 2 * my) // 3, a:a + max(1, w // 3)] *= 0.25
            else:
                em[ys, xs] = np.array((0.010, 0.014, 0.022))
            if mull:
                for q in range(1, mull):
                    xm = xs.start + (xs.stop - xs.start) * q // mull
                    em[ys, xm:xm + 1] = 0
                    base[ys, xm:xm + 1] = 0.1

    warm = [(1.0, 0.66, 0.32), (1.0, 0.76, 0.48), (0.95, 0.55, 0.22)]
    cool = [(0.62, 0.82, 1.0), (0.80, 0.92, 1.0), (0.45, 0.72, 1.0)]
    windows(0, 64, 32, 8, 7, 18, warm, 0.62, 1)
    windows(64, 64, 32, 9, 6, 20, cool, 0.6, 2)
    windows(128, 64, 32, 11, 9, 20, warm + cool[:1], 0.5, 3)
    windows(192, 64, 32, 7, 9, 20, warm, 0.42, 4)
    windows(256, 64, 128, 0, 5, 8, warm[:2] + cool[:1], 0.85, 5, mull=4)
    y = np.arange(n)[:, None].astype(np.float32)
    x = np.arange(n)[None, :].astype(np.float32)

    def row(name):
        a, h = ROWS[name]
        return slice(a, a + h), (y[a:a + h] - a + 0.5) / h
    s, v = row("strip")
    band = smooth(0.18, 0.30, v) * smooth(0.82, 0.70, v) * (np.mod(x, 128) > 6)
    em[s] = band[..., None] * np.array((1.0, 0.95, 0.86)) * 0.5
    s, v = row("dash")
    band = smooth(0.2, 0.3, v) * smooth(0.8, 0.7, v) * (np.mod(x, 64) < 34)
    em[s] = band[..., None] * np.array((1.0, 0.5, 0.06))
    # greenhouse: rows of plants under pink/white grow light
    s, v = row("green")
    leaf = np.zeros((128, n), np.float32)
    for o, f in enumerate((16, 32, 64, 128)):
        a = pnoise(n, f, f, 40 + o)[:128]
        leaf += a / (o + 1)
    leaf /= 2.083
    shelf = np.mod(v * 4, 1.0)
    lamp = groove(shelf - 0.92, 0.05) * (np.mod(x, 32) > 3)
    plants = smooth(0.78, 0.40, shelf - 0.35 * (leaf - 0.5)) * smooth(0.02, 0.12, shelf)
    glow = 0.35 + 0.65 * smooth(0.0, 0.9, shelf)
    em[s] = (plants * glow * (0.12 + 1.0 * leaf))[..., None] * np.array((0.09, 0.50, 0.06)) \
        + lamp[..., None] * np.array((0.75, 0.42, 0.68)) + 0.02 * np.array((0.8, 0.5, 0.9))
    em[s] *= (np.mod(x, 128) > 5)[..., None]
    base[s] = 0.03
    s, v = row("furnace")
    a = pnoise(n, 24, 24, 51)[:128] * 0.6 + pnoise(n, 96, 96, 52)[:128] * 0.4
    heat = np.clip(a * 1.5 - 0.15, 0, 1) * smooth(0, 0.12, v) * smooth(1, 0.88, v)
    bars = (np.mod(x, 64) > 9)
    heat = heat * bars
    em[s] = np.stack([np.clip(heat * 1.2, 0, 1), heat ** 1.8 * 0.44, heat ** 4 * 0.16], -1)
    s, v = row("portal")
    p = np.mod(x, 256) / 256
    core = groove(v - 0.5, 0.16) * smooth(0.02, 0.05, p) * smooth(0.98, 0.95, p)
    halo = groove(v - 0.5, 0.42) * smooth(0.0, 0.05, p) * smooth(1.0, 0.95, p)
    em[s] = core[..., None] * np.array((0.75, 0.95, 1.0)) + 0.35 * halo[..., None] * np.array((0.10, 0.45, 1.0))
    s, v = row("bay")       # hangar back wall: bright doors between dark frames
    door = (np.mod(x, 128) > 14) & (np.mod(x, 128) < 114)
    slat = 0.7 + 0.3 * (np.mod(v * 10, 1.0) > 0.3)
    em[s] = (door * slat * smooth(0.05, 0.12, v) * smooth(0.95, 0.85, v) * 0.32)[..., None] * np.array((1.0, 0.72, 0.42))
    base[s] = 0.12
    # cockpit screens: 8 pages of 128 px
    a0, h0 = ROWS["screens"]
    for i in range(8):
        xs = slice(i * 128, (i + 1) * 128)
        lx, ly = np.meshgrid(np.linspace(-1, 1, 128), np.linspace(-1, 1, 128))
        c = np.array([(0.15, 1.0, 0.7), (1.0, 0.55, 0.08), (0.25, 0.7, 1.0)][i % 3], np.float32)
        m = np.zeros((128, 128), np.float32)
        kind = i % 4
        if kind == 0:
            r = np.hypot(lx, ly)
            for q in (0.3, 0.6, 0.85):
                m = np.maximum(m, groove(r - q, 0.02))
            m = np.maximum(m, 0.6 * (r < 0.85) * np.clip(1 - np.mod(np.arctan2(ly, lx) - 1, math.tau), 0, 1))
            for _ in range(6):
                bx, by = g.uniform(-0.6, 0.6, 2)
                m = np.maximum(m, (np.hypot(lx - bx, ly - by) < 0.05) * 1.0)
        elif kind == 1:
            for q in range(6):
                hh = g.uniform(0.3, 1.5)
                m = np.maximum(m, ((np.abs(lx + 0.75 - q * 0.3) < 0.1) & (ly > -0.8) & (ly < -0.8 + hh)) * 0.9)
        elif kind == 2:
            rown = np.floor((ly + 1) * 7)
            fr = np.mod((ly + 1) * 7, 1)
            ln = 0.4 + 0.5 * np.mod(rown * 0.37 + i * 0.2, 1)
            m = ((fr > 0.3) & (fr < 0.65) & (lx > -0.85) & (lx < -0.85 + 1.7 * ln)
                 & (np.mod(np.floor((lx + 1) * 22), 5) != 4)) * 0.9
        else:
            m = np.maximum(groove(ly - 0.35 * np.sin(lx * 5 + i), 0.03), 0.25 * (np.mod((lx + 1) * 5, 1) < 0.05))
            m = np.maximum(m, 0.25 * (np.mod((ly + 1) * 5, 1) < 0.05))
        m = m * ((np.abs(lx) < 0.94) & (np.abs(ly) < 0.94)) + 0.03
        em[a0:a0 + h0, xs] = m[..., None] * c * 0.28
    a0, h0 = ROWS["swatch"]
    for i, nm in enumerate(SWATCHES):
        em[a0:a0 + h0, i * 64:(i + 1) * 64] = SWATCH_COL[nm]
        base[a0:a0 + h0, i * 64:(i + 1) * 64] = 0.02 if nm == "dark" else 0.2
    return base, np.clip(em, 0, 1)


SETS = {
    "Ship_Paint": lambda r: make_panels(r, 12.0, 1.0, 0.80, 0.42, 0.0, 11, 64, 5, 17, {
        "none": 7, "hatch": 3, "louver": 1.2, "plate": 2.2, "stencil": 2.2, "grid": 0.6, "ribs": 0.6},
        level=0.005, rivets=0.6, chip=0.9, streaks=0.55, variation=0.09),
    "Ship_Metal": lambda r: make_panels(r, 6.0, 0.8, 0.52, 0.42, 0.80, 23, 48, 3, 12, {
        "none": 2, "boxes": 3, "pipes": 3, "louver": 1.5, "plate": 2, "grid": 1.5, "ribs": 1.5, "fan": 1.2},
        level=0.012, rivets=0.5, chip=0.2, streaks=0.5, variation=0.18),
    "Station_Hull": lambda r: make_panels(r, 56.0, 4.4, 0.76, 0.50, 0.05, 37, 64, 4, 15, {
        "none": 5, "hatch": 1.5, "louver": 1.0, "plate": 2.4, "ribs": 1.4, "grid": 0.9, "pipes": 0.7, "boxes": 0.5},
        level=0.008, rivets=0.35, chip=0.55, streaks=0.8, variation=0.12),
    "Station_Metal": lambda r: make_panels(r, 36.0, 3.6, 0.46, 0.50, 0.72, 41, 48, 3, 11, {
        "none": 1.5, "boxes": 3.5, "pipes": 3, "louver": 1, "plate": 1.5, "grid": 1.5, "ribs": 1.5, "fan": 1.4},
        level=0.014, rivets=0.3, chip=0.25, streaks=0.6, variation=0.18),
    "Station_Solar": solar,
}


def write_all(ship_dir, station_dir, res=2048, only=None):
    for name, make in SETS.items():
        if only and name not in only:
            continue
        out_dir = ship_dir if name.startswith("Ship") else station_dir
        r = res // 2 if name == "Station_Solar" else res
        out = make(r)
        stem = name.lower()
        save_image(name + "_BaseColor", out["color"], os.path.join(out_dir, stem + "_basecolor.jpg"), "sRGB", "JPEG")
        save_image(name + "_ORM", out["orm"], os.path.join(out_dir, stem + "_orm.jpg"), "Non-Color", "JPEG")
        save_image(name + "_Normal", out["normal"], os.path.join(out_dir, stem + "_normal.png"), "Non-Color", "PNG")
        print("[tiles]", name, r, flush=True)
    if not only or "Lights" in only:
        base, em = lights()
        save_image("Lights_BaseColor", to_srgb(base), os.path.join(ship_dir, "lights_basecolor.png"), "sRGB", "PNG")
        save_image("Lights_Emission", to_srgb(em), os.path.join(ship_dir, "lights_emission.png"), "sRGB", "PNG")


_ = srgb
