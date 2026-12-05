"""Download CC0 recordings and render the small WAV edits shipped by Submarine."""

import argparse
import math
from pathlib import Path
from io import BytesIO
import struct
import subprocess
from urllib.request import urlopen
import wave
from zipfile import ZipFile


RATE = 24_000
SOUNDS = Path(__file__).resolve().parents[1] / "Sounds"
PREVIEWS = "https://cdn.freesound.org/previews/"
GAME_AUDIO = "https://opengameart.org/sites/default/files/"
SOURCES = {
    "cloth": "584/584866_9735996-hq.mp3",
    "cloth-soft": "493/493501_9961300-hq.mp3",
    "hydrophone": "852/852167_18763192-hq.mp3",
    "water": "431/431627_2363418-hq.mp3",
    "swish": "154/154648_2592500-hq.mp3",
    "lever": "403/403560_3012788-hq.mp3",
    "clasp": "822/822397_14007850-hq.mp3",
    "bubble": "395/395556_2247456-hq.mp3",
    "sonar": "32/32093_114160-hq.mp3",
}
GAME_AUDIO_SOURCES = {
    "soft-wood": "100-CC0-wood-metal-SFX.zip#wood_hit_05.ogg",
    "soft-knock": "UI_SFX_Set.zip#click2.wav",
    "soft-touch": "UI_SFX_Set.zip#rollover5.wav",
    "light-switch": "UI_SFX_Set.zip#switch11.wav",
    "surface-splash": "splash1_0.wav",
    "trailing-water": "splash2_0.wav",
    "soft-bubble": "bubbles-single2.wav",
}

# Source, start and duration in seconds, high-pass and low-pass in Hz, peak and RMS ceilings in dBFS.
EDITS = {
    "drop":     ("soft-wood",   0.038, 0.081, 140, 1250, -30, -42),
    "drop-2":   ("soft-knock",  0.000, 0.054, 140, 1150, -31, -42),
    "drop-3":   ("soft-touch",  0.000, 0.082, 160, 1450, -31, -42),
    "settle":   ("cloth-soft",  0.122, 0.214, 215, 3200, -23, -35),
    "settle-2": ("cloth",      17.291, 0.207, 240, 3000, -23, -35),
    "drift":    ("swish",       7.340, 0.219, 160, 1850, -26, -38),
    "drift-2":  ("trailing-water", 0.776, 0.208, 175, 1450, -26, -38),
    "restore":  ("clasp",       0.072, 0.119, 220, 3150, -25, -37),
    "restore-2": ("light-switch", 0.055, 0.129, 205, 2400, -25, -37),
    "lift":     ("lever",       0.184, 0.144, 200, 1450, -26, -38),
    "lift-2":   ("lever",       2.775, 0.141, 190, 1500, -26, -38),
    "sink":     ("bubble",      0.564, 0.171,  95,  760, -27, -39),
    "sink-2":   ("soft-bubble", 0.052, 0.164, 115,  970, -27, -39),
    "dive":     ("hydrophone",  1.695, 0.234, 145,  560, -26, -38),
    "dive-2":   ("hydrophone", 18.710, 0.226, 145,  590, -26, -38),
    "emerge":   ("water",       4.376, 0.192, 280, 3400, -26, -38),
    "emerge-2": ("surface-splash", 0.609, 0.182, 235, 2650, -26, -38),
    "sonar":    ("sonar",       0.014, 0.225, 325, 1650, -28, -40),
}


def read_source(name, cache):
    wav = cache / f"{name}.wav"
    if not wav.exists():
        if name in GAME_AUDIO_SOURCES:
            filename, _, member = GAME_AUDIO_SOURCES[name].partition("#")
            with urlopen(GAME_AUDIO + filename, timeout=30) as response:
                data = response.read()
            if member:
                with ZipFile(BytesIO(data)) as archive:
                    data = archive.read(member)
            raw = cache / f"{name}-original{Path(member or filename).suffix}"
            raw.write_bytes(data)
        else:
            raw = cache / f"{name}.mp3"
            if not raw.exists():
                with urlopen(PREVIEWS + SOURCES[name], timeout=30) as response:
                    raw.write_bytes(response.read())
        subprocess.run(["afconvert", "-f", "WAVE", "-d", f"LEI16@{RATE}", "-c", "1",
                        str(raw), str(wav)], check=True)
    with wave.open(str(wav), "rb") as source:
        assert (source.getnchannels(), source.getsampwidth(), source.getframerate()) == (1, 2, RATE)
        count = source.getnframes()
        return struct.unpack(f"<{count}h", source.readframes(count))


def filter_band(samples, low, high):
    highpass_step = 1 - math.exp(-math.tau * low / RATE)
    lowpass_step = 1 - math.exp(-math.tau * high / RATE)
    baseline = samples[0]
    first_stage = second_stage = 0.0
    out = []
    for sample in samples:
        baseline += highpass_step * (sample - baseline)
        first_stage += lowpass_step * (sample - baseline - first_stage)
        second_stage += lowpass_step * (first_stage - second_stage)
        out.append(second_stage)
    return out


def render(name, source, start, duration, low, high, peak_db, rms_db):
    first, count = round(start * RATE), round(duration * RATE)
    samples = filter_band(source[first:first + count], low, high)
    attack = round(0.010 * RATE)
    release = round(min(0.062, duration * 0.36) * RATE)
    for index, sample in enumerate(samples):
        edge = min(1, index / attack, (count - index - 1) / release)
        samples[index] = sample * math.sin(math.pi * edge / 2) ** 2

    peak = max(map(abs, samples))
    rms = math.sqrt(sum(sample ** 2 for sample in samples) / count)
    ceiling = 32767 * 10 ** (peak_db / 20)
    gain = min(2.4 * ceiling / peak, 32767 * 10 ** (rms_db / 20) / rms)
    pcm = [round(ceiling * math.tanh(sample * gain / ceiling)) for sample in samples]
    with wave.open(str(SOUNDS / f"{name}.wav"), "wb") as output:
        output.setparams((1, 2, RATE, 0, "NONE", "not compressed"))
        output.writeframes(struct.pack(f"<{count}h", *pcm))


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--cache", type=Path, default=SOUNDS.parents[1] / ".build" / "sound-edit-sources")
    args = parser.parse_args()
    args.cache.mkdir(parents=True, exist_ok=True)
    SOUNDS.mkdir(exist_ok=True)
    materials = {name: read_source(name, args.cache) for name in SOURCES | GAME_AUDIO_SOURCES}
    for name, (source, *settings) in EDITS.items():
        render(name, materials[source], *settings)
