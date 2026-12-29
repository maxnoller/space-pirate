# /// script
# dependencies = ["numpy", "scipy"]
# ///
"""Synthesises the sounds of breaking rock from scratch (no samples, so no licences).

Run from the repo root:  uv run art/audio/make_rock_sfx.py
Writes 48 kHz 16-bit mono WAVs to game/assets/audio/rocks/. Deterministic (fixed seeds).

Stone breaks in many tiny events: every sound is a cloud of short grains whose rate and size change
over time, on top of a dull body thump. The building blocks come from make_weapon_sfx.py.
"""
import numpy as np

import make_weapon_sfx as w
from make_weapon_sfx import SR, crisp, darken, drive, env, filt, mix, modes, noise, space, sweep

w.OUT = w.OUT.parent / "rocks"


def grains(rng, dur, count, spread, low, high, size=(0.0015, 0.007)):
    """Clicks of splitting stone, dense at first and thinning out."""
    out = np.zeros(int(SR * dur))
    for _ in range(count):
        at = rng.exponential(spread)
        if at > dur - 0.05:
            continue
        decay = np.exp(rng.uniform(np.log(size[0]), np.log(size[1])))
        centre = np.exp(rng.uniform(np.log(low), np.log(high)))
        g = filt(noise(rng, 0.04), "bandpass", [centre * 0.6, min(centre * 1.7, 20000)]) * env(0.04, decay, 0.0002)
        i = int(at * SR)
        out[i:i + len(g)] += g / np.max(np.abs(g)) * rng.uniform(0.2, 1.0) ** 2 * np.exp(-at / (spread * 3))
    return out


def crack(seed):
    """A heavy hit splits the face of a rock: hard snap, body, a run of smaller cracks."""
    rng = np.random.default_rng(200 + seed)
    d = 1.5
    snap = filt(noise(rng, 0.02), "highpass", 1800) * env(0.02, 0.003, 0.0001)
    face = drive(filt(noise(rng, 0.2), "bandpass", [260, 4200]) * env(0.2, 0.03, 0.0003) * 3, 2.2)
    body = sweep(0.5, 210, 48, 0.03) * env(0.5, 0.11, 0.0006)
    knock = modes(0.25, rng.uniform(0.9, 1.1) * np.array([130, 245, 390, 620]), [0.06, 0.045, 0.03, 0.018], [1, .8, .6, .4])
    run = grains(rng, d, 70, 0.22, 700, 7000)
    x = mix(d, (snap, 1.2, 0), (face, 1.0, 0), (body, 0.9, 0), (knock, 0.5, 0), (run, 0.6, 0.02))
    w.save(f"crack_{seed}", space(crisp(drive(x, 1.8), 0.5), rng, 0.22, 0.18, 4200), -1.0, 0.3)


def split(seed):
    """A big rock giving way: groaning cracks that speed up, then the deep break."""
    rng = np.random.default_rng(220 + seed)
    d = 3.4
    out = np.zeros(int(SR * d))
    at, gap = 0.0, 0.13
    while at < 0.62:
        k = 0.35 + at
        snap = drive(filt(noise(rng, 0.09), "bandpass", [240, 3800]) * env(0.09, 0.014, 0.0002) * 3, 2.0)
        knock = sweep(0.2, 190 * rng.uniform(0.8, 1.2), 60, 0.02) * env(0.2, 0.04, 0.0005)
        i = int(at * SR)
        out[i:i + len(snap)] += snap * k * 0.8
        out[i:i + len(knock)] += knock * k
        at += gap * rng.uniform(0.6, 1.3)
        gap *= 0.84
    groan = filt(noise(rng, 0.8), "bandpass", [70, 260]) * np.linspace(0.05, 1, int(SR * 0.8)) ** 2
    groan /= np.max(np.abs(groan))
    blast = darken(noise(rng, 2.6) * env(2.6, 0.24, 0.001), 6500, 190, 0.16)
    boom = sweep(1.8, 105, 27, 0.08) * env(1.8, 0.42, 0.001)
    rubble = grains(rng, 2.6, 220, 0.5, 280, 4200, (0.003, 0.014))
    rumble = filt(noise(rng, 2.6), "lowpass", 150, 3) * env(2.6, 0.7, 0.03)
    rumble /= np.max(np.abs(rumble))
    x = mix(d, (out, 0.8, 0), (groan, 0.45, 0), (blast, 1.2, 0.66), (boom, 1.2, 0.66), (rubble, 0.8, 0.68), (rumble, 0.5, 0.68))
    w.save(f"split_{seed}", space(crisp(drive(x, 1.9), 0.4), rng, 0.45, 0.24, 2600), -0.5, 0.8)


def burst(seed):
    """A small rock shattering."""
    rng = np.random.default_rng(240 + seed)
    d = 1.7
    snap = filt(noise(rng, 0.02), "highpass", 1600) * env(0.02, 0.004, 0.0001)
    blast = darken(noise(rng, 1.0) * env(1.0, 0.09, 0.0005), 9000, 350, 0.07)
    boom = sweep(0.7, 170, 42, 0.04) * env(0.7, 0.15, 0.0008)
    rubble = grains(rng, d, 130, 0.24, 500, 6500, (0.002, 0.01))
    x = mix(d, (snap, 1.2, 0), (blast, 1.3, 0), (boom, 0.9, 0), (rubble, 0.9, 0.015))
    w.save(f"burst_{seed}", space(crisp(drive(x, 1.9), 0.5), rng, 0.26, 0.18, 4000), -0.8, 0.3)


def crumble(seed):
    """Loose lumps breaking into gravel."""
    rng = np.random.default_rng(260 + seed)
    d = 0.8
    crunch = drive(filt(noise(rng, 0.1), "bandpass", [380, 4600]) * env(0.1, 0.02, 0.0004) * 3, 2.0)
    body = modes(0.15, rng.uniform(0.9, 1.15) * np.array([210, 340, 560]), [0.03, 0.022, 0.014], [1, .7, .5])
    gravel = grains(rng, d, 60, 0.13, 900, 8000)
    w.save(f"crumble_{seed}", mix(d, (crunch, 0.8, 0), (body, 0.5, 0), (gravel, 0.9, 0.005)), -2.0, 0.15)


def collect():
    """An ore chunk dropping into the hold: scoop, clunk, short confirming tone."""
    rng = np.random.default_rng(280)
    scoop = filt(noise(rng, 0.16), "bandpass", [500, 3000]) * np.linspace(0, 1, int(SR * 0.16)) ** 2
    clunk = modes(0.3, [190, 330, 710, 1490], [0.06, 0.045, 0.025, 0.012], [1, .8, .5, .3])
    tone = modes(0.4, [784, 1175], [0.09, 0.08], [1, .6]) * np.minimum(w.t_(0.4) / 0.004, 1)
    w.save("collect_1", mix(0.7, (scoop, 0.35, 0), (clunk, 0.9, 0.15), (tone, 0.25, 0.2)), -5.0, 0.1)


if __name__ == "__main__":
    for s in range(1, 4):
        crack(s), burst(s), crumble(s)
    for s in range(1, 3):
        split(s)
    collect()
    print(f"wrote {len(list(w.OUT.glob('*.wav')))} sounds to {w.OUT}")
