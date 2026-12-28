# /// script
# dependencies = ["numpy", "scipy"]
# ///
"""Synthesises every weapon sound of the game from scratch (no samples, so no licences).

Run from the repo root:  uv run art/audio/make_weapon_sfx.py
Writes 48 kHz 16-bit mono WAVs to game/assets/audio/weapons/. Deterministic (fixed seeds).

Each shot is layered: a click transient (crispness), a crack or zap (character), a pitched-down
thump (weight) and a filtered noise tail (space). Variations avoid the "machine" repetition.
"""
import pathlib
import wave

import numpy as np
from scipy.signal import butter, fftconvolve, sosfilt

SR = 48000
OUT = pathlib.Path(__file__).resolve().parents[2] / "game/assets/audio/weapons"


def t_(dur):
    return np.arange(int(SR * dur)) / SR


def noise(rng, dur):
    return rng.standard_normal(int(SR * dur))


def filt(x, kind, freq, order=2):
    return sosfilt(butter(order, freq, kind, fs=SR, output="sos"), x)


def env(dur, decay, attack=0.0005):
    t = t_(dur)
    return np.minimum(t / attack, 1.0) * np.exp(-t / decay)


def sweep(dur, f0, f1, tau, phase=0.0):
    """Sine falling exponentially from f0 towards f1."""
    f = f1 + (f0 - f1) * np.exp(-t_(dur) / tau)
    return np.sin(2 * np.pi * np.cumsum(f) / SR + phase)


def mix(dur, *layers):
    """layers: (signal, gain, start seconds)"""
    out = np.zeros(int(SR * dur))
    for sig, gain, start in layers:
        i = int(start * SR)
        n = min(len(sig), len(out) - i)
        out[i:i + n] += sig[:n] * gain
    return out


def drive(x, amount):
    return np.tanh(x * amount) / np.tanh(amount)


def crisp(x, amount, freq=1600.0):
    """Presence boost: lifts everything above `freq` so attacks cut through the bass."""
    return x + filt(x, "highpass", freq, 1) * amount


def space(x, rng, decay, wet, dark=5000.0):
    """Short synthetic reverb: decaying noise as impulse response."""
    ir = filt(noise(rng, decay * 4) * np.exp(-t_(decay * 4) / decay), "lowpass", dark)
    ir[: int(0.006 * SR)] = 0.0
    ir /= np.sqrt(np.sum(ir ** 2))
    return x + fftconvolve(x, ir)[: len(x)] * wet


def modes(dur, freqs, decays, gains):
    t = t_(dur)
    return sum(g * np.sin(2 * np.pi * f * t) * np.exp(-t / d) for f, d, g in zip(freqs, decays, gains))


def save(name, x, peak_db=-1.0, fade=0.02):
    x = filt(x, "highpass", 28.0)
    n = int(fade * SR)
    if n:
        x[-n:] *= np.linspace(1, 0, n) ** 2
    x = x / np.max(np.abs(x)) * 10 ** (peak_db / 20)
    OUT.mkdir(parents=True, exist_ok=True)
    with wave.open(str(OUT / f"{name}.wav"), "wb") as f:
        f.setnchannels(1)
        f.setsampwidth(2)
        f.setframerate(SR)
        f.writeframes((x * 32767).astype("<i2").tobytes())


def wing_gun(seed):
    rng = np.random.default_rng(seed)
    p = rng.uniform(0.95, 1.05)
    d = 0.32
    click = filt(noise(rng, 0.012), "highpass", 4500) * env(0.012, 0.0016, 0.0001)
    crack = filt(noise(rng, 0.09), "bandpass", [1100 * p, 7200]) * env(0.09, 0.014, 0.0002)
    snap = sweep(0.06, 2300 * p, 340 * p, 0.007) * env(0.06, 0.012, 0.0002)
    punch = sweep(0.16, 330 * p, 72 * p, 0.016) * env(0.16, 0.036, 0.0006)
    bolt = modes(0.05, [2730 * p, 4110 * p, 6350 * p], [0.009, 0.006, 0.004], [1, .7, .5])
    tail = filt(noise(rng, d), "bandpass", [260, 2600]) * env(d, 0.055, 0.004)
    x = mix(d, (click, 1.0, 0), (crack, 1.5, 0), (snap, 0.75, 0), (punch, 0.7, 0.001),
            (bolt, 0.14, 0.031), (tail, 0.16, 0.004))
    save(f"wing_gun_{seed}", crisp(drive(x, 1.7), 1.1), -1.5)


def wing_gun_tail():
    rng = np.random.default_rng(50)
    d = 1.1
    roll = filt(noise(rng, d), "bandpass", [140, 1500]) * env(d, 0.24, 0.006)
    air = filt(noise(rng, d), "bandpass", [1500, 6000]) * env(d, 0.09, 0.003)
    clack = modes(0.12, [1430, 2210, 3790], [0.018, 0.012, 0.008], [1, .7, .5])
    save("wing_gun_tail", mix(d, (roll, 1, 0), (air, 0.35, 0), (clack, 0.35, 0.075)), -7.0, 0.2)


