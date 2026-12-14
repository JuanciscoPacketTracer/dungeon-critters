#!/usr/bin/env python3
"""Recolor PSDK's standalone interface art into the pixel-art book palette.

The originals are kept untouched. For every whitelisted asset this script writes
a copy under graphics/interface/book/assets/<same relative path> using a fixed
16-colour book palette (leather, ink, gold, parchment, wax red), so the bag,
options, load/save, party and summary screens stop looking like modern flat UI
while keeping their exact dimensions and layout.
"""

from __future__ import annotations

from pathlib import Path

from PIL import Image, ImageDraw

ROOT = Path(__file__).resolve().parent.parent
SOURCE = ROOT / "graphics" / "interface"
TARGET = SOURCE / "book" / "assets"

# Fixed old-book palette. Index 0 is transparent.
PALETTE = [
    (0, 0, 0, 0),
    (35, 20, 12, 255),
    (55, 33, 20, 255),
    (86, 33, 27, 255),
    (112, 46, 37, 255),
    (188, 148, 82, 255),
    (222, 186, 116, 255),
    (238, 224, 190, 255),
    (247, 236, 207, 255),
    (216, 198, 160, 255),
    (196, 174, 134, 255),
    (52, 35, 22, 255),
    (96, 72, 46, 255),
    (132, 39, 29, 255),
    (172, 64, 48, 255),
]

LOAD_ASSETS = [
    "box_corrupted", "box_main", "box_new", "cursor_corrupted_new", "cursor_main",
    "frame_load", "frame_save",
]
BAG_ASSETS = [
    "arrow", "arrow_choice", "bag", "bag_girl", "button_list", "button_scroll",
    "icon_fav", "num_x", "overlay_en", "overlay_fr", "pockets_active",
    "pockets_inactive", "scroll", "search_bar", "selec_button", "win_info_compact",
    "win_info_wide", "win_pocket",
]
OPTIONS_ASSETS = ["arrow", "description", "frame", "option"]
TEAM_ASSETS = [
    "but_choice", "but_object", "but_party", "but_partyen", "buttons", "cursors",
    "dark1", "dark2", "dark3", "dark4", "dark5", "dark6", "frameen", "framefr",
    "item", "key_short", "key_shortred", "select_button", "win_txt",
]
TCARD_ASSETS = ["button_background"]
SUMMARY_ASSETS = [
    "arrow_down", "arrow_up", "button_hub", "contest", "fond", "memo",
    "move_selector", "moves", "remind", "remind_selector", "ribbon_selector",
    "ribbons", "stats", "title_ribbon_selector",
]

# Assets that receive a hard ink/gold border because they are rectangular panels.
BORDERED = {
    "load/box_main", "load/box_new", "load/box_corrupted",
    "bag/win_pocket", "bag/win_info_compact", "bag/win_info_wide",
    "bag/button_list", "bag/scroll", "bag/search_bar",
    "options/description", "options/option",
}
# Horizontal bars: gold line above and below the opaque area.
BARS = {
    "load/frame_load", "load/frame_save", "bag/overlay_en", "bag/overlay_fr",
    "options/frame", "tcard/button_background",
}

# Assets deliberately left with their original colors.
SKIP = {
    "team/fond", "team/hpbars",
    "bag/selec_compact_shadow", "bag/selec_wide_shadow",
    "load/shadow_save",
}


def nearest_two(pixel: tuple[int, int, int]) -> tuple[tuple[int, ...], tuple[int, ...], float]:
    best = None
    second = None
    for color in PALETTE[1:]:
        distance = (pixel[0] - color[0]) ** 2 + (pixel[1] - color[1]) ** 2 + (pixel[2] - color[2]) ** 2
        if best is None or distance < best[0]:
            second = best
            best = (distance, color)
        elif second is None or distance < second[0]:
            second = (distance, color)
    assert best and second
    return best[1], second[1], best[0]


def mapped_path(relative: str) -> Path:
    return TARGET / f"{relative}.png"


