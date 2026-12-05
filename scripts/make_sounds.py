#!/usr/bin/env python3
"""Synthesizes the two soft chimes (bell-like, quiet, no clipping).

Usage: python3 scripts/make_sounds.py
Writes FocusApp/Focus/Resources/Sounds/{focus-end,break-end}.wav
"""
import math
import struct
import wave
from pathlib import Path

RATE = 44_100
OUT = Path(__file__).resolve().parent.parent / "FocusApp" / "Focus" / "Resources" / "Sounds"


def bell(freq: float, length: float, decay: float) -> list[float]:
    """A soft bell: a few inharmonic partials with exponential decay and a gentle attack."""
    partials = [(1.0, 1.0), (2.0, 0.28), (3.01, 0.10), (4.2, 0.04)]
    samples = []
    for i in range(int(RATE * length)):
        t = i / RATE
        attack = min(1.0, t / 0.012)
        env = attack * math.exp(-t / decay)
        value = sum(a * math.sin(2 * math.pi * freq * m * t) * math.exp(-t * (m - 1) * 1.6)
                    for m, a in partials)
        samples.append(value * env)
    return samples


def chime(notes: list[float], gap: float, length: float = 1.8, decay: float = 0.55) -> list[float]:
    total = int(RATE * (gap * (len(notes) - 1) + length))
    mix = [0.0] * total
    for n, freq in enumerate(notes):
        offset = int(RATE * gap * n)
        for i, v in enumerate(bell(freq, length, decay)):
            if offset + i < total:
                mix[offset + i] += v
    peak = max(abs(v) for v in mix) or 1.0
    gain = 0.42 / peak  # quiet by default
    fade = int(RATE * 0.25)
    for i in range(fade):  # avoid a click at the end
        mix[-1 - i] *= i / fade
    return [v * gain for v in mix]


def write(name: str, samples: list[float]) -> None:
    OUT.mkdir(parents=True, exist_ok=True)
    with wave.open(str(OUT / f"{name}.wav"), "wb") as f:
        f.setnchannels(1)
        f.setsampwidth(2)
        f.setframerate(RATE)
        f.writeframes(b"".join(struct.pack("<h", int(max(-1, min(1, s)) * 32767)) for s in samples))
    print(f"wrote {OUT / name}.wav")


if __name__ == "__main__":
    # Focus ended: a gentle falling pair (relax).
    write("focus-end", chime([1046.50, 783.99], gap=0.22))
    # Break ended: a light rising triad (ready).
    write("break-end", chime([659.25, 783.99, 1046.50], gap=0.16, length=1.5))
