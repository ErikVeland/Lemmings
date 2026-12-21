"""Derive roughness maps, the strata set and HUD relief from the runtime colour maps.

The roughness and strata bake comes from the diorama prototype. This script reads
the graded colour maps in the materials folder, so the new maps align with the
current colour and normal detail.
"""
import argparse
from pathlib import Path
import subprocess

import numpy as np

LUMINANCE = np.array([0.2126, 0.7152, 0.0722], dtype=np.float32)
# Matte level for each roughness map, from the prototype bake.
ROUGHNESS = {"Clay": 232, "Moss": 240, "Twill": 224, "OliveYarn": 236}
# The strata band re-dyes the clay detail: dye, grain, normal relief, matte.
STRATA = ((184, 133, 83), 0.73, 1.03, 228)


def magick(*args, pixels=None):
    return subprocess.run(
        ["magick", *map(str, args)], input=pixels, stdout=subprocess.PIPE, check=True,
    ).stdout


def read(path):
    width, height = map(int, magick("identify", "-format", "%w %h", path).split())
    pixels = magick(path, "-alpha", "off", "-depth", 8, "RGB:-")
    return np.frombuffer(pixels, np.uint8).reshape(height, width, 3).astype(np.float32)


def write(values, path, channel):
    height, width = values.shape[:2]
    output = str(path)
    if path.suffix == ".png":
        output = ("PNG8:" if channel == "gray" else "PNG24:") + output
    options = ["-sampling-factor", "4:4:4", "-quality", "93"] if path.suffix == ".jpg" else []
    pixels = np.clip(values, 0, 255).round().astype(np.uint8).tobytes()
    magick("-size", f"{width}x{height}", "-depth", 8, f"{channel}:-", "-strip", *options, output,
           pixels=pixels)


def roughness(image, matte):
    luminance = image @ LUMINANCE
    return np.clip(matte - (luminance - luminance.mean()) * 0.28, 175, 251)


def normals(height, relief):
    dx = np.roll(height, 1, 1) - np.roll(height, -1, 1)
    dy = np.roll(height, -1, 0) - np.roll(height, 1, 0)
    direction = np.stack((dx * relief, dy * relief, np.ones_like(dx)), axis=2)
    direction /= np.linalg.norm(direction, axis=2, keepdims=True)
    return direction * 127.5 + 127.5


def smooth(height, step):
    for axis in (0, 1):
        height = (np.roll(height, step, axis) + 2 * height + np.roll(height, -step, axis)) / 4
    return height


def bake_hud_stone(materials):
    height = smooth(read(materials / "Strata.jpg") @ LUMINANCE / 255, 1)
    peaks = height - smooth(height, 7)
    bright = np.clip((height - 0.575) / 0.10, 0, 1)
    grains = np.clip((peaks - 0.020) / 0.052, 0, 1)
    quartz = bright * grains
    quartz = quartz * quartz * (3 - 2 * quartz)
    matte = 0.92 - 0.055 * height - 0.27 * quartz
    write(normals(height, 0.90), materials / "HUDStoneNormal.png", "RGB")
    write(255 * matte, materials / "HUDStoneRoughness.png", "gray")


def main():
    default = Path(__file__).resolve().parents[2] / "Apps/UltimateLemmingsVision/Sources/Materials"
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("materials", type=Path, nargs="?", default=default)
    args = parser.parse_args()
    for name, matte in ROUGHNESS.items():
        image = read(args.materials / f"{name}.jpg")
        write(roughness(image, matte), args.materials / f"{name}Roughness.png", "gray")

    clay = read(args.materials / "Clay.jpg")
    dye, grain, relief, matte = STRATA
    luminance = clay @ LUMINANCE
    contrast = luminance - luminance.mean()
    tint = clay - clay.mean(axis=(0, 1)) - contrast[:, :, None]
    write(np.array(dye) + grain * contrast[:, :, None] + 0.56 * tint, args.materials / "Strata.jpg", "RGB")
    write(normals(luminance / 255, relief), args.materials / "StrataNormal.png", "RGB")
    write(roughness(clay, matte), args.materials / "StrataRoughness.png", "gray")
    bake_hud_stone(args.materials)


if __name__ == "__main__":
    main()