def recolor(relative: str) -> Image.Image:
    source = Image.open(SOURCE / f"{relative}.png").convert("RGBA")
    output = source.copy()
    pixels = output.load()
    bayer = [[0, 8, 2, 10], [12, 4, 14, 6], [3, 11, 1, 9], [15, 7, 13, 5]]
    for y in range(output.height):
        for x in range(output.width):
            red, green, blue, alpha = pixels[x, y]
            if alpha == 0:
                continue
            nearest, second, distance = nearest_two((red, green, blue))
            # Ordered dithering only where the source has a lot of shades:
            # keeps small icons and text readable instead of noisy.
            if distance > 2200 and (bayer[y % 4][x % 4] * 17) > 110:
                nearest = second
            pixels[x, y] = (nearest[0], nearest[1], nearest[2], alpha)
    return output


def add_panel_border(image: Image.Image) -> None:
    bbox = image.getbbox()
    if not bbox:
        return
    x0, y0, x1, y1 = bbox
    draw = ImageDraw.Draw(image, "RGBA")
    draw.rectangle([x0, y0, x1 - 1, y1 - 1], outline=(52, 35, 22, 255))
    if x1 - x0 > 4 and y1 - y0 > 4:
        draw.rectangle([x0 + 1, y0 + 1, x1 - 2, y1 - 2], outline=(188, 148, 82, 255))


def add_bar_lines(image: Image.Image) -> None:
    bbox = image.getbbox()
    if not bbox:
        return
    x0, y0, x1, y1 = bbox
    draw = ImageDraw.Draw(image, "RGBA")
    draw.line([x0, y0, x1 - 1, y0], fill=(188, 148, 82, 255))
    draw.line([x0, y1 - 1, x1 - 1, y1 - 1], fill=(188, 148, 82, 255))


def dark_panel(width: int, height: int, header: int = 0) -> Image.Image:
    """Dark leather panel used where white engine text must stay readable."""
    image = Image.new("RGBA", (width, height), (0, 0, 0, 0))
    draw = ImageDraw.Draw(image, "RGBA")
    draw.rectangle([0, 0, width - 1, height - 1], fill=(55, 33, 20, 255))
    for y in range(2, height - 2):
        for x in range(2, width - 2):
            if ((x // 2) + (y // 2)) % 2 == 0:
                draw.point((x, y), fill=(60, 37, 23, 255))
    if header:
        draw.rectangle([1, 1, width - 2, header], fill=(86, 33, 27, 255))
        draw.line([1, header, width - 2, header], fill=(188, 148, 82, 255))
    draw.rectangle([0, 0, width - 1, height - 1], outline=(52, 35, 22, 255))
    draw.rectangle([1, 1, width - 2, height - 2], outline=(188, 148, 82, 255))
    return image


def main() -> None:
    groups = {
        "load": LOAD_ASSETS,
        "bag": BAG_ASSETS,
        "options": OPTIONS_ASSETS,
        "team": TEAM_ASSETS,
        "summary": SUMMARY_ASSETS,
        "tcard": TCARD_ASSETS,
    }
    count = 0
    for directory, names in groups.items():
        for name in names:
            relative = f"{directory}/{name}"
            if relative in SKIP:
                continue
            source = SOURCE / f"{relative}.png"
            if not source.exists():
                print("missing", relative)
                continue
            if relative == "options/description":
                original = Image.open(source)
                image = dark_panel(original.width, original.height, header=20)
            elif relative == "options/option":
                original = Image.open(source)
                image = dark_panel(original.width, original.height)
            else:
                image = recolor(relative)
            if relative in BORDERED:
                add_panel_border(image)
            if relative in BARS:
                add_bar_lines(image)
            destination = mapped_path(relative)
            destination.parent.mkdir(parents=True, exist_ok=True)
            image.save(destination)
            count += 1
    # Quest and crafting keep their layout but are recolored to the book palette.
    for directory in ("quest", "crafting"):
        for source in sorted((SOURCE / directory).glob("*.png")):
            relative = f"{directory}/{source.stem}"
            image = recolor(relative)
            destination = mapped_path(relative)
            destination.parent.mkdir(parents=True, exist_ok=True)
            image.save(destination)
            count += 1
    print(f"Bookified {count} standalone interface assets.")


if __name__ == "__main__":
    main()
