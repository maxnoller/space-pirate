# /// script
# dependencies = ["numpy", "scipy"]
# ///
"""Synthesises the interface sounds, the menu music and the idle engine hum (no samples, so no licences).

Run from the repo root:  uv run art/audio/make_ui_sfx.py
Writes 16-bit WAVs to game/assets/audio/ui/. Deterministic (fixed seeds).

The interface sounds are small mechanical things: a relay, a detent, a switch. They are short and
quiet on purpose, because they are heard hundreds of times.
"""
import pathlib
import wave

import numpy as np
from scipy.signal import butter, sosfilt, sosfiltfilt

SR = 48000
OUT = pathlib.Path(__file__).resolve().parents[2] / "game/assets/audio/ui"


def t_(dur, sr=SR):
    return np.arange(int(sr * dur)) / sr


def filt(x, kind, freq, sr=SR, order=2):
    return sosfilt(butter(order, freq, kind, fs=sr, output="sos"), x)


def modes(dur, freqs, decays, gains):
    t = t_(dur)
    return sum(g * np.sin(2 * np.pi * f * t) * np.exp(-t / d) for f, d, g in zip(freqs, decays, gains))


def knock(rng, dur, low, high, decay):
    n = rng.standard_normal(int(SR * dur)) * np.exp(-t_(dur) / decay)
    return filt(n, "bandpass", [low, high])


def place(dur, *layers):
    out = np.zeros(int(SR * dur))
    for sig, gain, start in layers:
        i = int(start * SR)
        n = min(len(sig), len(out) - i)
        out[i:i + n] += sig[:n] * gain
    return out


def save(name, x, peak_db, sr=SR, fade=0.01):
    x = np.atleast_2d(x)  # channels x samples
    if fade:
        n = int(fade * sr)
        x[:, -n:] *= np.linspace(1, 0, n) ** 2
    x = x / np.max(np.abs(x)) * 10 ** (peak_db / 20)
    OUT.mkdir(parents=True, exist_ok=True)
    with wave.open(str(OUT / f"{name}.wav"), "wb") as f:
        f.setnchannels(x.shape[0])
        f.setsampwidth(2)
        f.setframerate(sr)
        f.writeframes((x.T * 32767).astype("<i2").tobytes())


def hover():
    """A detent: barely more than a touch."""
    rng = np.random.default_rng(1)
    x = place(0.05, (knock(rng, 0.02, 1800, 6500, 0.0016), 0.8, 0), (modes(0.05, [1850, 3120], [0.006, 0.004], [1, .4]), 0.35, 0))
    save("hover", x, -12)


def tick():
    """One notch of a rotary switch."""
    rng = np.random.default_rng(2)
    x = place(0.06, (knock(rng, 0.02, 1200, 5200, 0.0022), 1.0, 0), (modes(0.06, [980, 2210], [0.009, 0.005], [1, .5]), 0.4, 0.0005))
    save("tick", x, -8)


def click():
    """A push button: down and, a moment later, the smaller sound of its spring."""
    rng = np.random.default_rng(3)
    x = place(0.14, (knock(rng, 0.03, 500, 4200, 0.004), 1.0, 0), (modes(0.1, [310, 760, 1540], [0.018, 0.012, 0.007], [1, .6, .35]), 0.7, 0.0005),
              (knock(rng, 0.02, 1700, 6000, 0.002), 0.35, 0.042))
    save("click", x, -5)


def back():
    """The same button let go: lower and softer."""
    rng = np.random.default_rng(4)
    x = place(0.16, (knock(rng, 0.03, 350, 2600, 0.005), 0.9, 0), (modes(0.14, [232, 540, 1080], [0.026, 0.015, 0.008], [1, .5, .25]), 0.8, 0.001))
    save("back", x, -6)


def confirm():
    """Relay, then two calm tones a fifth apart."""
    rng = np.random.default_rng(5)
    tone = lambda f: modes(0.5, [f, f * 2.0, f * 3.01], [0.13, 0.07, 0.035], [1, .22, .08]) * np.minimum(t_(0.5) / 0.004, 1)
    x = place(0.62, (knock(rng, 0.03, 700, 4500, 0.003), 0.6, 0), (tone(587.3), 0.55, 0.012), (tone(880.0), 0.5, 0.095))
    save("confirm", x, -7, fade=0.08)


def error():
    """Two dull knocks on a closed door."""
    rng = np.random.default_rng(6)
    hit = place(0.16, (modes(0.16, [174, 263, 410], [0.040, 0.026, 0.014], [1, .6, .3]), 1.0, 0), (knock(rng, 0.03, 250, 1500, 0.005), 0.5, 0))
    save("error", place(0.34, (hit, 1.0, 0), (hit, 0.8, 0.115)), -5)


