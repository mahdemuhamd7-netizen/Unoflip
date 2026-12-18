#!/usr/bin/env python3
"""Composes FLIPSIDE's background music from scratch (no samples, no
licensing issues): three seamless loops written as notes and synthesized.

  menu.ogg   upbeat, major key, 112 bpm
  light.ogg  relaxed groove for the light side, 100 bpm
  dark.ogg   same tempo, length and harmony rhythm as light.ogg but in a
             minor key with darker synths, so the game can crossfade between
             them at the same playback position when the deck flips.

    python3 tools/make_music.py
"""
import os
import subprocess
import wave

import numpy as np
from scipy.signal import butter, sosfilt

SR = 44100
OUT = os.path.join(os.path.dirname(__file__), "..", "assets", "music")
rng = np.random.default_rng(11)


def midi(n):
    return 440.0 * 2 ** ((n - 69) / 12)


def lp(x, f, order=2):
    return sosfilt(butter(order, f, btype="low", fs=SR, output="sos"), x)


def hp(x, f, order=2):
    return sosfilt(butter(order, f, btype="high", fs=SR, output="sos"), x)


def env_adsr(n, a, d, s, r):
    t = np.arange(n) / SR
    total = n / SR
    e = np.where(t < a, t / max(a, 1e-4), 1.0)
    e = np.where((t >= a) & (t < a + d), 1.0 - (1.0 - s) * (t - a) / max(d, 1e-4), e)
    e = np.where(t >= a + d, s, e)
    rel = np.clip((total - t) / max(r, 1e-4), 0, 1)
    return e * rel


class Track:
    def __init__(self, bpm, bars, beats_per_bar=4):
        self.bpm = bpm
        self.beat = 60.0 / bpm
        self.length = int(round(bars * beats_per_bar * self.beat * SR))
        self.buf = np.zeros(self.length)

    def add(self, start_beats, sig, gain=1.0):
        """Adds a signal; anything past the loop end wraps to the start so
        the loop is seamless."""
        i = int(round(start_beats * self.beat * SR)) % self.length
        n = len(sig)
        end = i + n
        if end <= self.length:
            self.buf[i:end] += sig * gain
        else:
            first = self.length - i
            self.buf[i:] += sig[:first] * gain
            rest = sig[first:]
            while len(rest) > 0:
                k = min(len(rest), self.length)
                self.buf[:k] += rest[:k] * gain
                rest = rest[k:]


# --- instruments ----------------------------------------------------------

def saw(freq, dur, detune=0.0):
    t = np.arange(int(dur * SR)) / SR
    out = np.zeros_like(t)
    for d in (-detune, 0.0, detune):
        f = freq * (1 + d)
        ph = (t * f + rng.random()) % 1.0
        out += 2 * ph - 1
    return out / 3


def pad(notes, dur, bright=1800, dark=False):
    sig = sum(saw(midi(n), dur, 0.004) for n in notes) / len(notes)
    sig = lp(sig, bright if not dark else bright * 0.6, 2)
    # slow tremolo for movement
    t = np.arange(len(sig)) / SR
    sig *= 0.85 + 0.15 * np.sin(2 * np.pi * 0.25 * t)
    return sig * env_adsr(len(sig), 0.35, 0.3, 0.75, 0.5)


def pluck(n, dur=0.35, bright=4500):
    t = np.arange(int(dur * SR)) / SR
    f = midi(n)
    sig = 0.6 * np.sin(2 * np.pi * f * t) + 0.3 * np.sin(4 * np.pi * f * t) + 0.12 * np.sin(6 * np.pi * f * t)
    sig = lp(sig, bright)
    return sig * np.exp(-t * 9) * np.minimum(1, t / 0.003)


