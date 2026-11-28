# /// script
# requires-python = ">=3.11"
# dependencies = []
# ///
"""Render TALK-ON's original sound library as deterministic imported WAVs.

Run: uv run --script tools/build_audio.py
Check committed clips: uv run --script tools/build_audio.py --check-only
Optional listening reel: --preview /tmp/talk-on-sounds.wav

No recordings or third-party sound libraries are used. All loops are periodic;
all one-shots have short attack/release envelopes and generous digital headroom.
"""

from __future__ import annotations

import argparse
import itertools
import math
import random
import struct
import wave
from array import array
from pathlib import Path

RATE = 22_050
TAU = math.tau
ROOT = Path(__file__).resolve().parents[1]


def low_noise(seconds: float, seed: int, cutoff: float) -> list[float]:
    """Circular one-pole noise: prewarm the filter for a seamless ring."""
    rng = random.Random(seed)
    white = [rng.uniform(-1.0, 1.0) for _ in range(round(seconds * RATE))]
    alpha = 1.0 - math.exp(-TAU * cutoff / RATE)
    state = 0.0
    for value in white:
        state += alpha * (value - state)
    result = []
    for value in white:
        state += alpha * (value - state)
        result.append(state)
    average = sum(result) / len(result)
    return [value - average for value in result]


def band_noise(seconds: float, seed: int, low: float, high: float) -> list[float]:
    lower = low_noise(seconds, seed, low)
    upper = low_noise(seconds, seed, high)
    return [b - a for a, b in zip(lower, upper, strict=True)]


def envelope(
    t: float, duration: float, attack: float = 0.015, release: float = 0.07
) -> float:
    return min(1.0, t / attack) * min(1.0, (duration - t) / release)


def normalize(samples: list[float], peak: float) -> list[float]:
    dc = sum(samples) / len(samples)
    centered = [value - dc for value in samples]
    factor = peak / max(abs(value) for value in centered)
    return [value * factor for value in centered]


def wind() -> list[float]:
    duration = 12.0
    body = low_noise(duration, 91, 135.0)
    air = band_noise(duration, 92, 300.0, 950.0)
    result = []
    for i, (low, high) in enumerate(zip(body, air, strict=True)):
        t = i / RATE
        gust = (
            0.68
            + 0.19 * math.sin(TAU * t / duration)
            + 0.10 * math.sin(3 * TAU * t / duration + 0.8)
        )
        result.append(gust * (low * 0.8 + high * 0.16))
    return normalize(result, 0.44)


def generator() -> list[float]:
    duration = 4.0
    rattle = band_noise(duration, 103, 70.0, 750.0)
    result = []
    for i, noise in enumerate(rattle):
        t = i / RATE
        pulse = 0.80 + 0.09 * math.sin(TAU * 7.0 * t)
        motor = (
            0.52 * math.sin(TAU * 50.0 * t)
            + 0.19 * math.sin(TAU * 100.0 * t + 0.3)
            + 0.09 * math.sin(TAU * 150.0 * t)
            + 0.035 * math.sin(TAU * 350.0 * t)
        )
        result.append(motor * pulse + noise * 0.12)
    return normalize(result, 0.59)


def aircraft() -> list[float]:
    duration = 4.0
    air = band_noise(duration, 190, 110.0, 1100.0)
    result = []
    for i, noise in enumerate(air):
        t = i / RATE
        blade = 0.60 + 0.18 * math.sin(TAU * 27.5 * t) ** 2
        engine = (
            math.sin(TAU * 55.0 * t)
            + 0.44 * math.sin(TAU * 110.0 * t + 0.3)
            + 0.20 * math.sin(TAU * 165.0 * t + 0.8)
            + 0.09 * math.sin(TAU * 330.0 * t)
        )
        result.append(engine * blade + noise * 0.35)
    return normalize(result, 0.72)


def whistle() -> list[float]:
    duration = 2.25
    air = band_noise(duration, 201, 450.0, 2300.0)
    phase = 0.0
    result = []
    for i, noise in enumerate(air):
        t = i / RATE
        progress = t / duration
        frequency = 1250.0 * (1.0 - progress) ** 1.45 + 170.0
        phase += TAU * frequency / RATE
        shape = envelope(t, duration, 0.18, 0.09) * (0.15 + 0.85 * progress**1.25)
        result.append(
            shape
            * (0.48 * math.sin(phase) + 0.17 * math.sin(phase * 2.0) + noise * 0.75)
        )
    return normalize(result, 0.57)


def impact() -> list[float]:
    duration = 3.6
    crack = band_noise(duration, 217, 220.0, 3200.0)
    debris = low_noise(duration, 218, 420.0)
    rumble = low_noise(duration, 219, 62.0)
    result = []
    for i, (high, mid, low) in enumerate(zip(crack, debris, rumble, strict=True)):
        t = i / RATE
        attack = min(t / 0.004, 1.0)
        thump = math.sin(TAU * (47.0 * t - 4.8 * t * t)) * math.exp(-t * 4.7)
        pressure = math.sin(TAU * 31.0 * t) * math.exp(-t * 2.6)
        result.append(
            attack
            * envelope(t, duration, 0.004, 0.25)
            * (
                0.9 * high * math.exp(-t * 19.0)
                + 1.8 * mid * math.exp(-t * 3.9)
                + 1.25 * low * math.exp(-t * 1.4)
                + 0.45 * thump
                + 0.25 * pressure
            )
        )
    return normalize(result, 0.82)


