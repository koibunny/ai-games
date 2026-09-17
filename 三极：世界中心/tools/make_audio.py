# -*- coding: utf-8 -*-
"""Synthesize the RTS sound set deterministically into assets/audio/.

All clips are 22050 Hz 16-bit mono, generated from sine sweeps, shaped
noise and simple envelopes so the repo carries no third-party audio.
"""
import math
import os
import random
import struct
import wave

RATE = 22050
OUT = os.path.join(os.path.dirname(os.path.dirname(os.path.abspath(__file__))), "assets", "audio")


def envelope(t, attack=0.008, release=0.25):
    if t < attack:
        return t / attack
    return math.exp(-(t - attack) / release)


def tone(freq, seconds, attack=0.008, release=None, shape="sine", phase=0.0):
    release = release or seconds * 0.5
    out = []
    n = int(RATE * seconds)
    for i in range(n):
        t = i / RATE
        p = 2 * math.pi * freq * t + phase
        v = math.sin(p) if shape == "sine" else (1.0 if math.sin(p) >= 0 else -1.0)
        out.append(v * envelope(t, attack, release))
    return out


def sweep(f0, f1, seconds, release=None, noise=0.0):
    release = release or seconds * 0.5
    out = []
    n = int(RATE * seconds)
    rng = random.Random(7)
    for i in range(n):
        t = i / RATE
        f = f0 + (f1 - f0) * (t / seconds)
        v = math.sin(2 * math.pi * f * t)
        if noise:
            v = v * (1 - noise) + rng.uniform(-1, 1) * noise
        out.append(v * envelope(t, 0.005, release))
    return out


def noise_burst(seconds, release=0.05, tone_hz=0.0, seed=11):
    out = []
    n = int(RATE * seconds)
    rng = random.Random(seed)
    for i in range(n):
        t = i / RATE
        v = rng.uniform(-1, 1)
        if tone_hz:
            v = v * 0.6 + 0.4 * math.sin(2 * math.pi * tone_hz * t)
        out.append(v * envelope(t, 0.002, release))
    return out


def mix(*tracks):
    length = max(len(t) for t in tracks)
    out = [0.0] * length
    for t in tracks:
        for i, v in enumerate(t):
            out[i] += v
    return out


def place(track, offset):
    return [0.0] * int(RATE * offset) + track


def normalize(samples, peak=0.62):
    top = max(1e-6, max(abs(v) for v in samples))
    gain = peak / top
    return [v * gain for v in samples]


def write(name, samples):
    samples = normalize(samples)
    path = os.path.join(OUT, name + ".wav")
    with wave.open(path, "wb") as f:
        f.setnchannels(1)
        f.setsampwidth(2)
        f.setframerate(RATE)
        f.writeframes(b"".join(struct.pack("<h", int(max(-1, min(1, v)) * 32767)) for v in samples))
    print(name + ".wav", len(samples))


os.makedirs(OUT, exist_ok=True)

write("select", tone(1150, 0.05, release=0.02))
write("move", sweep(620, 880, 0.08, release=0.04))
write("attack", sweep(340, 170, 0.10, release=0.05, noise=0.15))
write("build", mix(place(noise_burst(0.05, 0.03, 190, 3), 0.0), place(noise_burst(0.06, 0.035, 150, 5), 0.11)))
write("train", mix(tone(240, 0.14, release=0.08), tone(360, 0.14, release=0.08)))
write("cash", mix(place(tone(880, 0.09, release=0.06), 0.0), place(tone(1320, 0.14, release=0.09), 0.08)))
write("research", mix(place(tone(523, 0.10, release=0.05), 0.0), place(tone(659, 0.10, release=0.05), 0.09), place(tone(784, 0.16, release=0.09), 0.18)))
write("develop", mix(place(tone(392, 0.12, release=0.07), 0.0), place(tone(523, 0.12, release=0.07), 0.11), place(tone(659, 0.12, release=0.07), 0.22), place(tone(784, 0.24, release=0.14), 0.33)))
write("combat", noise_burst(0.13, 0.045, 170, 17))
write("warning", mix(place(sweep(660, 520, 0.16, release=0.06), 0.0), place(sweep(660, 520, 0.16, release=0.06), 0.22)))
write("victory", mix(place(tone(523, 0.16, release=0.08), 0.0), place(tone(659, 0.16, release=0.08), 0.14), place(tone(784, 0.16, release=0.08), 0.28), place(tone(1047, 0.42, release=0.25), 0.42)))
write("defeat", mix(place(tone(392, 0.22, release=0.12), 0.0), place(tone(311, 0.22, release=0.12), 0.20), place(tone(262, 0.40, release=0.22), 0.40)))
write("error", tone(150, 0.13, release=0.05, shape="square"))