def plasma_charge():
    """Riser matched to WeaponStats.charge_time (0.9 s), ending at the pitch of the hold loop."""
    rng = np.random.default_rng(60)
    d = 0.9
    t = t_(d)
    k = t / d
    f = 110 * (660 / 110) ** (k ** 1.15)
    ph = 2 * np.pi * np.cumsum(f) / SR
    fm = np.sin(ph + (0.4 + 2.2 * k) * np.sin(2.005 * ph))
    sub = np.sin(ph * 0.5)
    whine = np.sin(ph * 4.01) * k ** 3
    crackle = filt(noise(rng, d), "highpass", 3500) * (rng.random(len(t)) < 0.004 + 0.02 * k)
    crackle = filt(crackle, "lowpass", 12000)
    air = filt(noise(rng, d), "bandpass", [2000, 9000]) * k ** 2
    x = (fm * 0.6 + sub * 0.4 + whine * 0.16 + air * 0.07) * (0.12 + 0.88 * k ** 1.4) + crackle * 1.1 * k
    clunk = filt(noise(rng, 0.05), "bandpass", [300, 3000]) * env(0.05, 0.008)
    save("plasma_charge", mix(d, (x, 1, 0), (clunk, 0.7, 0)), -6.0, 0.012)


def plasma_hold():
    """Seamless 1 s loop: every partial has a whole number of cycles per second."""
    rng = np.random.default_rng(61)
    t = t_(1.0)
    ph = 2 * np.pi * 660 * t
    wob = 1 + 0.22 * np.sin(2 * np.pi * 13 * t) + 0.12 * np.sin(2 * np.pi * 29 * t)
    x = np.sin(ph + 2.6 * np.sin(2 * ph)) * 0.6 * wob + np.sin(ph / 2) * 0.4 + np.sin(4 * ph) * 0.14
    spectrum = np.fft.rfft(noise(rng, 1.0))
    f = np.fft.rfftfreq(SR, 1 / SR)
    spectrum *= (f > 2500) & (f < 9000)
    x += np.fft.irfft(spectrum) * 0.14
    n = x / np.max(np.abs(x)) * 10 ** (-9 / 20)
    with wave.open(str(OUT / "plasma_hold.wav"), "wb") as w:
        w.setnchannels(1), w.setsampwidth(2), w.setframerate(SR)
        w.writeframes((n * 32767).astype("<i2").tobytes())


def plasma_fire(seed):
    rng = np.random.default_rng(70 + seed)
    p = rng.uniform(0.97, 1.03)
    d = 1.9
    click = filt(noise(rng, 0.02), "highpass", 3500) * env(0.02, 0.003, 0.0001)
    m = sweep(0.5, 5200 * p, 180, 0.05)
    zap = np.sin(2 * np.pi * np.cumsum(90 + 2400 * p * np.exp(-t_(0.5) / 0.045)) / SR + 3.2 * m * env(0.5, 0.09)) * env(0.5, 0.11)
    blast = filt(noise(rng, 0.4), "bandpass", [350, 6500]) * env(0.4, 0.05, 0.0004)
    thump = sweep(0.9, 190 * p, 34, 0.055) * env(0.9, 0.24, 0.001)
    sizzle = filt(noise(rng, d), "bandpass", [3000, 11000]) * env(d, 0.3, 0.02)
    sizzle *= 0.4 + 0.6 * np.abs(filt(noise(rng, d), "lowpass", 38) * 14).clip(0, 1)
    tail = filt(noise(rng, d), "lowpass", 520) * env(d, 0.42, 0.02)
    x = mix(d, (click, 1.0, 0), (zap, 1.2, 0), (blast, 1.5, 0), (thump, 0.8, 0.004), (sizzle, 0.24, 0.03), (tail, 0.4, 0.02))
    save(f"plasma_fire_{seed}", space(crisp(drive(x, 1.7), 1.0), rng, 0.28, 0.16), -0.5, 0.3)


def impact_metal(seed):
    rng = np.random.default_rng(80 + seed)
    d = 0.5
    base = rng.uniform(620, 980)
    ratios = np.array([1.0, 1.59, 2.31, 3.17, 4.43, 5.9]) * rng.uniform(0.98, 1.02, 6)
    ring = modes(d, base * ratios, [0.09, 0.07, 0.05, 0.035, 0.022, 0.014], [1, .8, .7, .5, .4, .3])
    hit = filt(noise(rng, 0.05), "bandpass", [1500, 9000]) * env(0.05, 0.006, 0.0001)
    thud = sweep(0.12, 260, 95, 0.015) * env(0.12, 0.028)
    save(f"impact_metal_{seed}", drive(mix(d, (hit, 1.4, 0), (ring, 0.32, 0), (thud, 0.5, 0)), 1.6), -2.0, 0.1)


