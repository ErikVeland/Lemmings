#!/usr/bin/env python3
"""Install the verified mobile profile and generate the spatial sound effects."""

import io
import math
from pathlib import Path
import random
import struct
import subprocess
import sys
import wave

EFFECTS = {
    "assign": (520, 690, 0.11, 0.06),
    "cut": (160, 72, 0.12, 0.72),
    "exit": (494, 698, 0.27, 0.08),
    "hatch": (250, 114, 0.21, 0.31),
    "hazard": (190, 65, 0.30, 0.42),
    "place": (220, 140, 0.12, 0.22),
}



def synthesize(effect):
    start, end, length, noise = EFFECTS[effect]
    rng = random.Random(effect)
    rate = 22050
    frames = bytearray()
    for index in range(round(length * rate)):
        time = index / rate
        phase = 2 * math.pi * (start * time + (end - start) * time * time / (2 * length))
        envelope = min(1, time * 260) * max(0, 1 - time / length) ** 2.6
        tone = 0.76 * math.sin(phase) + 0.24 * math.sin(phase * 2.01)
        sample = envelope * (tone * (1 - noise) + rng.uniform(-noise, noise))
        frames.extend(struct.pack("<h", round(16300 * sample)))
    buffer = io.BytesIO()
    with wave.open(buffer, "wb") as audio:
        audio.setparams((1, 2, rate, 0, "NONE", "not compressed"))
        audio.writeframes(frames)
    return buffer.getvalue()



def copy_profile(source, destination):
    installer = Path(__file__).resolve().parent.parent / "UltimateLemmixSupport/copy_resources.py"
    subprocess.run([sys.executable, installer, "--source", source,
                    "--destination", destination, "--scope", "app"], check=True)
    for effect in EFFECTS:
        (destination / f"wildwoods-{effect}.wav").write_bytes(synthesize(effect))


if __name__ == "__main__":
    copy_profile(Path(sys.argv[1]), Path(sys.argv[2]))
