#!/usr/bin/env python3
"""Synthesise RIMRUNNER's sound effects (44.1 kHz, 16-bit, stereo WAV).

Writes assets/sfx_*.wav and a .wav.zip next to each (the Makefile unzips
the .zip when the .wav is missing).  Needs numpy only.
Usage: python3 tools/gen_sounds.py
"""
import os, wave, zipfile
import numpy as np

SR = 44100
OUT = os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "assets")
rng = np.random.default_rng(32)


def t(d):
    return np.arange(int(SR * d)) / SR


def env(n, a=0.005, r=0.1):
    e = np.ones(n)
    na, nr = max(1, int(a * SR)), max(1, int(r * SR))
    e[:na] = np.linspace(0, 1, na)
    e[-nr:] = np.minimum(e[-nr:], np.linspace(1, 0, nr))
    return e


def sq(f, tt):
    return np.sign(np.sin(2 * np.pi * f * tt))


def save(name, x, gain=0.8):
    x = np.asarray(x, dtype=np.float64)
    x = x / max(1e-9, np.max(np.abs(x))) * gain
    pcm = (np.clip(x, -1, 1) * 32767).astype("<i2")
    st = np.repeat(pcm[:, None], 2, axis=1)
    path = os.path.join(OUT, name + ".wav")
    with wave.open(path, "wb") as w:
        w.setnchannels(2); w.setsampwidth(2); w.setframerate(SR)
        w.writeframes(st.tobytes())
    with zipfile.ZipFile(path + ".zip", "w", zipfile.ZIP_DEFLATED) as z:
        z.write(path, os.path.basename(path))
    print(name, len(x) / SR, "s")


os.makedirs(OUT, exist_ok=True)

# Engine: loops, so every component is an integer number of cycles in D.
D = 0.5
tt = t(D)
f0 = 80  # 40 cycles in 0.5 s
x = (np.sin(2*np.pi*f0*tt) + 0.6*sq(f0*2, tt) + 0.35*np.sin(2*np.pi*f0*3*tt)
     + 0.25*np.sin(2*np.pi*f0*5*tt + 1.0))
x *= 1 + 0.15*np.sin(2*np.pi*8*tt)          # 4 cycles of wobble
save("sfx_engine", x, 0.6)

# Boost: rising sweep with a noisy tail.
tt = t(0.6)
f = 300 * np.exp(tt * 2.5)
ph = 2*np.pi*np.cumsum(f)/SR
x = (np.sin(ph) + 0.4*sq(f/2, tt) + 0.3*rng.standard_normal(len(tt))) * env(len(tt), 0.01, 0.25)
save("sfx_boost", x)

# Crash: low thud plus noise burst.
tt = t(0.7)
x = (rng.standard_normal(len(tt)) * np.exp(-tt*7)
     + 1.3*np.sin(2*np.pi*(120*np.exp(-tt*4))*tt*2)) * env(len(tt), 0.001, 0.2)
save("sfx_crash", x)

# Bump: short knock.
tt = t(0.18)
x = (np.sin(2*np.pi*180*np.exp(-tt*10)*tt*2) + 0.5*rng.standard_normal(len(tt))*np.exp(-tt*30)) * env(len(tt), 0.001, 0.08)
save("sfx_bump", x)

# Scrape: filtered noise.
tt = t(0.25)
n = rng.standard_normal(len(tt))
n = np.convolve(n, np.ones(6)/6, mode="same")
save("sfx_scrape", n * env(len(tt), 0.01, 0.1) * (0.7 + 0.3*sq(40, tt)), 0.5)

# Countdown beep and GO.
tt = t(0.2)
save("sfx_beep", sq(440, tt) * env(len(tt), 0.003, 0.05), 0.5)
tt = t(0.5)
save("sfx_go", (sq(880, tt) + 0.5*sq(1320, tt)) * env(len(tt), 0.003, 0.2), 0.5)

# Lap: two-note rise.
tt = t(0.45)
x = np.where(tt < 0.2, sq(660, tt), sq(990, tt)) * env(len(tt), 0.003, 0.15)
save("sfx_lap", x, 0.55)

# Finish: little arpeggio.
notes = [523, 659, 784, 1047, 784, 1047]
parts = []
for i, fr in enumerate(notes):
    tn = t(0.14 if i < 5 else 0.5)
    parts.append((sq(fr, tn) + 0.4*np.sin(2*np.pi*fr*2*tn)) * env(len(tn), 0.003, 0.08))
save("sfx_finish", np.concatenate(parts), 0.55)

# UI.
tt = t(0.06)
save("sfx_blip", sq(1200, tt) * env(len(tt), 0.002, 0.03), 0.4)
tt = t(0.18)
x = np.where(tt < 0.07, sq(800, tt), sq(1200, tt)) * env(len(tt), 0.002, 0.08)
save("sfx_select", x, 0.45)

# Rival engine: a buzzier, higher loop than the player's (integer cycles in D).
D = 0.5
tt = t(D)
f0 = 100  # 50 cycles in 0.5 s
x = sum(np.sin(2*np.pi*f0*k*tt) / k for k in range(1, 8)) + 0.4*np.sin(2*np.pi*150*tt)
x *= 1 + 0.12*np.sin(2*np.pi*10*tt)
save("sfx_rengine", x, 0.5)

def box(n, k):
    return np.convolve(n, np.ones(k) / k, mode="same")

# Roadside fly-by: a short airy whoosh, bright to dull (as it passes).
tt = t(0.32)
nz = rng.standard_normal(len(tt))
bright = nz - box(nz, 6)
dull = box(nz, 60)
mix = np.linspace(1, 0, len(tt))
x = (bright * mix * 0.7 + dull * (1 - mix) * 3.0)
x *= np.sin(np.pi * np.linspace(0, 1, len(tt))) ** 1.6
save("sfx_whoosh", x, 0.55)

# Craft passing craft: whoosh plus a falling doppler tone.
tt = t(0.6)
nz = rng.standard_normal(len(tt))
body = box(nz, 14) * 4.0
f = 1100 - 700 * (tt / 0.6)
tone = np.sin(2*np.pi*np.cumsum(f)/SR) * 0.5 + 0.25 * np.sign(np.sin(2*np.pi*np.cumsum(f*0.5)/SR))
x = (body + tone) * np.sin(np.pi * np.linspace(0, 1, len(tt))) ** 1.3
save("sfx_pass", x, 0.6)
