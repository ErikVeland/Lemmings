"""Bake Clay Cut surface swatches into seamless runtime material maps."""
import argparse
from pathlib import Path
import subprocess

import numpy as np

SIZE = 512
LUMINANCE = np.array([0.2126, 0.7152, 0.0722], dtype=np.float32)
SWATCHES = {
    "Clay": (0, 0, (165, 84, 53), 0.96, 1.45, 232),
    "Moss": (1, 0, (116, 111, 64), 0.80, 1.26, 240),
    "Twill": (0, 1, (51, 68, 100), 0.82, 0.75, 224),
    "OliveYarn": (1, 1, (119, 109, 65), 0.94, 0.87, 236),
    "Strata": (0, 0, (184, 133, 83), 0.73, 1.03, 228),
}


def magick(*args, pixels=None):
    return subprocess.run(
        ["magick", *map(str, args)], input=pixels, stdout=subprocess.PIPE, check=True,
    ).stdout


def tile(image, gutter):
    weights = (0.25 + 0.25 * np.cos(np.linspace(0, np.pi, gutter)))[None, :, None]
    for axis in (1, 0):
        aligned = image.swapaxes(axis, 1)
        near = aligned[:, :gutter].copy()
        far = aligned[:, -gutter:][:, ::-1].copy()
        aligned[:, :gutter] = near * (1 - weights) + far * weights
        aligned[:, -gutter:] = (far * (1 - weights) + near * weights)[:, ::-1]
    return image


def encode(values):
    return np.clip(values, 0, 255).round().astype(np.uint8)


def write_map(pixels, path, channel):
    output = str(path)
    if path.suffix == ".png":
        encoding = "PNG8" if channel == "gray" else "PNG24"
        output = f"{encoding}:{path}"
    options = ["-sampling-factor", "4:4:4", "-quality", "93"] if path.suffix == ".jpg" else []
    magick("-size", f"{SIZE}x{SIZE}", "-depth", 8, f"{channel}:-", "-strip", *options, output,
           pixels=encode(pixels).tobytes())


def bake(image, output, name, dye, grain, relief, matte):
    luminance = image @ LUMINANCE
    contrast = luminance - luminance.mean()
    tint = image - image.mean(axis=(0, 1)) - contrast[:, :, None]
    albedo = np.array(dye) + grain * contrast[:, :, None] + 0.56 * tint
    write_map(albedo, output / f"{name}.jpg", "RGB")

    height = luminance / 255
    dx = np.roll(height, 1, 1) - np.roll(height, -1, 1)
    dy = np.roll(height, -1, 0) - np.roll(height, 1, 0)
    normal = np.stack((dx * relief, dy * relief, np.ones_like(dx)), axis=2)
    normal /= np.linalg.norm(normal, axis=2, keepdims=True)
    write_map(normal * 127.5 + 127.5, output / f"{name}Normal.png", "RGB")
    write_map(np.clip(matte - contrast * 0.28, 175, 251), output / f"{name}Roughness.png", "gray")


def main():
    directory = Path(__file__).resolve().parent
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--atlas", type=Path, default=directory / "ArtSources/ClayCutSurfaceAtlas.jpg")
    parser.add_argument("--output", type=Path, default=directory.parents[1] / "Apps/ClayCutVision/Sources/Materials")
    args = parser.parse_args()
    width, height = map(int, magick("identify", "-format", "%w %h", args.atlas).split())
    if width != height or width < 512 or width % 2:
        parser.error("Use an even square atlas with four equal swatches.")
    extent = width // 2
    inset = round(extent * 0.065)
    width = extent - 2 * inset
    args.output.mkdir(parents=True, exist_ok=True)
    for name, (column, row, dye, grain, relief, matte) in SWATCHES.items():
        crop = f"{width}x{width}+{column * extent + inset}+{row * extent + inset}"
        pixels = magick(args.atlas, "-crop", crop, "+repage", "-resize", f"{SIZE}x{SIZE}!",
                        "-alpha", "off", "-depth", 8, "RGB:-")
        image = np.frombuffer(pixels, np.uint8).reshape(SIZE, SIZE, 3).astype(np.float32)
        bake(tile(image, 44), args.output, name, dye, grain, relief, matte)


if __name__ == "__main__":
    main()
