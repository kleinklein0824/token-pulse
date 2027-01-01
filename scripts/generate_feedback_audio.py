#!/usr/bin/env python3
"""Synthesize the TokenPulse feedback sound set (mono 16-bit WAV).

The sounds are original, deterministic and tiny: each is built from a few
sine partials, glass-like inharmonic overtones and band-limited air noise so
they feel like a soft "liquid glass" pulse rather than a system alert.

Usage:  python scripts/generate_feedback_audio.py
"""
from __future__ import annotations

from pathlib import Path
import wave

import numpy as np

SAMPLE_RATE = 44100
OUT_DIR = Path(__file__).resolve().parent.parent / "apps" / "ios_flutter" / "assets" / "audio"


def _buf(seconds: float) -> np.ndarray:
    return np.zeros(int(round(seconds * SAMPLE_RATE)), dtype=np.float64)


def _add(buf: np.ndarray, start: float, signal: np.ndarray) -> None:
    begin = int(round(start * SAMPLE_RATE))
    if begin >= buf.size:
        return
    end = min(buf.size, begin + signal.size)
    buf[begin:end] += signal[: end - begin]


def tone(
    buf: np.ndarray,
    freq: float,
    start: float,
    dur: float,
    amp: float,
    *,
    attack: float = 0.006,
    decay: float = 0.25,
    partials: tuple[tuple[float, float], ...] = ((1.0, 1.0),),
    detune: float = 0.0,
    glide_to: float | None = None,
) -> None:
    """Add a decaying tone; partials are (frequency_ratio, amplitude) pairs."""
    n = int(round(dur * SAMPLE_RATE))
    if n <= 0:
        return
    t = np.arange(n) / SAMPLE_RATE
    if glide_to is None:
        f0 = freq * (1.0 + detune)
        phase = 2.0 * np.pi * f0 * t
    else:
        # Exponential glide (musical, never hits zero).
        f0 = freq * (1.0 + detune)
        f1 = glide_to * (1.0 + detune)
        k = np.log(f1 / f0) / max(dur, 1e-6)
        phase = 2.0 * np.pi * f0 * (np.exp(k * t) - 1.0) / k
    env = (1.0 - np.exp(-t / max(attack, 1e-4))) * np.exp(-t / max(decay, 1e-4))
    # Short fade-out so a truncated tail never clicks.
    fade = min(n, int(0.018 * SAMPLE_RATE))
    if fade > 0:
        env[-fade:] *= np.linspace(1.0, 0.0, fade) ** 2
    sig = np.zeros(n, dtype=np.float64)
    for ratio, level in partials:
        if freq * ratio > SAMPLE_RATE * 0.45:
            continue
        sig += level * np.sin(phase * ratio)
    _add(buf, start, sig * env * amp)


def air(
    buf: np.ndarray,
    start: float,
    dur: float,
    amp: float,
    *,
    center: float,
    width: float,
    attack: float = 0.12,
    decay: float = 0.3,
    seed: int = 1,
) -> None:
    """Add a soft band-limited noise shimmer (no external samples)."""
    n = int(round(dur * SAMPLE_RATE))
    if n <= 0:
        return
    rng = np.random.default_rng(seed)
    noise = rng.standard_normal(n)
    spectrum = np.fft.rfft(noise)
    freqs = np.fft.rfftfreq(n, 1.0 / SAMPLE_RATE)
    mask = np.exp(-0.5 * ((freqs - center) / max(width, 1.0)) ** 2)
    shaped = np.fft.irfft(spectrum * mask, n)
    peak = np.max(np.abs(shaped)) or 1.0
    shaped = shaped / peak
    t = np.arange(n) / SAMPLE_RATE
    env = (1.0 - np.exp(-t / max(attack, 1e-4))) * np.exp(-t / max(decay, 1e-4))
    fade = min(n, int(0.03 * SAMPLE_RATE))
    if fade > 0:
        env[-fade:] *= np.linspace(1.0, 0.0, fade) ** 2
    _add(buf, start, shaped * env * amp)


def master(buf: np.ndarray, peak: float = 0.55) -> np.ndarray:
    buf = buf - np.mean(buf)
    fade_in = int(0.003 * SAMPLE_RATE)
    fade_out = int(0.03 * SAMPLE_RATE)
    buf[:fade_in] *= np.linspace(0.0, 1.0, fade_in) ** 2
    buf[-fade_out:] *= np.linspace(1.0, 0.0, fade_out) ** 2
    top = np.max(np.abs(buf)) or 1.0
    return buf / top * peak


