"""Regenerate Submarine's interaction sounds with only the Python standard library."""

import math
from pathlib import Path
import random
import struct
import wave


RATE = 24_000
SOUNDS = Path(__file__).resolve().parents[1] / "Sounds"


def fade(time, duration, attack, release):
    if not 0 <= time < duration:
        return 0.0
    edge = min(1.0, time / attack, (duration - time) / release)
    return math.sin(math.pi * edge / 2) ** 2


def bubble(time, delay, duration, start_hz, end_hz):
    elapsed = time - delay
    if not 0 <= elapsed < duration:
        return 0.0
    # A curved pitch sweep follows a resonating bubble as it expands or rises.
    sweep = math.log(end_hz / start_hz) / duration
    phase = math.tau * start_hz * math.expm1(sweep * elapsed) / sweep
    return (
        fade(elapsed, duration, 0.009, 0.044)
        * math.exp(-3.2 * elapsed / duration)
        * (math.sin(phase) + 0.14 * math.sin(2 * phase))
    )


def drop(time, noise):
    return (
        bubble(time, 0.0, 0.127, 560, 255)
        + 0.22 * bubble(time, 0.042, 0.101, 768, 398)
        + 0.43 * noise * fade(time, 0.126, 0.013, 0.078) * math.exp(-9 * time)
    )


def dive(time, noise):
    return (
        1.65 * noise * fade(time, 0.288, 0.036, 0.176)
        + 0.56 * bubble(time, 0.028, 0.215, 320, 137)
        + 0.21 * bubble(time, 0.064, 0.151, 465, 215)
        + 0.12 * bubble(time, 0.113, 0.127, 545, 285)
    )


def emerge(time, noise):
    # The same low watery palette as a dive, but rising toward the surface.
    return (
        1.50 * noise * fade(time, 0.270, 0.042, 0.158)
        + 0.56 * bubble(time, 0.025, 0.205, 137, 320)
        + 0.21 * bubble(time, 0.060, 0.150, 215, 465)
        + 0.12 * bubble(time, 0.105, 0.125, 285, 545)
    )


def wooden_release(time):
    if time < 0:
        return 0.0
    modes = 0.76 * math.sin(math.tau * 367 * time)
    modes += 0.22 * math.exp(-8 * time) * math.sin(math.tau * 603 * time)
    modes += 0.08 * math.exp(-22 * time) * math.sin(math.tau * 935 * time)
    return modes * fade(time, 0.214, 0.012, 0.085) * math.exp(-14 * time)


def settle(time, noise):
    # An airy wing movement into a warm wooden resonance.
    wings = noise * (1.1 * fade(time, 0.085, 0.019, 0.055) +
                     0.35 * fade(time - 0.048, 0.103, 0.027, 0.06))
    return wings + wooden_release(time - 0.028)


def lift(time, noise):
    return (
        0.46 * noise * fade(time, 0.174, 0.026, 0.092)
        + 0.74 * bubble(time, 0.016, 0.198, 260, 533)
        + 0.23 * bubble(time, 0.077, 0.143, 508, 670)
    )


def sink(time, noise):
    # Lift's two resonances travel downward, with a similarly brief water rush.
    return (
        0.46 * noise * fade(time, 0.174, 0.032, 0.092)
        + 0.74 * bubble(time, 0.016, 0.198, 533, 260)
        + 0.23 * bubble(time, 0.077, 0.143, 670, 508)
    )


def restore(time, noise):
    # A small rising wooden note and breath return the settled or drifting item.
    return (
        0.52 * noise * fade(time, 0.170, 0.034, 0.105)
        + 0.72 * bubble(time, 0.022, 0.188, 260, 367)
        + 0.17 * bubble(time, 0.075, 0.130, 410, 603)
    )


def drift(time, noise):
    # The return cue's lower, falling counterpart leaves without a hard impact.
    return (
        0.48 * noise * fade(time, 0.185, 0.040, 0.120)
        + 0.58 * bubble(time, 0.020, 0.195, 367, 230)
        + 0.13 * bubble(time, 0.070, 0.135, 603, 380)
    )


def sonar_ring(time, duration):
    if not 0 <= time < duration:
        return 0.0
    phase = math.tau * (580 * time - 18 * time ** 2)
    return (
        fade(time, duration, 0.018, 0.073)
        * math.exp(-14 * time)
        * (math.sin(phase) + 0.095 * math.sin(2 * phase) + 0.07 * math.sin(math.tau * 592 * time))
    )


def sonar(time, _noise):
    return sonar_ring(time, 0.245) + 0.12 * sonar_ring(time - 0.112, 0.196)


def render(sound, duration, peak_db, noise_band):
    random_source = random.Random(58328)
    low_hz, high_hz = noise_band
    fast_rate = 1 - math.exp(-math.tau * high_hz / RATE)
    slow_rate = 1 - math.exp(-math.tau * low_hz / RATE)
    fast = slow = 0.0
    samples = []
    for index in range(round(duration * RATE)):
        raw = random_source.uniform(-1, 1)
        fast += fast_rate * (raw - fast)
        slow += slow_rate * (raw - slow)
        samples.append(sound(index / RATE, fast - slow))

    scale = 32767 * 10 ** (peak_db / 20) / max(map(abs, samples))
    pcm = [round(sample * scale) for sample in samples]
    assert pcm[0] == pcm[-1] == 0
    with wave.open(str(SOUNDS / f"{sound.__name__}.wav"), "wb") as output:
        output.setnchannels(1)
        output.setsampwidth(2)
        output.setframerate(RATE)
        output.writeframes(struct.pack(f"<{len(pcm)}h", *pcm))


if __name__ == "__main__":
    SOUNDS.mkdir(exist_ok=True)
    render(drop, 0.146, -21.0, (355, 2260))
    render(settle, 0.244, -20.0, (520, 2140))
    render(lift, 0.224, -22.0, (320, 1730))
    render(dive, 0.292, -23.0, (150, 1130))
    render(sonar, 0.310, -24.0, (150, 1130))
    render(emerge, 0.274, -23.0, (150, 1130))
    render(sink, 0.224, -22.0, (320, 1730))
    render(restore, 0.214, -22.0, (520, 2140))
    render(drift, 0.219, -23.0, (520, 2140))