def switch() -> list[float]:
    duration = 0.14
    noise = band_noise(duration, 301, 350.0, 3800.0)
    result = []
    for i, value in enumerate(noise):
        t = i / RATE
        click = math.exp(-t * 95.0) + 0.6 * math.exp(-abs(t - 0.032) * 220.0)
        result.append(
            envelope(t, duration, 0.001, 0.025)
            * (value * click + 0.2 * math.sin(TAU * 430.0 * t) * math.exp(-t * 55.0))
        )
    return normalize(result, 0.61)


def paper() -> list[float]:
    duration = 0.42
    noise = band_noise(duration, 331, 600.0, 3500.0)
    result = []
    for i, value in enumerate(noise):
        t = i / RATE
        shape = math.exp(-(((t - 0.09) / 0.035) ** 2)) + 0.7 * math.exp(
            -(((t - 0.23) / 0.07) ** 2)
        )
        result.append(value * shape * envelope(t, duration, 0.008, 0.05))
    return normalize(result, 0.49)


def teleprinter() -> list[float]:
    duration = 1.05
    noise = band_noise(duration, 340, 350.0, 2700.0)
    result = []
    for i, value in enumerate(noise):
        t = i / RATE
        key_time = t % 0.074
        pulse = math.exp(-key_time * 100.0)
        roll = 0.14 * math.sin(TAU * 95.0 * t) + 0.08 * math.sin(TAU * 190.0 * t)
        result.append(
            envelope(t, duration, 0.012, 0.12) * (value * pulse + roll * 0.22)
        )
    return normalize(result, 0.62)


def squelch() -> list[float]:
    duration = 0.30
    noise = band_noise(duration, 353, 650.0, 3100.0)
    return normalize(
        [
            value
            * envelope(i / RATE, duration, 0.008, 0.09)
            * math.exp(-i / RATE * 5.0)
            + math.sin(TAU * 720.0 * i / RATE) * 0.035 * math.exp(-i / RATE * 14.0)
            for i, value in enumerate(noise)
        ],
        0.38,
    )


def radio_static() -> list[float]:
    return normalize(band_noise(2.0, 378, 700.0, 2500.0), 0.40)


BUILDERS = {
    "wind_loop": wind,
    "generator_loop": generator,
    "aircraft_prop_loop": aircraft,
    "bomb_whistle": whistle,
    "bomb_impact": impact,
    "switch_click": switch,
    "paper_move": paper,
    "teleprinter": teleprinter,
    "radio_squelch": squelch,
    "radio_static_loop": radio_static,
}


def write_wav(path: Path, samples: list[float]) -> None:
    pcm = array("h", (round(max(-1.0, min(1.0, value)) * 32767) for value in samples))
    with wave.open(str(path), "wb") as output:
        output.setnchannels(1)
        output.setsampwidth(2)
        output.setframerate(RATE)
        output.writeframes(struct.pack(f"<{len(pcm)}h", *pcm))


def validate(path: Path) -> list[float]:
    with wave.open(str(path), "rb") as source:
        assert source.getnchannels() == 1 and source.getsampwidth() == 2
        assert source.getframerate() == RATE
        frames = source.readframes(source.getnframes())
    values = [
        value / 32768.0 for value in struct.unpack(f"<{len(frames) // 2}h", frames)
    ]
    peak = max(abs(value) for value in values)
    rms = math.sqrt(sum(value * value for value in values) / len(values))
    dc = sum(values) / len(values)
    assert 0.03 < peak < 0.90, (path.name, "headroom", peak)
    assert rms > 0.002 and abs(dc) < 0.005, (path.name, "DC or silence", rms, dc)
    if path.stem.endswith("loop"):
        seam = abs(values[0] - values[-1])
        normal_step = max(abs(a - b) for a, b in itertools.pairwise(values))
        assert seam < max(0.025, normal_step * 1.3), (path.name, "loop seam", seam)
    else:
        assert abs(values[0]) < 0.01 and abs(values[-1]) < 0.01, (
            path.name,
            "unfaded edge",
        )
    print(
        f"{path.name:25} {len(values) / RATE:5.2f}s  peak {peak:.3f}  RMS {rms:.3f}  DC {dc:+.5f}"
    )
    return values


def main() -> None:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--output-dir", type=Path, default=ROOT / "assets/audio")
    parser.add_argument("--check-only", action="store_true")
    parser.add_argument("--preview", type=Path)
    args = parser.parse_args()
    args.output_dir.mkdir(parents=True, exist_ok=True)
    clips = {}
    for name, builder in BUILDERS.items():
        path = args.output_dir / f"{name}.wav"
        if not args.check_only:
            write_wav(path, builder())
        clips[name] = validate(path)
    if args.preview:
        reel = []
        for name in [
            "wind_loop",
            "generator_loop",
            "aircraft_prop_loop",
            "bomb_whistle",
            "bomb_impact",
            "switch_click",
            "paper_move",
            "teleprinter",
        ]:
            reel.extend(value * 0.55 for value in clips[name][: 4 * RATE])
            reel.extend([0.0] * round(0.3 * RATE))
        write_wav(args.preview, reel)
        print("Listening reel:", args.preview)


if __name__ == "__main__":
    main()