def write_wav(name: str, buf: np.ndarray) -> None:
    OUT_DIR.mkdir(parents=True, exist_ok=True)
    pcm = np.clip(buf, -1.0, 1.0)
    pcm = np.round(pcm * 32767.0).astype("<i2")
    path = OUT_DIR / f"{name}.wav"
    with wave.open(str(path), "wb") as wav:
        wav.setnchannels(1)
        wav.setsampwidth(2)
        wav.setframerate(SAMPLE_RATE)
        wav.writeframes(pcm.tobytes())
    print(f"wrote {path.relative_to(OUT_DIR.parents[2])} ({path.stat().st_size} bytes, {buf.size / SAMPLE_RATE:.2f}s)")


def build() -> None:
    # --- island_open: soft upward glass swell when the usage card lifts. ---
    b = _buf(0.95)
    tone(b, 392.0, 0.00, 0.90, 0.15, attack=0.09, decay=0.55, partials=((1.0, 1.0), (2.0, 0.22)))
    tone(b, 587.33, 0.05, 0.82, 0.12, attack=0.10, decay=0.46, partials=((1.0, 1.0), (2.0, 0.18)))
    tone(b, 783.99, 0.10, 0.72, 0.09, attack=0.08, decay=0.38)
    tone(b, 1046.5, 0.03, 0.16, 0.13, attack=0.003, decay=0.07, glide_to=1567.98)
    tone(b, 1174.66, 0.22, 0.16, 0.08, attack=0.003, decay=0.075, glide_to=1760.0)
    air(b, 0.05, 0.75, 0.05, center=5200, width=1800, attack=0.15, decay=0.35, seed=11)
    write_wav("island_open", master(b))

    # --- liuli_liquid: three rising water-drop chimes over a soft glass pad. ---
    b = _buf(1.08)
    tone(b, 880.0, 0.00, 0.17, 0.17, attack=0.003, decay=0.085, glide_to=1318.51)
    tone(b, 1108.73, 0.12, 0.17, 0.13, attack=0.003, decay=0.09, glide_to=1661.22)
    tone(b, 1318.51, 0.27, 0.21, 0.09, attack=0.003, decay=0.10, glide_to=1975.53)
    tone(b, 440.0, 0.04, 0.98, 0.08, attack=0.08, decay=0.55, partials=((1.0, 1.0), (2.0, 0.2)))
    tone(b, 659.25, 0.06, 0.92, 0.07, attack=0.09, decay=0.5)
    tone(b, 880.0, 0.08, 0.84, 0.055, attack=0.08, decay=0.42)
    air(b, 0.04, 0.85, 0.045, center=6000, width=2200, attack=0.14, decay=0.38, seed=21)
    write_wav("liuli_liquid", master(b))

    # --- liuli_aurora: slow airy fifth stack with drifting high shimmer. ---
    b = _buf(1.52)
    for f, a, d in [(440.0, 0.07, 0.9), (554.37, 0.055, 0.85), (659.25, 0.07, 0.88), (880.0, 0.06, 0.8), (1108.73, 0.045, 0.72)]:
        tone(b, f, 0.02, 1.48, a, attack=0.34, decay=d, detune=-0.003)
        tone(b, f, 0.04, 1.44, a * 0.8, attack=0.38, decay=d, detune=0.003)
    air(b, 0.05, 1.42, 0.05, center=7000, width=2500, attack=0.42, decay=0.62, seed=31)
    tone(b, 1760.0, 0.34, 0.45, 0.055, attack=0.03, decay=0.3, partials=((1.0, 1.0), (2.0, 0.18)))
    tone(b, 2217.46, 0.70, 0.4, 0.035, attack=0.04, decay=0.28)
    write_wav("liuli_aurora", master(b, 0.5))

    # --- liuli_nebula: deep warm cluster with a distant sparkle. ---
    b = _buf(1.42)
    for f, a, d in [(130.81, 0.12, 0.9), (196.0, 0.10, 0.88), (261.63, 0.085, 0.85), (311.13, 0.065, 0.8), (392.0, 0.055, 0.78), (587.33, 0.035, 0.7)]:
        tone(b, f, 0.02, 1.38, a, attack=0.22, decay=d, partials=((1.0, 1.0), (2.0, 0.16)))
    air(b, 0.06, 1.3, 0.032, center=4200, width=1500, attack=0.3, decay=0.65, seed=41)
    tone(b, 1046.5, 0.30, 0.5, 0.038, attack=0.03, decay=0.32, partials=((1.0, 1.0), (2.0, 0.2)))
    tone(b, 1568.0, 0.56, 0.45, 0.028, attack=0.04, decay=0.3)
    write_wav("liuli_nebula", master(b, 0.5))

    # --- liuli_solar: bright warm bell flare over a low body. ---
    b = _buf(1.18)
    tone(b, 293.66, 0.01, 1.05, 0.07, attack=0.04, decay=0.5)
    tone(b, 587.33, 0.00, 1.05, 0.16, attack=0.004, decay=0.5, partials=((1.0, 1.0), (2.0, 0.3), (3.0, 0.12), (4.0, 0.05)))
    tone(b, 880.0, 0.012, 0.9, 0.10, attack=0.004, decay=0.4, partials=((1.0, 1.0), (2.0, 0.25)))
    tone(b, 1174.66, 0.022, 0.8, 0.075, attack=0.004, decay=0.3)
    tone(b, 1479.98, 0.05, 0.7, 0.045, attack=0.006, decay=0.25)
    air(b, 0.0, 0.5, 0.07, center=3800, width=2000, attack=0.012, decay=0.16, seed=51)
    write_wav("liuli_solar", master(b))

    # --- liuli_neon: two crisp synth pulses with a soft echo. ---
    b = _buf(0.9)
    for f, a in [(659.25, 0.13), (987.77, 0.08), (1318.51, 0.06)]:
        tone(b, f, 0.00, 0.16, a, attack=0.003, decay=0.09, partials=((1.0, 1.0), (2.0, 0.15)))
    for f, a in [(880.0, 0.10), (1318.51, 0.065), (1760.0, 0.045)]:
        tone(b, f, 0.11, 0.2, a, attack=0.003, decay=0.11, partials=((1.0, 1.0), (2.0, 0.15)))
    for f, a in [(1318.51, 0.04), (1760.0, 0.03)]:
        tone(b, f, 0.25, 0.5, a, attack=0.02, decay=0.26)
    air(b, 0.0, 0.35, 0.035, center=6500, width=2500, attack=0.005, decay=0.12, seed=61)
    write_wav("liuli_neon", master(b, 0.52))

    # --- island_close: soft downward bloop as the card collapses. ---
    b = _buf(0.5)
    tone(b, 740.0, 0.00, 0.24, 0.15, attack=0.005, decay=0.11, glide_to=330.0)
    tone(b, 220.0, 0.02, 0.36, 0.06, attack=0.02, decay=0.17)
    air(b, 0.0, 0.3, 0.045, center=2000, width=1200, attack=0.01, decay=0.09, seed=71)
    write_wav("island_close", master(b, 0.5))

    # --- tab_switch: tiny glass tick for day/month switching. ---
    b = _buf(0.22)
    tone(b, 1567.98, 0.00, 0.14, 0.13, attack=0.002, decay=0.045, partials=((1.0, 1.0), (2.0, 0.3)))
    tone(b, 2349.32, 0.00, 0.11, 0.08, attack=0.002, decay=0.034)
    tone(b, 3135.96, 0.00, 0.09, 0.04, attack=0.002, decay=0.024)
    write_wav("tab_switch", master(b, 0.42))

    # --- export_success: two-note rising chime after saving the card PNG. ---
    b = _buf(0.66)
    tone(b, 659.25, 0.00, 0.4, 0.13, attack=0.004, decay=0.22, partials=((1.0, 1.0), (2.0, 0.28), (3.0, 0.1)))
    tone(b, 1318.51, 0.00, 0.32, 0.045, attack=0.004, decay=0.16)
    tone(b, 987.77, 0.12, 0.52, 0.15, attack=0.004, decay=0.32, partials=((1.0, 1.0), (2.0, 0.3), (3.0, 0.1)))
    tone(b, 1975.53, 0.12, 0.42, 0.05, attack=0.004, decay=0.22)
    tone(b, 2637.02, 0.12, 0.34, 0.028, attack=0.004, decay=0.18)
    write_wav("export_success", master(b, 0.52))


if __name__ == "__main__":
    build()
