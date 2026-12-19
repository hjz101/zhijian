#!/usr/bin/env python3
"""Generate 4 lightweight synthesized mechanical key sound WAVs (44.1 kHz, 16-bit mono PCM).

Pure Python standard library (zero external dependencies). Each WAV is 25-45 ms and < 15 KB
so Keyboard Extension memory overhead remains negligible.
"""

from __future__ import annotations

import argparse
import math
import random
import struct
import sys
import wave
from pathlib import Path

SAMPLE_RATE = 44_100
MAX_BYTES = 15_360


def write_wav(path: Path, samples: list[float]) -> int:
    path.parent.mkdir(parents=True, exist_ok=True)
    peak = max((abs(s) for s in samples), default=1.0)
    scale = 0.85 / peak if peak > 1e-6 else 1.0
    pcm = bytearray()
    for s in samples:
        clamped = max(-1.0, min(1.0, s * scale))
        pcm.extend(struct.pack("<h", int(round(clamped * 32767.0))))

    with wave.open(str(path), "wb") as wf:
        wf.setnchannels(1)
        wf.setsampwidth(2)
        wf.setframerate(SAMPLE_RATE)
        wf.writeframes(bytes(pcm))

    size = path.stat().st_size
    if size >= MAX_BYTES:
        raise RuntimeError(f"{path.name} is {size} bytes (limit < {MAX_BYTES})")
    return size


def gen_mechanical_click() -> list[float]:
    """Crisp tactile click (Blue switch style, 30 ms)."""
    rng = random.Random(101)
    n = int(SAMPLE_RATE * 0.030)
    out: list[float] = []
    for i in range(n):
        t = i / SAMPLE_RATE
        # Sharp click jacket snap at t=0 + subtle bottom-out at t=6ms.
        snap = math.exp(-t * 420.0) * (
            0.55 * math.sin(2 * math.pi * 4100.0 * t)
            + 0.35 * math.sin(2 * math.pi * 2350.0 * t)
            + 0.35 * rng.uniform(-1.0, 1.0)
        )
        t2 = max(0.0, t - 0.006)
        bottom = (
            math.exp(-t2 * 220.0) * 0.40 * math.sin(2 * math.pi * 620.0 * t2)
            if t >= 0.006
            else 0.0
        )
        fade = 1.0 - (i / n) ** 4
        out.append((snap + bottom) * fade)
    return out


def gen_mechanical_thock() -> list[float]:
    """Deep PBT keycap thock (mahjong-like muted resonance, 40 ms)."""
    rng = random.Random(202)
    n = int(SAMPLE_RATE * 0.040)
    out: list[float] = []
    phase = 0.0
    for i in range(n):
        t = i / SAMPLE_RATE
        freq = 360.0 * math.exp(-t * 35.0) + 165.0
        phase += 2 * math.pi * freq / SAMPLE_RATE
        body = math.exp(-t * 95.0) * (
            0.75 * math.sin(phase)
            + 0.25 * math.sin(phase * 2.02)
        )
        attack = math.exp(-t * 500.0) * (
            0.30 * math.sin(2 * math.pi * 1250.0 * t)
            + 0.18 * rng.uniform(-1.0, 1.0)
        )
        fade = 1.0 - (i / n) ** 3
        out.append((body + attack) * fade)
    return out


def gen_typewriter() -> list[float]:
    """Metallic hammer strike + rebound (vintage typewriter, 42 ms)."""
    rng = random.Random(303)
    n = int(SAMPLE_RATE * 0.042)
    out: list[float] = []
    for i in range(n):
        t = i / SAMPLE_RATE
        strike1 = math.exp(-t * 320.0) * (
            0.50 * math.sin(2 * math.pi * 3400.0 * t)
            + 0.35 * math.sin(2 * math.pi * 6700.0 * t)
            + 0.45 * rng.uniform(-1.0, 1.0)
        )
        t2 = t - 0.013
        strike2 = (
            math.exp(-t2 * 260.0)
            * (
                0.35 * math.sin(2 * math.pi * 2700.0 * t2)
                + 0.25 * math.sin(2 * math.pi * 5200.0 * t2)
                + 0.25 * rng.uniform(-1.0, 1.0)
            )
            if t2 >= 0.0
            else 0.0
        )
        fade = 1.0 - (i / n) ** 4
        out.append((strike1 + strike2) * fade)
    return out


def gen_soft_pop() -> list[float]:
    """Gentle bubble/water-drop pop (28 ms)."""
    n = int(SAMPLE_RATE * 0.028)
    out: list[float] = []
    phase = 0.0
    for i in range(n):
        t = i / SAMPLE_RATE
        progress = i / max(1, n - 1)
        freq = 540.0 + 480.0 * (progress ** 0.7)
        phase += 2 * math.pi * freq / SAMPLE_RATE
        env = math.sin(math.pi * progress) ** 1.4 * math.exp(-t * 55.0)
        out.append(env * (0.85 * math.sin(phase) + 0.15 * math.sin(phase * 2.0)))
    return out


def main() -> int:
    parser = argparse.ArgumentParser(description="Synthesize 4 lightweight key sound WAV files.")
    parser.add_argument("--out", required=True, help="Output directory for WAV files")
    args = parser.parse_args()

    out_dir = Path(args.out)
    generators = [
        ("mechanical_click.wav", gen_mechanical_click),
        ("mechanical_thock.wav", gen_mechanical_thock),
        ("typewriter.wav", gen_typewriter),
        ("soft_pop.wav", gen_soft_pop),
    ]
    for filename, fn in generators:
        size = write_wav(out_dir / filename, fn())
        print(f"  generated {filename}: {size} bytes (< {MAX_BYTES})")
    return 0


if __name__ == "__main__":
    sys.exit(main())
