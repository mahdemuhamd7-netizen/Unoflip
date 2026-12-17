#!/usr/bin/env python3
"""Synthesizes all FLIPSIDE sound effects from scratch (no samples, no
licensing issues). Output: assets/sounds/*.ogg (via ffmpeg) or .wav.

    python3 tools/make_sfx.py

Each sound is built from simple building blocks: filtered noise (card
friction), short sine/triangle plucks with envelopes (UI tones), pitch
sweeps (flip whoosh) and small arpeggios (wins). Re-run after tweaking.
"""
import os
import shutil
import subprocess
import wave

import numpy as np
from scipy.signal import butter, sosfilt

SR = 44100
OUT = os.path.join(os.path.dirname(__file__), "..", "assets", "sounds")
rng = np.random.default_rng(7)


def t(d):
    return np.arange(int(SR * d)) / SR


def env(n, a=0.005, r=0.1, curve=4.0):
    """Attack + exponential release envelope over n samples."""
    x = np.arange(n) / SR
    e = np.minimum(1.0, x / max(a, 1e-4))
    e *= np.exp(-curve * np.maximum(0, x - a) / max(r, 1e-4))
    return e


def band(sig, lo, hi, order=2):
    sos = butter(order, [lo, hi], btype="band", fs=SR, output="sos")
    return sosfilt(sos, sig)


def hp(sig, f):
    return sosfilt(butter(2, f, btype="high", fs=SR, output="sos"), sig)


def lp(sig, f):
    return sosfilt(butter(2, f, btype="low", fs=SR, output="sos"), sig)


def noise(d):
    return rng.uniform(-1, 1, int(SR * d))


def tone(freq, d, kind="sine", a=0.004, r=0.15, curve=5.0):
    x = t(d)
    ph = 2 * np.pi * np.cumsum(np.broadcast_to(freq, x.shape)) / SR
    if kind == "sine":
        s = np.sin(ph)
    elif kind == "tri":
        s = 2 / np.pi * np.arcsin(np.sin(ph))
    else:  # soft square
        s = np.tanh(3 * np.sin(ph))
    return s * env(len(x), a, r, curve)


def bell(freq, d=0.6, r=0.35):
    """Bright bell: fundamental + inharmonic partials."""
    s = tone(freq, d, r=r) + 0.45 * tone(freq * 2.76, d, r=r * 0.6) + 0.25 * tone(freq * 5.4, d, r=r * 0.35)
    return s / 1.7


def place(total, *parts):
    """Mix (offset_seconds, signal, gain) parts into one buffer."""
    out = np.zeros(int(SR * total))
    for off, sig, g in parts:
        i = int(off * SR)
        n = min(len(sig), len(out) - i)
        if n > 0:
            out[i:i + n] += sig[:n] * g
    return out


def finish(sig, gain_db=-3.0):
    sig = sig - np.mean(sig)
    peak = np.max(np.abs(sig)) or 1.0
    sig = sig / peak * (10 ** (gain_db / 20))
    fade = min(len(sig), int(0.004 * SR))
    sig[-fade:] *= np.linspace(1, 0, fade)
    return sig


def card_slide(d=0.12, lo=1800, hi=7000):
    n = noise(d)
    return band(n, lo, hi) * env(len(n), 0.01, d * 0.5, 3.0)


def card_tap(freq=180):
    thump = tone(freq, 0.08, r=0.03, curve=6)
    click = hp(noise(0.02), 3000) * env(int(0.02 * SR), 0.0005, 0.006)
    return place(0.08, (0, thump, 0.8), (0, click, 0.5))


def arp(freqs, step, d, fn=bell):
    total = step * (len(freqs) - 1) + d
    return place(total, *[(i * step, fn(f, d), 1.0) for i, f in enumerate(freqs)])


def note(n):
    """MIDI note -> Hz."""
    return 440.0 * 2 ** ((n - 69) / 12)


SOUNDS = {}


def sfx(name):
    def deco(fn):
        SOUNDS[name] = fn
        return fn
    return deco


@sfx("play")
def _():
    return finish(place(0.2, (0, card_slide(0.09, 2500, 8000), 0.6), (0.06, card_tap(170), 1.0)))


@sfx("draw")
def _():
    return finish(card_slide(0.16, 1500, 6000) * np.linspace(0.6, 1, int(0.16 * SR)), -6)


@sfx("deal")
def _():
    return finish(place(0.1, (0, card_slide(0.05, 3000, 9000), 0.7), (0.035, card_tap(220), 0.6)), -8)


@sfx("shuffle")
def _():
    parts = []
    for i in range(14):
        off = i * 0.028 + rng.uniform(0, 0.01)
        parts.append((off, card_tap(200 + rng.uniform(-40, 40)), 0.5))
        parts.append((off, band(noise(0.03), 2000, 8000) * env(int(0.03 * SR), 0.001, 0.01), 0.4))
    parts.append((0.42, card_tap(150), 1.2))
    return finish(place(0.55, *parts), -4)


