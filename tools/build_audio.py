# /// script
# requires-python = ">=3.11"
# dependencies = []
# ///
"""Render TALK-ON's original sound library as deterministic imported WAVs.

Run: uv run --script tools/build_audio.py
Check committed clips: uv run --script tools/build_audio.py --check-only
Optional listening reel: --preview /tmp/talk-on-sounds.wav

No recordings or third-party sound libraries are used. Circularly filtered
noise, softly modulated combustion and air replace steady electronic tones.
Levels are set by RMS with peak ceilings, never raised just to fill headroom.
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


def lowpass(samples: list[float], cutoff: float, circular: bool = False) -> list[float]:
    """One-pole filter; prewarm complete loops to preserve their boundary."""
    alpha = 1.0 - math.exp(-TAU * cutoff / RATE)
    state = 0.0
    if circular:
        for value in samples:
            state += alpha * (value - state)
    result = []
    for value in samples:
        state += alpha * (value - state)
        result.append(state)
    return result


def rms(samples: list[float]) -> float:
    return math.sqrt(sum(value * value for value in samples) / len(samples))


def max_window_rms(samples: list[float], seconds: float = 0.1) -> float:
    width = min(len(samples), round(seconds * RATE))
    energy = sum(value * value for value in samples[:width])
    maximum = energy
    for index in range(width, len(samples)):
        energy += samples[index] ** 2 - samples[index - width] ** 2
        maximum = max(maximum, energy)
    return math.sqrt(maximum / width)


def band_noise(seconds: float, seed: int, low: float, high: float) -> list[float]:
    """Two-pole band-limited noise with unit RMS and no narrow tonal lines."""
    rng = random.Random(seed)
    samples = [rng.uniform(-1.0, 1.0) for _ in range(round(seconds * RATE))]
    for _ in range(2):
        samples = lowpass(samples, high, True)
        bass = lowpass(samples, low, True)
        samples = [value - below for value, below in zip(samples, bass, strict=True)]
    average = sum(samples) / len(samples)
    samples = [value - average for value in samples]
    scale = 1.0 / max(rms(samples), 1e-12)
    return [value * scale for value in samples]


def envelope(
    t: float, duration: float, attack: float = 0.015, release: float = 0.07
) -> float:
    rise = min(1.0, max(0.0, t / attack))
    fall = min(1.0, max(0.0, (duration - t) / release))
    return (0.5 - 0.5 * math.cos(math.pi * rise)) * (
        0.5 - 0.5 * math.cos(math.pi * fall)
    )


def master(
    samples: list[float], target_rms: float, peak_ceiling: float, loop: bool = False
) -> list[float]:
    """Set a modest working level, reducing it further when peaks require it."""
    dc = sum(samples) / len(samples)
    centered = [value - dc for value in samples]
    if not loop:
        # DC removal must not leave a step at the edge of a quiet one-shot.
        fade = min(round(0.006 * RATE), len(centered) // 2)
        for i in range(fade):
            gain = 0.5 - 0.5 * math.cos(math.pi * i / fade)
            centered[i] *= gain
            centered[-i - 1] *= gain
    gain = min(
        target_rms / max(rms(centered), 1e-12),
        peak_ceiling / max(abs(value) for value in centered),
    )
    return [value * gain for value in centered]


def wind() -> list[float]:
    duration = 16.0
    body = band_noise(duration, 91, 80.0, 500.0)
    air = band_noise(duration, 92, 350.0, 1300.0)
    result = []
    for i, (low, high) in enumerate(zip(body, air, strict=True)):
        t = i / RATE
        gust = (
            0.68
            + 0.19 * math.sin(TAU * t / duration)
            + 0.10 * math.sin(3 * TAU * t / duration + 0.8)
        )
        result.append(gust * (low * 0.8 + high * 0.22))
    return master(result, 0.052, 0.24, True)


def generator() -> list[float]:
    duration = 8.0
    combustion = band_noise(duration, 103, 85.0, 650.0)
    rattle = band_noise(duration, 104, 450.0, 1450.0)
    result = []
    for i, (noise, clatter) in enumerate(zip(combustion, rattle, strict=True)):
        t = i / RATE
        cycle = TAU * t / duration
        phase = TAU * 138.0 * t + 3.0 * duration * (1.0 - math.cos(cycle))
        cadence = 0.78 + 0.22 * math.cos(TAU * 24.0 * t + 2.0 * math.sin(cycle))
        casing = 0.045 * math.sin(phase) + 0.018 * math.sin(phase * 2.0 + 0.4)
        result.append(noise * cadence * 0.75 + clatter * 0.10 + casing)
    return master(result, 0.070, 0.28, True)


def aircraft() -> list[float]:
    duration = 8.0
    combustion = band_noise(duration, 190, 100.0, 900.0)
    air = band_noise(duration, 191, 300.0, 1650.0)
    result = []
    for i, (noise, rush) in enumerate(zip(combustion, air, strict=True)):
        t = i / RATE
        cycle = TAU * t / duration
        phase = (
            TAU * 82.0 * t
            + 4.0 * duration * (1.0 - math.cos(cycle))
            + duration * 0.5 * (1.0 - math.cos(cycle * 3))
        )
        firing = 0.50 + 0.50 * max(0.0, math.cos(phase)) ** 6
        blades = 0.82 + 0.18 * math.cos(TAU * 20.0 * t + 1.6 * math.sin(cycle))
        # Small, wandering casing resonances sit behind broadband combustion;
        # there is no 55 Hz bass oscillator or sustained electronic blade tone.
        casing = 0.030 * math.sin(phase * 2.0) + 0.012 * math.sin(phase * 3.0 + 0.8)
        result.append(noise * firing * blades * 0.70 + rush * 0.34 + casing)
    result = lowpass(result, 1900.0, True)
    return master(result, 0.12, 0.42, True)


def whistle() -> list[float]:
    duration = 2.25
    air = band_noise(duration, 201, 350.0, 1700.0)
    body = band_noise(duration, 202, 110.0, 500.0)
    state = 0.0
    result = []
    for i, (noise, low) in enumerate(zip(air, body, strict=True)):
        t = i / RATE
        progress = t / duration
        cutoff = 1800.0 - 1000.0 * progress
        state += (1.0 - math.exp(-TAU * cutoff / RATE)) * (noise - state)
        shape = envelope(t, duration, 0.22, 0.18) * (0.15 + 0.75 * progress**1.1)
        result.append(shape * (state * 0.8 + low * 0.18))
    return master(result, 0.055, 0.24)


def impact() -> list[float]:
    duration = 4.8
    dust = band_noise(duration, 217, 350.0, 1400.0)
    body = band_noise(duration, 218, 90.0, 650.0)
    rumble = band_noise(duration, 219, 45.0, 180.0)
    result = []
    for i, (high, mid, low) in enumerate(zip(dust, body, rumble, strict=True)):
        t = i / RATE
        near = (
            0.12 * high * math.exp(-t * 14.0)
            + 0.85 * mid * math.exp(-t * 3.8)
            + 0.55 * low * math.exp(-t * 1.15)
        )
        result.append(envelope(t, duration, 0.028, 0.45) * near)
    # Low, diffuse echoes carry the distance without sharp repeated cracks.
    reflection = lowpass(result, 650.0)
    for delay, amount in ((0.11, 0.16), (0.24, 0.10), (0.43, 0.06)):
        offset = round(delay * RATE)
        for i in range(offset, len(result)):
            result[i] += reflection[i - offset] * amount
    result = master(result, 0.070, 0.50)
    scale = min(1.0, 0.20 / max(max_window_rms(result), 1e-12))
    return [value * scale for value in result]


def switch() -> list[float]:
    duration = 0.14
    noise = band_noise(duration, 301, 350.0, 2200.0)
    body = band_noise(duration, 302, 90.0, 850.0)
    result = []
    for i, (value, low) in enumerate(zip(noise, body, strict=True)):
        t = i / RATE
        click = math.exp(-t * 95.0) + 0.6 * math.exp(-abs(t - 0.032) * 220.0)
        result.append(
            envelope(t, duration, 0.003, 0.025)
            * (value * click * 0.35 + low * math.exp(-t * 75.0) * 0.5)
        )
    return master(result, 0.040, 0.22)


def paper() -> list[float]:
    duration = 0.42
    noise = band_noise(duration, 331, 450.0, 2400.0)
    result = []
    for i, value in enumerate(noise):
        t = i / RATE
        shape = math.exp(-(((t - 0.09) / 0.035) ** 2)) + 0.7 * math.exp(
            -(((t - 0.23) / 0.07) ** 2)
        )
        result.append(value * shape * envelope(t, duration, 0.008, 0.05))
    return master(result, 0.035, 0.18)


def teleprinter() -> list[float]:
    duration = 1.05
    noise = band_noise(duration, 340, 250.0, 1900.0)
    body = band_noise(duration, 341, 70.0, 500.0)
    rng = random.Random(342)
    taps = []
    time = 0.025
    while time < duration - 0.12:
        taps.append((time, rng.uniform(0.60, 1.0)))
        time += rng.uniform(0.062, 0.092)
    result = []
    for i, (value, low) in enumerate(zip(noise, body, strict=True)):
        t = i / RATE
        pulse = sum(
            amount
            * envelope(t - start, duration, 0.002, 0.05)
            * math.exp(-(t - start) * 100.0)
            for start, amount in taps
            if t >= start
        )
        result.append(
            envelope(t, duration, 0.012, 0.12) * (value * pulse * 0.65 + low * 0.045)
        )
    return master(result, 0.055, 0.24)


def squelch() -> list[float]:
    duration = 0.30
    noise = band_noise(duration, 353, 550.0, 2100.0)
    return master(
        [
            value
            * envelope(i / RATE, duration, 0.012, 0.12)
            * math.exp(-i / RATE * 5.0)
            for i, value in enumerate(noise)
        ],
        0.035,
        0.16,
    )


def radio_static() -> list[float]:
    return master(band_noise(6.0, 378, 400.0, 1700.0), 0.035, 0.16, True)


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
    assert 0.03 < peak < 0.56, (path.name, "headroom", peak)
    assert rms > 0.002 and abs(dc) < 0.005, (path.name, "DC or silence", rms, dc)
    if path.stem.endswith("loop"):
        seam = abs(values[0] - values[-1])
        step_rms = math.sqrt(
            sum((a - b) ** 2 for a, b in itertools.pairwise(values)) / (len(values) - 1)
        )
        assert seam < max(0.003, step_rms * 6.0), (
            path.name,
            "loop seam",
            seam,
            step_rms,
        )
    else:
        assert abs(values[0]) < 0.0001 and abs(values[-1]) < 0.0001, (
            path.name,
            "unfaded edge",
        )
    short_rms = max_window_rms(values)
    if path.stem == "aircraft_prop_loop":
        assert rms <= 0.18
    if path.stem == "bomb_impact":
        assert short_rms <= 0.221
    print(
        f"{path.name:25} {len(values) / RATE:5.2f}s  peak {peak:.3f}  RMS {rms:.3f}  max100ms {short_rms:.3f}  DC {dc:+.5f}"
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