def bell(n, dur=0.9):
    t = np.arange(int(dur * SR)) / SR
    f = midi(n)
    sig = np.sin(2 * np.pi * f * t) + 0.5 * np.sin(2 * np.pi * f * 2.76 * t) * np.exp(-t * 6) + 0.2 * np.sin(2 * np.pi * f * 5.4 * t) * np.exp(-t * 10)
    return sig * np.exp(-t * 4) * np.minimum(1, t / 0.002) * 0.6


def bass(n, dur, dark=False):
    t = np.arange(int(dur * SR)) / SR
    f = midi(n)
    sig = np.sin(2 * np.pi * f * t) + 0.35 * np.tanh(3 * np.sin(2 * np.pi * f * t))
    if dark:
        sig += 0.25 * (2 * ((t * f) % 1.0) - 1)
        sig = lp(sig, 900)
    return sig * env_adsr(len(t), 0.005, 0.1, 0.7, 0.06)


def kick():
    t = np.arange(int(0.35 * SR)) / SR
    f = 50 + 110 * np.exp(-t * 30)
    ph = 2 * np.pi * np.cumsum(f) / SR
    return np.sin(ph) * np.exp(-t * 9)


def snare():
    t = np.arange(int(0.25 * SR)) / SR
    n = hp(rng.uniform(-1, 1, len(t)), 1500) * np.exp(-t * 18)
    body = np.sin(2 * np.pi * 190 * t) * np.exp(-t * 25)
    return 0.7 * n + 0.4 * body


def clap():
    t = np.arange(int(0.2 * SR)) / SR
    n = hp(rng.uniform(-1, 1, len(t)), 1200)
    e = np.exp(-t * 30) + 0.6 * np.exp(-np.maximum(t - 0.012, 0) * 30) * (t > 0.012)
    return n * e * 0.6


def hat(open_=False):
    d = 0.18 if open_ else 0.05
    t = np.arange(int(d * SR)) / SR
    return hp(rng.uniform(-1, 1, len(t)), 7000) * np.exp(-t * (14 if open_ else 70)) * 0.5


def riser(dur):
    t = np.arange(int(dur * SR)) / SR
    n = rng.uniform(-1, 1, len(t))
    return hp(n, 2500) * (t / dur) ** 2 * 0.25


# --- arrangement ----------------------------------------------------------

def drums(tr, bars, style):
    for bar in range(bars):
        b = bar * 4
        if style == "menu":
            for k in (0, 1.5, 2, 3):
                tr.add(b + k, kick(), 0.9 if k in (0, 2) else 0.55)
            tr.add(b + 1, clap(), 0.7)
            tr.add(b + 3, clap(), 0.7)
            for i in range(8):
                tr.add(b + i * 0.5, hat(open_=(i % 4 == 3)), 0.35 if i % 2 else 0.22)
        elif style == "light":
            tr.add(b, kick(), 0.8)
            tr.add(b + 2.5, kick(), 0.5)
            tr.add(b + 1, snare(), 0.45)
            tr.add(b + 3, snare(), 0.45)
            for i in range(8):
                swing = 0.08 if i % 2 else 0.0
                tr.add(b + i * 0.5 + swing, hat(), 0.25 if i % 2 else 0.16)
        else:  # dark: half-time, heavier
            tr.add(b, kick(), 1.0)
            tr.add(b + 0.75, kick(), 0.5)
            tr.add(b + 2, snare(), 0.6)
            tr.add(b + 2, clap(), 0.4)
            for i in range(16):
                tr.add(b + i * 0.25, hat(), 0.12 if i % 2 else 0.2)