@sfx("flip")
def _():
    d = 0.9
    x = t(d)
    # Rising filtered whoosh
    n = noise(d)
    sweep = np.zeros_like(n)
    for i, (lo, hi) in enumerate([(300, 900), (700, 2000), (1500, 5000), (3000, 9000)]):
        seg = band(n, lo, hi)
        w = np.clip(1 - np.abs(x / d * 4 - i - 0.5), 0, 1)
        sweep += seg * w
    whoosh = sweep * env(len(n), 0.25, 0.5, 2.0)
    # Pitch glide + shimmer bells at the turn-over moment
    glide_f = 220 * 2 ** (x * 2.2)
    glide = tone(glide_f, d, "tri", a=0.05, r=0.6, curve=2.5) * 0.35
    shimmer = arp([note(84), note(88), note(91), note(96)], 0.05, 0.5)
    return finish(place(1.3, (0, whoosh, 1.0), (0, glide, 1.0), (0.5, shimmer, 0.5)), -2)


@sfx("skip")
def _():
    a = tone(note(64), 0.12, "square", r=0.05) * 0.5
    b = tone(note(57), 0.18, "square", r=0.08) * 0.5
    return finish(place(0.32, (0, a, 1), (0.11, b, 1)), -6)


@sfx("reverse")
def _():
    up = tone(330 * 2 ** (t(0.18) * 5), 0.18, "tri", r=0.12)
    down = tone(660 * 2 ** (-t(0.18) * 5), 0.18, "tri", r=0.12)
    return finish(place(0.4, (0, up, 1), (0.17, down, 1)), -5)


@sfx("penalty")
def _():
    ns = [note(60), note(55), note(51)]
    return finish(arp(ns, 0.09, 0.25, lambda f, d: tone(f, d, "square", r=0.12) * 0.6), -5)


@sfx("wild")
def _():
    ns = [note(n) for n in (72, 76, 79, 84, 88)]
    sparkle = arp(ns, 0.045, 0.35)
    return finish(place(0.6, (0, card_slide(0.08), 0.4), (0.02, sparkle, 1.0)), -4)


@sfx("color")
def _():
    return finish(place(0.6, (0, bell(note(79), 0.5), 1), (0.07, bell(note(86), 0.5), 0.7)), -5)


@sfx("last_card")
def _():
    ns = [note(76), note(83), note(76), note(83)]
    alarm = arp(ns, 0.09, 0.18, lambda f, d: tone(f, d, "square", r=0.1) * 0.5)
    return finish(place(0.6, (0, alarm, 1), (0.36, bell(note(88), 0.3), 0.8)), -3)


@sfx("caught")
def _():
    x = t(0.45)
    buzz = np.tanh(4 * np.sin(2 * np.pi * 110 * x)) * env(len(x), 0.01, 0.3, 3)
    buzz += 0.5 * np.tanh(4 * np.sin(2 * np.pi * 116 * x)) * env(len(x), 0.01, 0.3, 3)
    return finish(lp(buzz, 2500), -6)


@sfx("your_turn")
def _():
    return finish(place(0.5, (0, bell(note(81), 0.45), 1), (0.1, bell(note(88), 0.4), 0.6)), -8)


@sfx("round_over")
def _():
    ns = [note(n) for n in (67, 72, 76)]
    return finish(arp(ns, 0.12, 0.6), -5)


@sfx("win")
def _():
    lead = [note(n) for n in (72, 76, 79, 84)]
    a = arp(lead, 0.12, 0.5)
    chord = sum(tone(note(n), 1.2, "tri", a=0.02, r=0.8, curve=2) for n in (72, 76, 79, 84)) * 0.25
    sparkle = arp([note(n) for n in (96, 100, 103, 108)], 0.06, 0.4)
    return finish(place(2.0, (0, a, 1), (0.48, chord, 1), (0.55, sparkle, 0.4)), -2)


@sfx("lose")
def _():
    ns = [note(n) for n in (67, 63, 60, 55)]
    return finish(arp(ns, 0.2, 0.5, lambda f, d: tone(f, d, "tri", r=0.35, curve=3)), -5)


@sfx("click")
def _():
    return finish(place(0.06, (0, tone(1400, 0.04, r=0.015, curve=6), 0.6), (0, hp(noise(0.01), 4000) * env(int(0.01 * SR), 0.0005, 0.003), 0.4)), -10)


@sfx("error")
def _():
    return finish(place(0.3, (0, tone(180, 0.12, "square", r=0.06), 1), (0.12, tone(150, 0.16, "square", r=0.08), 1)), -9)


@sfx("chat")
def _():
    x = t(0.12)
    pop = np.sin(2 * np.pi * (500 + 1200 * x / 0.12) * x) * env(len(x), 0.002, 0.04, 5)
    return finish(pop, -8)


@sfx("join")
def _():
    return finish(arp([note(76), note(83)], 0.08, 0.35), -7)


@sfx("leave")
def _():
    return finish(arp([note(83), note(76)], 0.08, 0.35), -9)


def write_wav(path, sig):
    data = (np.clip(sig, -1, 1) * 32767).astype("<i2")
    with wave.open(path, "wb") as w:
        w.setnchannels(1)
        w.setsampwidth(2)
        w.setframerate(SR)
        w.writeframes(data.tobytes())


def main():
    os.makedirs(OUT, exist_ok=True)
    use_ogg = shutil.which("ffmpeg") is not None
    for name, fn in SOUNDS.items():
        sig = fn()
        wav = os.path.join(OUT, name + ".wav")
        write_wav(wav, sig)
        if use_ogg:
            ogg = os.path.join(OUT, name + ".ogg")
            subprocess.run(["ffmpeg", "-y", "-loglevel", "error", "-i", wav, "-c:a", "libvorbis", "-q:a", "5", ogg], check=True)
            os.remove(wav)
        print(f"{name:12s} {len(sig) / SR:.2f}s")


if __name__ == "__main__":
    main()