def wrap_noise(rng, n, sr, low, high):
    """Band-limited noise that loops without a seam: filtered in the frequency domain."""
    spec = np.fft.rfft(rng.standard_normal(n))
    f = np.fft.rfftfreq(n, 1 / sr)
    shape = 1 / np.sqrt(1 + (low / np.maximum(f, 1e-3)) ** 6) / np.sqrt(1 + (f / high) ** 4)
    x = np.fft.irfft(spec * shape, n)
    return x / np.max(np.abs(x))


def engine_idle():
    """Four seconds of a turbine at rest. Every partial completes whole cycles, so it loops cleanly."""
    sr, dur = 24000, 4.0
    rng = np.random.default_rng(7)
    t = t_(dur, sr)
    whole = lambda f: round(f * dur) / dur
    x = np.zeros(len(t))
    for f, g in [(41, 1.0), (82.25, .7), (123.5, .35), (164.75, .22), (247, .12), (618, .035), (927.5, .02)]:
        wobble = 1 + 0.12 * np.sin(2 * np.pi * whole(0.5 + (f % 3) * 0.25) * t + f)
        x += g * wobble * np.sin(2 * np.pi * whole(f) * t + f)
    x = x / np.max(np.abs(x)) + 0.55 * wrap_noise(rng, len(t), sr, 60, 700) + 0.05 * wrap_noise(rng, len(t), sr, 1500, 5000)
    save("engine_idle", x, -4, sr, fade=0)


def menu_music():
    """A slow, open pad over four chords; single high notes drift through. 40 s, seamless loop."""
    sr, bar, bars = 22050, 10.0, 4
    n = int(sr * bar * bars)
    rng = np.random.default_rng(8)
    chords = [[73.42, 146.83, 220.00, 329.63, 440.00],   # D: 1 5 9, no third, stays open
              [58.27, 116.54, 220.00, 293.66, 440.00],   # Bb maj7
              [87.31, 174.61, 220.00, 261.63, 392.00],   # F 9
              [65.41, 130.81, 196.00, 293.66, 329.63]]   # C 9
    out = np.zeros((2, n))
    t = np.arange(int(sr * bar * 1.7)) / sr
    swell = np.sin(np.clip(t / (bar * 1.7), 0, 1) * np.pi) ** 1.3
    for i, chord in enumerate(chords):
        for j, f in enumerate(chord):
            for ch in range(2):
                voice = np.zeros(len(t))
                for _ in range(3):  # slightly detuned voices make the width
                    df = f * 2 ** (rng.normal(0, 4.5) / 1200)
                    phase = rng.uniform(0, 6.28)
                    drift = 0.6 * np.sin(2 * np.pi * rng.uniform(0.05, 0.13) * t + phase)
                    for h, g in [(1, 1.0), (2, .32), (3, .13), (4, .05)]:
                        voice += g * np.sin(2 * np.pi * df * h * t + phase * h + drift * h * 0.3)
                gain = [0.55, 0.5, 0.36, 0.26, 0.14][j] * rng.uniform(0.85, 1.1)
                start = int(sr * bar * i)
                idx = (start + np.arange(len(t))) % n  # tails wrap around the loop point
                np.add.at(out[ch], idx, voice * swell * gain)
    bell_t = np.arange(int(sr * 5.0)) / sr
    for when, f, pan in [(3.2, 880.0, .3), (11.5, 1174.7, .7), (14.0, 880.0, .55), (22.8, 1046.5, .25), (31.4, 783.99, .65), (34.1, 1174.7, .4)]:
        bell = (np.sin(2 * np.pi * f * bell_t) + 0.25 * np.sin(2 * np.pi * f * 2.003 * bell_t)) * np.exp(-bell_t / 1.3) * np.minimum(bell_t / 0.03, 1)
        for repeat in range(4):  # a long echo that crosses the picture
            side = pan if repeat % 2 == 0 else 1 - pan
            idx = (int(sr * (when + repeat * 0.62)) + np.arange(len(bell))) % n
            np.add.at(out[0], idx, bell * 0.17 * 0.5 ** repeat * np.sqrt(1 - side))
            np.add.at(out[1], idx, bell * 0.17 * 0.5 ** repeat * np.sqrt(side))
    for ch in range(2):
        out[ch] += 0.25 * wrap_noise(rng, n, sr, 200, 900) * (0.6 + 0.4 * np.sin(2 * np.pi * np.arange(n) / n * 2))
        doubled = np.concatenate([out[ch], out[ch], out[ch]])
        out[ch] = sosfiltfilt(butter(2, 3200, "lowpass", fs=sr, output="sos"), doubled)[n:2 * n]
    save("menu_music", out, -5, sr, fade=0)


if __name__ == "__main__":
    for make in [hover, tick, click, back, confirm, error, engine_idle, menu_music]:
        make()
    for path in sorted(OUT.glob("*.wav")):
        print(f"{path.name:20} {path.stat().st_size / 1024:8.0f} KB")