def song(style):
    if style == "menu":
        bpm, bars = 112, 16
        # C - G - Am - F
        prog = [(48, [60, 64, 67, 71]), (43, [59, 62, 67, 74]), (45, [60, 64, 69, 72]), (41, [60, 65, 69, 72])]
        arp_pat = [0, 2, 1, 3, 2, 1, 3, 2]
        bright = 2600
        dark = False
    elif style == "light":
        bpm, bars = 100, 16
        # Fmaj7 - Em7 - Dm7 - Cmaj7 (relaxed)
        prog = [(41, [57, 60, 64, 65]), (40, [55, 59, 62, 64]), (38, [53, 57, 60, 62]), (36, [52, 55, 59, 60])]
        arp_pat = [0, 1, 2, 3, 2, 1, 3, 1]
        bright = 2000
        dark = False
    else:
        bpm, bars = 100, 16
        # Same roots, minor and tense: Dm - Bb - Gm - A (harmonic minor)
        prog = [(38, [57, 62, 65, 69]), (34, [58, 62, 65, 70]), (31, [55, 58, 62, 67]), (33, [57, 61, 64, 69])]
        arp_pat = [0, 2, 3, 1, 2, 3, 1, 2]
        bright = 1400
        dark = True

    tr = Track(bpm, bars)
    for bar in range(bars):
        root, chord = prog[bar % 4]
        b = bar * 4
        tr.add(b, pad(chord, 4 * tr.beat + 0.4, bright, dark), 0.22)
        # Bass
        if style == "menu":
            for k, st in ((0, 0), (1.5, 0), (2, 12), (3, 7)):
                tr.add(b + k, bass(root + st, tr.beat * 0.45), 0.42)
        elif style == "light":
            for k, st in ((0, 0), (1.5, 7), (2.5, 12), (3.5, 7)):
                tr.add(b + k, bass(root + st, tr.beat * 0.6), 0.38)
        else:
            for k in range(8):
                tr.add(b + k * 0.5, bass(root, tr.beat * 0.4, dark=True), 0.38 if k % 2 == 0 else 0.25)
        # Arpeggio (eighths), muted in the first 4 bars for an intro feel
        if bar >= 2 or style != "menu":
            for i, idx in enumerate(arp_pat):
                n = chord[idx] + 12
                sig = pluck(n, 0.4, 5200 if not dark else 2600)
                tr.add(b + i * 0.5, sig, 0.12 if bar >= 4 else 0.07)
        # Bell melody every other bar (simple motif from chord tones)
        if bar % 2 == 1 and bar >= 4:
            motif = [chord[3] + 12, chord[2] + 12, chord[1] + 12] if not dark else [chord[0] + 12, chord[3], chord[1] + 12]
            for i, n in enumerate(motif):
                tr.add(b + i * 1.0 + 0.5, bell(n, 1.2), 0.11 if not dark else 0.08)
    drums(tr, bars, style)
    if style == "menu":
        tr.add(14 * 4, riser(2 * 4 * tr.beat), 1.0)

    mix = tr.buf
    # Glue: gentle saturation + master low/high shelving, normalize.
    mix = np.tanh(mix * 1.2) / 1.2
    mix = hp(mix, 30)
    peak = np.max(np.abs(mix)) or 1.0
    mix = mix / peak * 0.8
    # Stereo: slightly delayed, filtered copy for width.
    d = int(0.012 * SR)
    right = np.roll(lp(mix, 6000), d) * 0.96 + mix * 0.04
    return np.stack([mix, right], axis=1)


def write(name, stereo):
    os.makedirs(OUT, exist_ok=True)
    wav = os.path.join(OUT, name + ".wav")
    data = (np.clip(stereo, -1, 1) * 32767).astype("<i2")
    with wave.open(wav, "wb") as w:
        w.setnchannels(2)
        w.setsampwidth(2)
        w.setframerate(SR)
        w.writeframes(data.tobytes())
    ogg = os.path.join(OUT, name + ".ogg")
    subprocess.run(["ffmpeg", "-y", "-loglevel", "error", "-i", wav, "-c:a", "libvorbis", "-q:a", "4", ogg], check=True)
    os.remove(wav)
    print(f"{name}: {len(stereo) / SR:.1f}s, {os.path.getsize(ogg) // 1024} KB")


if __name__ == "__main__":
    for s in ("menu", "light", "dark"):
        write(s, song(s))
