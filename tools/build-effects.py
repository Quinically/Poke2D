#!/usr/bin/env python3
"""Procedural, original, non-musical battle Foley for Poke2D.

Offline synthesis only (numpy/scipy): layered noise sweeps, filtered
transients, pitch-drop thumps, crackles, resonant inharmonic pings that
decay naturally, AM growl/buzz bodies. No samples, no music/melody.
Output: mono PCM16, 44.1 kHz WAVs in assets/audio/move_<name>.wav.
Run:  python3 tools/build-effects.py
"""
import hashlib
import math
import wave
from pathlib import Path

import numpy as np
from scipy import signal

SR = 44100
ROOT = Path(__file__).resolve().parent.parent
OUT = ROOT / "assets" / "audio"
PEAK_CEIL = 0.89
RMS_TARGET = 0.175  # whole-file RMS (~-15 dBFS); short decays keep punch


# --------------------------------------------------------------- utilities
def rng_for(name):
    seed = int.from_bytes(hashlib.sha256(name.encode()).digest()[:4], "little")
    return np.random.default_rng(seed)


def T(dur):
    return np.arange(int(round(dur * SR))) / SR


def place(dst, sig, start_s, gain=1.0):
    i = int(round(start_s * SR))
    if i >= len(dst):
        return
    j = min(len(dst), i + len(sig))
    dst[i:j] += sig[: j - i] * gain


