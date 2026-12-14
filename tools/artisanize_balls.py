#!/usr/bin/env python3
"""Turn the game's plastic Poké Ball artwork into handmade Critter Cells.

The silhouettes, frame layout, sheet sizes and alpha are preserved. Every ball
sheet/icon is retextured with linen, stitched cloth, burlap and dark thread so
they read as hand-sewn artisanal cells instead of glossy plastic balls.

Outputs are written in place (the repository history keeps the originals):
  graphics/ball/**
  graphics/interface/ball*.png
  graphics/interface/battle/ball*.png
  graphics/interface/hall_of_fame/ball.png
  graphics/characters/*pokeball*.png
  graphics/particles/fx_pokeball.png
  graphics/pictures/*ball*.png
  graphics/transitions/pokeball*.png
"""

from __future__ import annotations

from pathlib import Path

import numpy as np
from PIL import Image, ImageDraw

ROOT = Path(__file__).resolve().parent.parent

BALL_DIR = ROOT / "graphics" / "ball"
EXTRA_GLOBS = [
    "graphics/interface/ball*.png",
    "graphics/interface/battle/ball_dead.png",
    "graphics/interface/battle/ball_normal.png",
    "graphics/interface/battle/ball_null.png",
    "graphics/interface/battle/ball_sick.png",
    "graphics/interface/hall_of_fame/ball.png",
    "graphics/characters/*pokeball*.png",
    "graphics/characters/pokeballs*.png",
    "graphics/particles/fx_pokeball.png",
    "graphics/pictures/*ball*.png",
    "graphics/transitions/pokeball*.png",
]

RED_LEVELS = np.array([
    (108, 48, 34), (132, 62, 44), (156, 82, 58), (178, 106, 76), (198, 132, 98),
], dtype=np.int16)
LINEN_LEVELS = np.array([
    (196, 178, 146), (214, 198, 166), (228, 214, 184), (240, 228, 202), (250, 242, 220),
], dtype=np.int16)
BURLAP_LEVELS = np.array([
    (104, 84, 60), (126, 104, 76), (148, 124, 94), (168, 144, 112),
], dtype=np.int16)
THREAD = np.array((228, 210, 172), dtype=np.int16)
THREAD_DARK = np.array((168, 136, 92), dtype=np.int16)
INK = np.array((48, 32, 22), dtype=np.int16)
BRASS = np.array((196, 158, 88), dtype=np.int16)
BRASS_LIGHT = np.array((230, 198, 128), dtype=np.int16)


def levels(value: np.ndarray, palette: np.ndarray, low: float, high: float) -> np.ndarray:
    ratio = np.clip((value - low) / max(1.0, high - low), 0, 0.999)
    indices = (ratio * palette.shape[0]).astype(np.int32)
    return palette[indices]