def impact_rock(seed):
    rng = np.random.default_rng(90 + seed)
    d = 0.6
    hit = filt(noise(rng, 0.08), "bandpass", [500, 4500]) * env(0.08, 0.013, 0.0002)
    thud = sweep(0.2, 180, 58, 0.02) * env(0.2, 0.045)
    layers = [(hit, 1.6, 0), (thud, 0.7, 0)]
    for _ in range(9):  # falling grit
        grain = filt(noise(rng, 0.02), "bandpass", [1200, 7000]) * env(0.02, rng.uniform(0.002, 0.005))
        layers.append((grain, rng.uniform(0.08, 0.3), 0.03 + rng.exponential(0.09)))
    layers = [l for l in layers if l[2] < d - 0.03]
    save(f"impact_rock_{seed}", crisp(drive(mix(d, *layers), 1.5), 0.6), -2.0, 0.1)


def plasma_impact():
    rng = np.random.default_rng(100)
    d = 1.5
    crack = filt(noise(rng, 0.15), "bandpass", [600, 9000]) * env(0.15, 0.022, 0.0002)
    boom = sweep(0.9, 150, 32, 0.06) * env(0.9, 0.24)
    zap = np.sin(2 * np.pi * np.cumsum(140 + 1500 * np.exp(-t_(0.6) / 0.07)) / SR + 2 * sweep(0.6, 900, 210, 0.1)) * env(0.6, 0.12)
    fizz = filt(noise(rng, d), "highpass", 3800) * env(d, 0.28, 0.01)
    x = mix(d, (crack, 1.7, 0), (boom, 0.85, 0), (zap, 0.9, 0), (fizz, 0.22, 0.02))
    save("plasma_impact", space(crisp(drive(x, 1.6), 1.0), rng, 0.3, 0.2), -0.8, 0.3)


def explosion(seed):
    rng = np.random.default_rng(110 + seed)
    d = 2.8
    crack = filt(noise(rng, 0.2), "highpass", 1400) * env(0.2, 0.018, 0.0002)
    body = filt(noise(rng, d), "bandpass", [110, 3200]) * env(d, 0.2, 0.002)
    boom = sweep(1.6, 115, 27, 0.09) * env(1.6, 0.42, 0.001)
    rumble = filt(noise(rng, d), "lowpass", 170, 3) * env(d, 0.75, 0.03)
    layers = [(crack, 1.6, 0), (body, 2.0, 0), (boom, 0.8, 0.002), (rumble, 0.9, 0.02)]
    for _ in range(12):  # hull fragments
        f = rng.uniform(700, 3400)
        ping = modes(0.16, [f, f * 1.71, f * 2.63], [0.03, 0.02, 0.012], [1, .6, .4])
        layers.append((ping, rng.uniform(0.02, 0.07), rng.uniform(0.06, 0.8)))
    save(f"explosion_{seed}", space(crisp(drive(mix(d, *layers), 1.8), 0.9), rng, 0.45, 0.22, 3200), -0.5, 0.6)


def overheat():
    rng = np.random.default_rng(120)
    d = 1.3
    hiss = filt(noise(rng, d), "bandpass", [2600, 9500]) * env(d, 0.36, 0.015)
    clunk = modes(0.2, [310, 520, 1240], [0.04, 0.03, 0.015], [1, .7, .5])
    beep = np.sin(2 * np.pi * 880 * t_(0.09)) * np.minimum(1, np.minimum(t_(0.09), t_(0.09)[::-1]) / 0.004)
    save("overheat", mix(d, (clunk, 0.8, 0), (hiss, 0.3, 0.02), (beep, 0.28, 0.05), (beep, 0.28, 0.19), (beep, 0.28, 0.33)), -5.0, 0.3)


def small_sounds():
    rng = np.random.default_rng(130)
    dry = modes(0.08, [1900, 3300, 5100], [0.007, 0.005, 0.003], [1, .8, .5])
    save("dry_fire", dry + filt(noise(rng, 0.08), "highpass", 2500) * env(0.08, 0.002) * 0.6, -9.0)
    clack = modes(0.09, [780, 1650, 2900], [0.018, 0.011, 0.006], [1, .8, .5])
    up = np.sin(2 * np.pi * 990 * t_(0.12)) * env(0.12, 0.035, 0.002)
    save("plasma_ready", mix(0.3, (clack, 0.9, 0), (clack, 0.7, 0.07), (up, 0.4, 0.09)), -8.0)
    tick = np.sin(2 * np.pi * 2350 * t_(0.05)) * env(0.05, 0.009, 0.0004)
    save("hit_confirm", tick, -10.0, 0.01)
    kill = mix(0.4, (np.sin(2 * np.pi * 1175 * t_(0.12)) * env(0.12, 0.03, 0.001), 1, 0),
               (np.sin(2 * np.pi * 1760 * t_(0.28)) * env(0.28, 0.07, 0.001), 1, 0.075))
    save("kill_confirm", kill, -9.0, 0.05)


if __name__ == "__main__":
    for s in range(1, 7):
        wing_gun(s)
    for s in range(1, 5):
        impact_metal(s)
    for s in range(1, 4):
        impact_rock(s)
    for s in range(1, 3):
        plasma_fire(s)
        explosion(s)
    wing_gun_tail(), plasma_charge(), plasma_hold(), plasma_impact(), overheat(), small_sounds()
    print(f"wrote {len(list(OUT.glob('*.wav')))} sounds to {OUT}")