def fade_edges(x, fade_in=0.004, fade_out=0.03):
    x = x.copy()
    n_in = min(int(fade_in * SR), len(x) // 2)
    if n_in:
        x[:n_in] *= np.linspace(0.0, 1.0, n_in)
    n_out = min(int(fade_out * SR), len(x) // 2)
    if n_out:
        x[-n_out:] *= np.linspace(1.0, 0.0, n_out) ** 1.5
    return x


def env_attack_decay(t, attack=0.005, tau=0.15, sustain=0.0):
    a = 1.0 - np.exp(-t / max(attack, 1e-4))
    return a * (sustain + (1 - sustain) * np.exp(-t / tau))


def butter(kind, cutoff, order=2):
    if kind in ("bandpass", "bandstop") and np.ndim(cutoff) == 0:
        c = float(np.clip(cutoff, 40, SR / 2 - 100))
        cutoff = [c * 0.55, min(c * 1.9, SR / 2 - 50)]
    else:
        cutoff = np.clip(cutoff, 20, SR / 2 - 50)
    return signal.butter(order, cutoff, btype=kind, fs=SR, output="sos")


def filt(x, kind, cutoff, order=2):
    if len(x) < 16:
        return x
    return signal.sosfilt(butter(kind, cutoff, order), x)


def pink(rng, n):
    """FFT-shaped pink-ish noise, finite length."""
    w = rng.standard_normal(n)
    spec = np.fft.rfft(w)
    f = np.maximum(np.fft.rfftfreq(n, 1 / SR), 20.0)
    spec /= np.sqrt(f / 100.0)
    y = np.fft.irfft(spec, n)
    return y / (np.std(y) + 1e-12)


def chirp(freq_fn, n, phase0=0.0):
    f = np.asarray(freq_fn(np.arange(n) / SR), dtype=float)
    phase = phase0 + 2 * np.pi * np.cumsum(f) / SR
    return np.sin(phase), phase


def pitch_sweep(t, f0, f1, curve=1.0):
    u = np.clip(t / max(t[-1], 1e-9), 0, 1) ** curve
    return np.exp(np.log(f0) + (np.log(f1) - np.log(f0)) * u)


def sweep_band_noise(rng, n, freq_fn, amp_fn=None, order=2):
    """White noise through a bandpass whose centre follows freq_fn(t).

    Processed in overlapping chunks so the centre glides with the sweep.
    """
    src = rng.standard_normal(n)
    out = np.zeros(n)
    win_sum = np.zeros(n)
    chunk, hop = 2048, 1024
    win = np.hanning(chunk)
    starts = list(range(0, max(n - chunk + 1, 1), hop)) or [0]
    if starts[-1] != n - chunk and n > chunk:
        starts.append(n - chunk)
    t_all = np.arange(n) / SR
    centres = freq_fn(t_all)
    for s in starts:
        seg = src[s : s + chunk]
        if len(seg) < chunk:
            seg = np.pad(seg, (0, chunk - len(seg)))
        c = float(centres[min(s + chunk // 2, n - 1)])
        lo, hi = c * 0.55, min(c * 1.9, SR / 2 - 100)
        if hi <= lo + 20:
            hi = lo + 100
        filtered = signal.sosfilt(butter("bandpass", [lo, hi], order), seg)
        out[s : s + chunk] += filtered * win
        win_sum[s : s + chunk] += win
    out /= np.maximum(win_sum, 1e-3)
    if amp_fn is not None:
        out *= amp_fn(t_all)
    return out / (np.max(np.abs(out)) + 1e-12)


def thump(dur, f0, f1, tau=0.09, harmonics=(1.0, 0.25, 0.08)):
    n = int(round(dur * SR))
    t = np.arange(n) / SR
    freqs = pitch_sweep(t, f0, f1, curve=1.6)
    phase = 2 * np.pi * np.cumsum(freqs) / SR
    y = np.zeros(n)
    for k, g in enumerate(harmonics, start=1):
        y += g * np.sin(k * phase) * np.exp(-t / (tau / (1 + 0.3 * (k - 1))))
    return y * env_attack_decay(t, 0.002, tau)


def crackle(rng, dur, count, tau_s=0.0012, hp=1500):
    n = int(round(dur * SR))
    y = np.zeros(n)
    for _ in range(count):
        i = rng.integers(0, max(n - 200, 1))
        ln = int(rng.integers(20, 160))
        seg = rng.standard_normal(ln) * np.exp(-np.arange(ln) / (tau_s * SR))
        seg *= rng.uniform(0.5, 1.4) * (1 if rng.random() < 0.7 else -1)
        y[i : i + ln] += seg
    return filt(y, "highpass", hp) if count else y


def pings(rng, n, count_t, freq_lo, freq_hi, tau=0.06, gains=(0.5, 1.0)):
    """Inharmonic resonant decays (metal/ice/sparkle attack), not pitched notes."""
    y = np.zeros(n)
    for st in count_t:
        i = int(st * SR)
        for _ in range(rng.integers(1, 4)):
            f = rng.uniform(freq_lo, freq_hi)
            ln = int(0.25 * SR)
            tt = np.arange(ln) / SR
            seg = np.sin(2 * np.pi * f * tt + rng.uniform(0, 6.28))
            seg *= np.exp(-tt / tau) * rng.uniform(*gains)
            seg *= 1 - np.exp(-tt / 0.0008)
            place(y, seg, st + rng.uniform(-0.004, 0.004))
    return y


def burst_noise(rng, dur, kind="lowpass", cutoff=800, tau=0.05, attack=0.002):
    n = int(round(dur * SR))
    t = np.arange(n) / SR
    y = filt(rng.standard_normal(n), kind, cutoff)
    y *= env_attack_decay(t, attack, tau)
    m = np.max(np.abs(y)) + 1e-12
    return y / m


def normalize(x, rms=RMS_TARGET):
    x = fade_edges(np.asarray(x, dtype=float))
    cur = np.sqrt(np.mean(x ** 2)) + 1e-12
    x *= rms / cur
    peak = np.max(np.abs(x))
    if peak > PEAK_CEIL:  # soft-limit, keep the loud parts loud, then re-measure
        x = PEAK_CEIL * np.tanh(x / PEAK_CEIL)
        cur = np.sqrt(np.mean(x ** 2)) + 1e-12
        x *= min(rms / cur, PEAK_CEIL / (np.max(np.abs(x)) + 1e-12))
    peak = np.max(np.abs(x))
    if peak > 0.92:
        x *= 0.92 / peak
    return fade_edges(x, 0.002, 0.015)


def write_wav(path, x):
    pcm = np.clip(np.round(x * 32767), -32768, 32767).astype("<i2")
    with wave.open(str(path), "wb") as w:
        w.setnchannels(1)
        w.setsampwidth(2)
        w.setframerate(SR)
        w.writeframes(pcm.tobytes())


# --------------------------------------------------------------- effects
def fx_fire(rng, dur):
    n = int(round(dur * SR)); t = T(dur); y = np.zeros(n)
    y += 0.9 * sweep_band_noise(rng, n, lambda tt: 300 * np.exp(2.2 * tt / dur),
                                lambda tt: (1 - np.exp(-tt / 0.03)) * np.exp(-tt / 0.22))
    place(y, thump(0.22, 110, 45, tau=0.07), 0.0, 1.5)
    place(y, crackle(rng, 0.5, 55, hp=2500), 0.02, 0.55)
    place(y, burst_noise(rng, 0.3, "lowpass", 900, tau=0.09), 0.0, 0.35)
    return y


def fx_water(rng, dur):
    n = int(round(dur * SR)); t = T(dur); y = np.zeros(n)
    y += 0.8 * sweep_band_noise(rng, n, lambda tt: 500 + 900 * tt / dur,
                                lambda tt: np.exp(-tt / 0.3))
    # rising bubble chirps with wobble, then a splash tail
    for st, f0, f1 in [(0.02, 300, 900), (0.13, 420, 1200), (0.25, 260, 800)]:
        ln = int(0.16 * SR); tt = np.arange(ln) / SR
        wob = 1 + 0.12 * np.sin(2 * np.pi * 28 * tt)
        s, _ = chirp(lambda u: pitch_sweep(u, f0, f1) * (1 + 0.12 * np.sin(2 * np.pi * 28 * u)), ln)
        place(y, s * env_attack_decay(tt, 0.008, 0.07), st, 0.55)
    place(y, burst_noise(rng, 0.25, "bandpass", 1400, tau=0.08), 0.3, 0.5)
    place(y, crackle(rng, 0.2, 14, hp=1800, tau_s=0.002), 0.32, 0.3)
    place(y, thump(0.18, 160, 70, tau=0.06), 0.0, 0.3)
    return y


def fx_grass(rng, dur):
    n = int(round(dur * SR)); t = T(dur); y = np.zeros(n)
    # leaf whip: fast band sweep down-up + rustle bursts layered on top
    y += 0.9 * sweep_band_noise(rng, n, lambda tt: 2400 - 1600 * np.sin(np.pi * np.clip(tt / dur, 0, 1)),
                                lambda tt: np.sin(np.pi * np.clip(tt / dur, 0, 1)) ** 1.2)
    place(y, crackle(rng, 0.42, 60, hp=3000, tau_s=0.0007), 0.03, 0.5)
    for st in (0.08, 0.22, 0.34):
        place(y, burst_noise(rng, 0.12, "highpass", 3500, tau=0.04), st, 0.35)
    s, _ = chirp(lambda u: pitch_sweep(u, 900, 300, 1.4), int(0.2 * SR))
    place(y, s * env_attack_decay(np.arange(len(s)) / SR, 0.005, 0.08), 0.1, 0.18)
    return y


def fx_electric(rng, dur):
    n = int(round(dur * SR)); t = T(dur); y = np.zeros(n)
    s, ph = chirp(lambda u: pitch_sweep(u, 3200, 220, 1.2), n)
    y += 0.55 * s * np.exp(-t / 0.25)
    # mains-like buzz body under the zap, clipped harmonics
    buzz = np.sign(np.sin(2 * np.pi * 110 * t)) * np.sin(np.pi * np.clip(t / dur, 0, 1))
    y += 0.22 * filt(buzz, "bandpass", [300, 4000])
    place(y, crackle(rng, 0.45, 70, hp=2800, tau_s=0.0006), 0.0, 0.85)
    place(y, burst_noise(rng, 0.12, "highpass", 3000, tau=0.03), 0.0, 0.5)
    return y


def fx_ice(rng, dur):
    n = int(round(dur * SR)); t = T(dur); y = np.zeros(n)
    y += 0.7 * sweep_band_noise(rng, n, lambda tt: 1800 + 1400 * tt / dur,
                                lambda tt: np.exp(-tt / 0.35))
    y += pings(rng, n, [0.02, 0.09, 0.17, 0.28, 0.38], 2200, 5200, tau=0.05, gains=(0.3, 0.8))
    place(y, crackle(rng, 0.35, 40, hp=4000, tau_s=0.0005), 0.02, 0.6)
    place(y, thump(0.16, 240, 90, tau=0.05, harmonics=(1.0, 0.4, 0.15)), 0.0, 0.45)
    return y


def fx_psychic(rng, dur):
    n = int(round(dur * SR)); t = T(dur); y = np.zeros(n)
    # swelling inharmonic partials gliding up, tremolo shimmer — no melody
    base = pitch_sweep(t, 180, 520, 0.8)
    for mult, g in [(1.0, 0.5), (2.76, 0.3), (5.4, 0.18), (8.9, 0.1)]:
        ph = 2 * np.pi * np.cumsum(base * mult) / SR + rng.uniform(0, 6.28)
        trem = 0.75 + 0.25 * np.sin(2 * np.pi * (6 + mult) * t)
        sway = (1 - np.exp(-t / 0.12)) * np.exp(-((t - dur * 0.55) / 0.3) ** 2 / 2 + 0.4)
        y += g * np.sin(ph) * trem * sway
    y += 0.6 * sweep_band_noise(rng, n, lambda tt: 700 + 2600 * (tt / dur) ** 1.5,
                                lambda tt: (1 - np.exp(-tt / 0.15)) * np.exp(-tt / 0.3))
    y += pings(rng, n, [0.18, 0.3, 0.42], 2800, 5000, tau=0.09, gains=(0.15, 0.35))
    return y


def fx_ground(rng, dur):
    n = int(round(dur * SR)); t = T(dur); y = np.zeros(n)
    place(y, thump(0.4, 95, 32, tau=0.16, harmonics=(1.0, 0.35, 0.1)), 0.0, 1.0)
    place(y, burst_noise(rng, 0.3, "lowpass", 500, tau=0.12), 0.01, 0.8)
    place(y, crackle(rng, 0.45, 30, hp=300, tau_s=0.003), 0.03, 0.7)
    # rolling rumble after the hit
    rum = pink(rng, n) * filt(np.ones(n), "lowpass", 180)
    y += 0.5 * rum * (1 - np.exp(-t / 0.02)) * np.exp(-t / 0.3) * 8
    return y


def fx_wind(rng, dur):
    n = int(round(dur * SR)); t = T(dur); y = np.zeros(n)
    arc = np.sin(np.pi * np.clip(t / dur, 0, 1))
    y += 1.0 * sweep_band_noise(rng, n, lambda tt: 350 + 1800 * np.sin(np.pi * np.clip(tt / dur, 0, 1)),
                                lambda tt: np.sin(np.pi * np.clip(tt / dur, 0, 1)) ** 1.5)
    s, _ = chirp(lambda u: 600 + 1400 * np.sin(np.pi * np.clip(u / dur, 0, 1)), n)
    y += 0.22 * s * arc ** 2
    y += 0.35 * pink(rng, n) * arc * 0.3
    return y


def fx_poison(rng, dur):
    n = int(round(dur * SR)); t = T(dur); y = np.zeros(n)
    # gurgling FM body
    f = 150 + 55 * np.sin(2 * np.pi * 7 * t) + 30 * np.sin(2 * np.pi * 13 * t)
    ph = 2 * np.pi * np.cumsum(f) / SR
    gurgle = np.sin(ph + 1.8 * np.sin(2 * np.pi * 9 * t))
    y += 0.55 * gurgle * (1 - np.exp(-t / 0.02)) * np.exp(-t / 0.35)
    for st in (0.05, 0.16, 0.29, 0.4):
        ln = int(0.1 * SR)
        s, _ = chirp(lambda u: pitch_sweep(u, rng.uniform(500, 900), rng.uniform(150, 300), 1.0), ln)
        place(y, s * env_attack_decay(np.arange(ln) / SR, 0.004, 0.04), st, 0.4)
    y += 0.5 * sweep_band_noise(rng, n, lambda tt: 900 + 2200 * tt / dur,
                                lambda tt: (1 - np.exp(-tt / 0.06)) * np.exp(-tt / 0.25))
    place(y, crackle(rng, 0.3, 18, hp=2000, tau_s=0.0015), 0.1, 0.35)
    return y


def fx_dark(rng, dur):
    n = int(round(dur * SR)); t = T(dur); y = np.zeros(n)
    # descending raspy vortex: saw-ish harmonics + AM, pitch falls away
    f = pitch_sweep(t, 220, 55, 1.1)
    ph = 2 * np.pi * np.cumsum(f) / SR
    saw = np.zeros(n)
    for k in range(1, 11):
        saw += np.sin(k * ph) / k
    am = 0.55 + 0.45 * np.sin(2 * np.pi * 18 * t) * np.sin(2 * np.pi * 3 * t)
    y += 0.6 * filt(saw * am, "lowpass", 1400) * (1 - np.exp(-t / 0.03)) * np.exp(-t / 0.4)
    y += 0.8 * sweep_band_noise(rng, n, lambda tt: 2600 * np.exp(-2.4 * tt / dur),
                                lambda tt: (1 - np.exp(-tt / 0.02)) * np.exp(-tt / 0.28))
    place(y, thump(0.3, 140, 40, tau=0.1), 0.0, 0.7)
    return y


def fx_bug(rng, dur):
    n = int(round(dur * SR)); t = T(dur); y = np.zeros(n)
    # wing flutter: fast AM band noise + pulsed buzz chirps
    flutter = (0.5 + 0.5 * np.sin(2 * np.pi * 27 * t)) ** 2
    y += 0.85 * sweep_band_noise(rng, n, lambda tt: 1200 + 500 * np.sin(2 * np.pi * 3 * tt),
                                 lambda tt: flutter * np.sin(np.pi * np.clip(tt / dur, 0, 1)) ** 0.8)
    for st in (0.03, 0.18, 0.3):
        ln = int(0.09 * SR); tt = np.arange(ln) / SR
        s, _ = chirp(lambda u: pitch_sweep(u, 700, 450), ln)
        pulse = (np.sin(2 * np.pi * 45 * tt) > -0.2).astype(float)
        place(y, s * pulse * env_attack_decay(tt, 0.003, 0.05), st, 0.35)
    place(y, burst_noise(rng, 0.15, "bandpass", 900, tau=0.06), 0.0, 0.3)
    return y


def fx_steel(rng, dur):
    n = int(round(dur * SR)); t = T(dur); y = np.zeros(n)
    place(y, burst_noise(rng, 0.1, "highpass", 2000, tau=0.025), 0.0, 0.9)
    # inharmonic clang partials, long-ish decay, slight detune shimmer
    for f, g, tau in [(812, 0.7, 0.16), (1244, 0.5, 0.12), (1893, 0.35, 0.08),
                      (2710, 0.22, 0.05), (3620, 0.12, 0.03)]:
        y += g * np.sin(2 * np.pi * f * t) * np.exp(-t / tau) * (1 - np.exp(-t / 0.001))
    y += pings(rng, n, [0.12, 0.22], 3000, 6000, tau=0.04, gains=(0.2, 0.45))
    place(y, thump(0.15, 300, 120, tau=0.05), 0.0, 0.35)
    return y


def fx_fairy(rng, dur):
    n = int(round(dur * SR)); t = T(dur); y = np.zeros(n)
    base = pitch_sweep(t, 700, 2100, 0.9)
    for mult, g in [(1.0, 0.3), (2.4, 0.2), (4.1, 0.12), (6.7, 0.07)]:
        ph = 2 * np.pi * np.cumsum(base * mult) / SR + rng.uniform(0, 6.28)
        y += g * np.sin(ph) * np.sin(np.pi * np.clip(t / dur, 0, 1)) ** 1.5
    y += pings(rng, n, [0.05, 0.16, 0.27, 0.38, 0.47], 3200, 6400, tau=0.07, gains=(0.25, 0.55))
    y += 0.5 * sweep_band_noise(rng, n, lambda tt: 1500 + 3000 * tt / dur,
                                lambda tt: (1 - np.exp(-tt / 0.05)) * np.exp(-tt / 0.3))
    return y


def fx_claw(rng, dur):
    n = int(round(dur * SR)); t = T(dur); y = np.zeros(n)
    for st, f0 in [(0.0, 3200), (0.15, 3600)]:  # double swipe
        ln = int(0.18 * SR); tt = np.arange(ln) / SR
        seg = sweep_band_noise(rng, ln, lambda u, f=f0: f * np.exp(-1.6 * u / 0.18),
                               lambda u: env_attack_decay(u, 0.004, 0.07))
        place(y, seg, st, 0.95)
        place(y, crackle(rng, 0.14, 16, hp=3200, tau_s=0.0008), st, 0.5)
    place(y, thump(0.12, 260, 110, tau=0.045), 0.0, 0.3)
    return y


def fx_slam(rng, dur):
    n = int(round(dur * SR)); t = T(dur); y = np.zeros(n)
    place(y, thump(0.35, 160, 34, tau=0.13, harmonics=(1.0, 0.3, 0.08)), 0.0, 2.2)
    place(y, burst_noise(rng, 0.18, "lowpass", 700, tau=0.06), 0.0, 0.55)
    place(y, crackle(rng, 0.3, 16, hp=900, tau_s=0.0025), 0.02, 0.22)
    # debris rattle tail
    place(y, crackle(rng, 0.18, 12, hp=2500, tau_s=0.001), 0.2, 0.12)
    return y


def fx_rush(rng, dur):
    n = int(round(dur * SR)); t = T(dur); y = np.zeros(n)
    y += 1.0 * sweep_band_noise(rng, n, lambda tt: 300 + 2600 * np.sin(np.pi * np.clip(tt / dur, 0, 1) * 0.85),
                                lambda tt: np.sin(np.pi * np.clip(tt / dur, 0, 1)) ** 1.3)
    s, _ = chirp(lambda u: pitch_sweep(u, 400, 1600, 1.0), n)
    y += 0.25 * s * np.sin(np.pi * np.clip(t / dur, 0, 1)) ** 2
    place(y, thump(0.14, 200, 80, tau=0.05), 0.22, 0.4)
    return y


def fx_growl(rng, dur):
    n = int(round(dur * SR)); t = T(dur); y = np.zeros(n)
    # raspy growl: low saw stack, pitch dips then surges, coarse AM + breath noise
    f = 82 + 26 * np.sin(np.pi * np.clip(t / dur, 0, 1)) - 18 * (t / dur)
    f = np.maximum(f, 45)
    ph = 2 * np.pi * np.cumsum(f) / SR
    saw = np.zeros(n)
    for k in range(1, 15):
        saw += np.sin(k * ph) / k ** 0.8
    am = 0.45 + 0.55 * (0.5 + 0.5 * np.sin(2 * np.pi * 23 * t)) ** 1.5
    body = filt(saw * am, "lowpass", 850)
    y += 0.95 * body * (1 - np.exp(-t / 0.03)) * np.exp(-((t - dur * 0.45) / 0.32) ** 2 / 2 + 0.35)
    breath = sweep_band_noise(rng, n, lambda tt: 500 + 300 * np.sin(2 * np.pi * 4 * tt),
                              lambda tt: am * np.exp(-tt / 0.5))
    y += 0.35 * filt(breath, "bandpass", [250, 1200])
    place(y, thump(0.25, 110, 55, tau=0.09), 0.0, 0.4)
    return y


def fx_buff(rng, dur):
    n = int(round(dur * SR)); t = T(dur); y = np.zeros(n)
    y += 0.9 * sweep_band_noise(rng, n, lambda tt: 250 * np.exp(2.8 * tt / dur),
                                lambda tt: (tt / dur) ** 1.5 * np.exp(-tt / 0.4))
    base = pitch_sweep(t, 160, 640, 0.8)
    for mult, g in [(1.0, 0.45), (2.7, 0.22), (5.2, 0.1)]:
        ph = 2 * np.pi * np.cumsum(base * mult) / SR
        y += g * np.sin(ph) * (t / dur) ** 1.3 * np.exp(-((t - dur) / 0.25) ** 2 / 2)
    place(y, thump(0.18, 180, 70, tau=0.07), 0.32, 0.7)
    y += pings(rng, n, [0.34, 0.42], 2400, 4200, tau=0.06, gains=(0.2, 0.4))
    return y


def fx_debuff(rng, dur):
    n = int(round(dur * SR)); t = T(dur); y = np.zeros(n)
    base = pitch_sweep(t, 820, 140, 1.1)
    for mult, g in [(1.0, 0.5), (2.6, 0.25), (4.8, 0.12)]:
        ph = 2 * np.pi * np.cumsum(base * mult) / SR
        y += g * np.sin(ph) * (1 - np.exp(-t / 0.02)) * np.exp(-t / 0.3)
    y += 0.8 * sweep_band_noise(rng, n, lambda tt: 2200 * np.exp(-2.2 * tt / dur),
                                lambda tt: np.exp(-tt / 0.3))
    place(y, crackle(rng, 0.35, 22, hp=1200, tau_s=0.0018), 0.02, 0.4)
    place(y, thump(0.2, 170, 60, tau=0.08), 0.0, 0.45)
    return y


def fx_max(rng, dur):
    n = int(round(dur * SR)); t = T(dur); y = np.zeros(n)
    # charge-up riser into a climactic boom at ~0.5 s, long decay tail
    y += 0.85 * sweep_band_noise(rng, n, lambda tt: 200 * np.exp(3.0 * np.clip(tt / 0.5, 0, 1)),
                                 lambda tt: (np.clip(tt / 0.5, 0, 1)) ** 2 * np.exp(-np.maximum(tt - 0.5, 0) / 0.15))
    base = pitch_sweep(np.clip(t, 0, 0.5), 120, 900, 0.9)
    base = np.concatenate([base, np.full(n - len(base), 60.0)]) if len(base) < n else base[:n]
    for mult, g in [(1.0, 0.4), (2.8, 0.2), (5.5, 0.09)]:
        ph = 2 * np.pi * np.cumsum(base * mult) / SR
        amp = (np.clip(t / 0.5, 0, 1)) ** 2 * np.exp(-np.maximum(t - 0.5, 0) / 0.12)
        y += g * np.sin(ph) * amp
    place(y, thump(0.3, 150, 30, tau=0.12, harmonics=(1.0, 0.3, 0.08)), 0.5, 1.1)
    place(y, burst_noise(rng, 0.25, "lowpass", 1600, tau=0.09), 0.5, 0.9)
    place(y, crackle(rng, 0.45, 45, hp=2000, tau_s=0.0012), 0.05, 0.5)
    place(y, pings(rng, n, [0.5, 0.56], 1500, 4000, tau=0.08, gains=(0.25, 0.5)), 0.0, 0.6)
    y += 0.5 * pink(rng, n) * filt(np.ones(n), "lowpass", 200) * np.exp(-np.maximum(t - 0.5, 0) / 0.12) * (t > 0.5) * 8
    return y


EFFECTS = {
    "fire": (0.55, fx_fire), "water": (0.55, fx_water), "grass": (0.50, fx_grass),
    "electric": (0.50, fx_electric), "ice": (0.55, fx_ice), "psychic": (0.60, fx_psychic),
    "ground": (0.60, fx_ground), "wind": (0.50, fx_wind), "poison": (0.55, fx_poison),
    "dark": (0.60, fx_dark), "bug": (0.45, fx_bug), "steel": (0.50, fx_steel),
    "fairy": (0.55, fx_fairy), "claw": (0.35, fx_claw), "slam": (0.45, fx_slam),
    "rush": (0.40, fx_rush), "growl": (0.60, fx_growl), "buff": (0.50, fx_buff),
    "debuff": (0.50, fx_debuff), "max": (0.80, fx_max),
}


def main():
    OUT.mkdir(parents=True, exist_ok=True)
    print(f"{'file':28s} {'dur':>5s} {'peak dB':>8s} {'RMS dB':>8s} {'crest':>6s}  ok")
    all_ok = True
    for name, (dur, fn) in EFFECTS.items():
        rng = rng_for(name)
        x = normalize(fn(rng, dur))
        assert len(x) == int(round(dur * SR)), (name, len(x))
        path = OUT / f"move_{name}.wav"
        write_wav(path, x)
        peak = np.max(np.abs(x)); rms = np.sqrt(np.mean(x ** 2))
        ok = (0.25 <= dur <= 0.65 or name == "max") and peak <= 0.92 and rms > 0.05
        all_ok &= ok
        print(f"{path.name:28s} {dur:5.2f} {20*np.log10(peak+1e-12):8.1f} "
              f"{20*np.log10(rms+1e-12):8.1f} {peak/(rms+1e-12):6.1f}  {'yes' if ok else 'NO'}")
    print("ALL OK" if all_ok else "FAILURES PRESENT")
    return 0 if all_ok else 1


if __name__ == "__main__":
    raise SystemExit(main())