def artisanize(image: Image.Image) -> Image.Image:
    source = np.array(image.convert("RGBA"), dtype=np.int16)
    red, green, blue, alpha = (source[..., index] for index in range(4))
    maximum = np.maximum(np.maximum(red, green), blue)
    minimum = np.minimum(np.minimum(red, green), blue)
    chroma = maximum - minimum
    brightness = (red + green + blue) / 3.0
    yy, xx = np.indices(alpha.shape)

    red_mask = (alpha > 0) & (red > 70) & (red > green + 22) & (red > blue + 18)
    light_mask = (~red_mask) & (alpha > 0) & (chroma < 34) & (brightness > 108)
    gray_mask = (~red_mask) & (~light_mask) & (alpha > 0) & (chroma < 42) & (brightness >= 58)
    dark_mask = (~red_mask) & (~light_mask) & (~gray_mask) & (alpha > 0) & (brightness < 58)

    result = source.copy()

    # Cloth for the red half: matte terracotta with irregular hand-dyed patches.
    red_colors = levels(brightness, RED_LEVELS, 40, 190)
    patch = ((xx * 13 + yy * 7) % 19) < 2
    red_colors[patch] = np.clip(red_colors[patch] + 14, 0, 255)
    weave = ((xx // 2 + yy // 2) % 5) == 0
    red_colors[weave] = np.clip(red_colors[weave] - 16, 0, 255)
    result[red_mask, :3] = red_colors[red_mask]

    # Linen for the light half, with visible woven fibres.
    linen = levels(brightness, LINEN_LEVELS, 90, 250)
    linen_weave = ((xx + yy) % 6) == 0
    linen[linen_weave] = np.clip(linen[linen_weave] - 10, 0, 255)
    result[light_mask, :3] = linen[light_mask]

    # Burlap/wood for metallic greys.
    burlap = levels(brightness, BURLAP_LEVELS, 50, 160)
    result[gray_mask, :3] = burlap[gray_mask]

    # Dark seams become dark thread.
    ink = levels(brightness, np.array([(38, 26, 18), (58, 40, 28)], dtype=np.int16), 10, 58)
    result[dark_mask, :3] = ink[dark_mask]

    # Great/Ultra/Master and other variants: map saturated plastic colours to
    # desaturated cloth dyes while keeping their hue identity.
    colored_mask = (~red_mask) & (~light_mask) & (~gray_mask) & (~dark_mask) & (alpha > 0) & (chroma > 45)
    if colored_mask.any():
        rf = red.astype(np.float32)
        gf = green.astype(np.float32)
        bf = blue.astype(np.float32)
        delta = np.maximum(chroma.astype(np.float32), 1.0)
        hue = np.where(maximum == red, ((gf - bf) / delta) % 6,
                       np.where(maximum == green, ((bf - rf) / delta) + 2, ((rf - gf) / delta) + 4)) * 60
        hue = hue % 360
        ramps = [
            np.array([(148, 82, 80), (172, 106, 102), (196, 132, 126)], dtype=np.int16),   # rose
            np.array([(144, 110, 58), (170, 136, 74), (196, 162, 94)], dtype=np.int16),   # ochre
            np.array([(74, 92, 58), (96, 114, 72), (120, 138, 92)], dtype=np.int16),      # moss
            np.array([(66, 72, 88), (86, 92, 108), (108, 114, 130)], dtype=np.int16),     # indigo
            np.array([(94, 66, 90), (116, 86, 110), (138, 108, 130)], dtype=np.int16),    # plum
        ]
        ramp_id = np.select(
            [(hue < 30) | (hue >= 330), hue < 75, hue < 165, hue < 265],
            [0, 1, 2, 3], default=4
        )
        level = ((np.clip((brightness - 30) / 210, 0, 0.999)) * 3).astype(np.int32).clip(0, 2)
        picked = np.zeros(source.shape[:2] + (3,), dtype=np.int16)
        for index, ramp in enumerate(ramps):
            mask = colored_mask & (ramp_id == index)
            picked[mask] = ramp[level[mask]]
        weave = ((xx // 2 + yy // 2) % 5) == 0
        picked[weave] = np.clip(picked[weave] - 12, 0, 255)
        result[colored_mask, :3] = picked[colored_mask]

    # Dashed stitching just inside the silhouette.
    body = red_mask | light_mask | gray_mask | colored_mask
    edge = body & ~(np.roll(body, 1, 0) & np.roll(body, -1, 0) &
                    np.roll(body, 1, 1) & np.roll(body, -1, 1))
    stitch = edge & (((xx + yy) % 8) < 2)
    result[stitch, :3] = THREAD
    # Cross stitches on the cloth half.
    crosses = red_mask & ((xx % 8) == 2) & ((yy % 8) == 2)
    result[crosses, :3] = THREAD_DARK
    # Occasional hand-repair patch on the red cloth.
    patch_zone = red_mask & (((xx * 5 + yy * 3) % 61) < 4)
    result[patch_zone, :3] = np.clip(red_colors[patch_zone] + 26, 0, 255)

    output = Image.fromarray(result.astype(np.uint8), mode="RGBA")
    add_brass_clasp(output)
    return output


def add_brass_clasp(image: Image.Image) -> None:
    """Add a small brass clasp to full 64x64 ball animation frames."""
    if image.width != 64 or image.height % 64 != 0:
        return
    array = np.array(image, dtype=np.uint8)
    draw = ImageDraw.Draw(image, "RGBA")
    for frame in range(image.height // 64):
        block = array[frame * 64:(frame + 1) * 64]
        red = (block[..., 0] > 90) & (block[..., 0] > block[..., 1] + 25)
        count = int(red.sum())
        if count < 160:
            continue
        ys, xs = np.nonzero(red)
        cx = int(xs.mean())
        cy = int(ys.mean())
        if not (4 <= cx <= 59 and 4 <= cy <= 59):
            continue
        top = frame * 64
        draw.rectangle([cx - 2, top + cy - 2, cx + 2, top + cy + 2], fill=tuple(INK))
        draw.rectangle([cx - 1, top + cy - 1, cx + 1, top + cy + 1], fill=tuple(BRASS))
        draw.point((cx, top + cy), fill=tuple(BRASS_LIGHT))


def collect() -> list[Path]:
    paths = sorted(BALL_DIR.rglob("*.png"))
    for pattern in EXTRA_GLOBS:
        paths.extend(sorted(ROOT.glob(pattern)))
    unique = []
    seen = set()
    for path in paths:
        key = path.resolve()
        if key in seen:
            continue
        seen.add(key)
        if path.exists():
            unique.append(path)
    return unique


def main() -> None:
    paths = collect()
    for path in paths:
        with Image.open(path) as image:
            artisanized = artisanize(image)
        artisanized.save(path)
    print(f"Artisanized {len(paths)} ball images.")


if __name__ == "__main__":
    main()
