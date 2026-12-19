"""Pack four square swatches into tileable colour and tangent-space normal maps."""
import argparse
from pathlib import Path
import subprocess

import numpy as np


# sRGB dye colours for the generated materials. Normal maps use the source swatches.
ALBEDO = {
    "Clay": ((172, 83, 50), 0.79),
    "Moss": ((113, 122, 57), 0.96),
    "Twill": ((39, 57, 184), 1.16),
    "Sandstone": ((196, 145, 85), 1.12),
    "FaceCotton": ((247, 191, 142), 0.78),
    "OliveYarn": ((98, 169, 31), 1.18),
    "BootLeather": ((143, 90, 51), 1.05),
    "TrouserCotton": ((54, 56, 163), 1.02),
}


def albedo_pixels(image, name):
    target, grain = ALBEDO[name]
    luminance = image @ np.array([0.2126, 0.7152, 0.0722])
    detail = (luminance - luminance.mean())[:, :, None]
    chroma = image - image.mean(axis=(0, 1)) - detail
    return np.clip(target + grain * detail + 0.37 * chroma, 0, 255).round().astype(np.uint8)


def magick(*args, pixels=None):
    return subprocess.run(
        ["magick", *map(str, args)], input=pixels, check=True, stdout=subprocess.PIPE
    ).stdout


def tile(image, width):
    weight = (0.5 + 0.5 * np.cos(np.linspace(0, np.pi, width))) * 0.5
    weight = weight[None, :, None]
    for axis in (1, 0):
        aligned = image.swapaxes(axis, 1)
        edge = aligned[:, :width, :].copy()
        opposite = aligned[:, -width:, :][:, ::-1, :].copy()
        aligned[:, :width, :] = edge * (1 - weight) + opposite * weight
        aligned[:, -width:, :] = (opposite * (1 - weight) + edge * weight)[:, ::-1, :]
    return image


def normals(image, strength):
    luminance = image @ np.array([0.2126, 0.7152, 0.0722]) / 255
    dx = (np.roll(luminance, 1, axis=1) - np.roll(luminance, -1, axis=1)) * strength
    dy = (np.roll(luminance, -1, axis=0) - np.roll(luminance, 1, axis=0)) * strength
    direction = np.stack([dx, dy, np.ones_like(dx)], axis=2)
    direction /= np.linalg.norm(direction, axis=2, keepdims=True)
    return (direction * 127.5 + 127.5).round().astype(np.uint8)


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("atlas", type=Path)
    parser.add_argument("output", type=Path)
    parser.add_argument("--set", choices=("terrain", "puppet"), default="terrain")
    args = parser.parse_args()
    width, height = map(int, magick("identify", "-format", "%w %h", args.atlas).split())
    if width != height or width < 512 or width % 2:
        parser.error("Use an even square atlas with four equal swatches.")
    block = width // 2
    trim = round(block * 0.06)
    extent = block - 2 * trim
    if args.set == "puppet":
        specs = (
            ("FaceCotton", 0, 0, 0.68),
            ("OliveYarn", 1, 0, 1.07),
            ("BootLeather", 0, 1, 1.85),
            ("TrouserCotton", 1, 1, 1.32),
        )
    else:
        specs = (
            ("Clay", 0, 0, 1.38),
            ("Moss", 1, 0, 1.57),
            ("Twill", 0, 1, 1.45),
            ("Sandstone", 1, 1, 2.6),
        )
    size = 512
    args.output.mkdir(parents=True, exist_ok=True)
    for name, column, row, strength in specs:
        crop = f"{extent}x{extent}+{column * block + trim}+{row * block + trim}"
        rgb = magick(args.atlas, "-crop", crop, "+repage", "-resize", f"{size}x{size}!",
                     "-alpha", "off", "-depth", 8, "RGB:-")
        image = np.frombuffer(rgb, np.uint8).reshape(size, size, 3).astype(np.float32)
        if name == "FaceCotton":
            target = np.array([191, 149, 106])
            image = np.clip(target + (image - image.mean(axis=(0, 1))) * 0.34, 0, 255)
        image = tile(image, 24 if name in ("Twill", "FaceCotton", "OliveYarn") else 54)
        albedo = albedo_pixels(image, name)
        magick("-size", f"{size}x{size}", "-depth", 8, "RGB:-", "-strip", "-quality", 91,
               args.output / f"{name}.jpg", pixels=albedo.tobytes())
        magick("-size", f"{size}x{size}", "-depth", 8, "RGB:-", "-strip", "PNG24:" +
               str(args.output / f"{name}Normal.png"), pixels=normals(image, strength).tobytes())


if __name__ == "__main__":
    main()
