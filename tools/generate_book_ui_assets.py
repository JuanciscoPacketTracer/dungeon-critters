#!/usr/bin/env python3
"""Generate original *pixel art* book UI assets for Dungeon Critters.

Everything is drawn at the native 320x240 resolution with hard pixels (no
antialiasing, no supersampling) and a small palette. Art is original; fonts are
SIL OFL pixel fonts in Fonts/. The script is deterministic.

Outputs:
  graphics/interface/book/open_book.png       320x240 full-screen book
  graphics/interface/book/screen_frame.png    320x240 transparent book frame
  graphics/interface/book/divider.png         160x10 ink flourish
  graphics/interface/book/ribbon_cursor.png   10x16 bookmark cursor
  graphics/interface/book/seal.png            16x16 wax seal
  graphics/interface/book/quest_note.png      128x60 pinned note
  graphics/interface/book/menu_button.png     116x20 parchment tab
  graphics/interface/book/tcard_panel.png     320x240 trainer certificate
  graphics/windowskins/book_page.png          24x24 nine-patch frame
  graphics/interface/menu_icons_book.png      46x264 menu icon sheet
  docs/book-ui-*.png                          2x previews
"""

from __future__ import annotations

import random
from pathlib import Path

from PIL import Image, ImageDraw, ImageFont

ROOT = Path(__file__).resolve().parent.parent
BOOK_DIR = ROOT / "graphics" / "interface" / "book"
WINDOW_DIR = ROOT / "graphics" / "windowskins"
DOCS = ROOT / "docs"
for directory in (BOOK_DIR, WINDOW_DIR, DOCS):
    directory.mkdir(parents=True, exist_ok=True)

PIXEL_BODY = ROOT / "Fonts" / "PixelifySans.ttf"
PIXEL_HEADING = ROOT / "Fonts" / "Jacquard24-Regular.ttf"
PIXEL_HEADING_SMALL = ROOT / "Fonts" / "Jacquard12-Regular.ttf"

# 12-colour pixel palette.
LEATHER_DARK = (35, 20, 12, 255)
LEATHER = (55, 33, 20, 255)
COVER = (86, 33, 27, 255)
COVER_LIGHT = (112, 46, 37, 255)
GOLD = (188, 148, 82, 255)
GOLD_LIGHT = (222, 186, 116, 255)
PARCHMENT = (238, 224, 190, 255)
PARCHMENT_LIGHT = (247, 236, 207, 255)
PARCHMENT_DARK = (216, 198, 160, 255)
PARCHMENT_SHADE = (196, 174, 134, 255)
INK = (52, 35, 22, 255)
INK_SOFT = (96, 72, 46, 255)
RED = (132, 39, 29, 255)
RED_LIGHT = (172, 64, 48, 255)

RNG = random.Random(20261213)


def px(draw: ImageDraw.ImageDraw, x: int, y: int, color: tuple[int, ...]) -> None:
    draw.point((x, y), fill=color)


def rect(draw: ImageDraw.ImageDraw, x0: int, y0: int, x1: int, y1: int,
         color: tuple[int, ...]) -> None:
    draw.rectangle([x0, y0, x1, y1], fill=color)


def outline(draw: ImageDraw.ImageDraw, x0: int, y0: int, x1: int, y1: int,
            color: tuple[int, ...]) -> None:
    draw.rectangle([x0, y0, x1, y1], outline=color, width=1)


def dither(img: Image.Image, x0: int, y0: int, x1: int, y1: int,
           color_a: tuple[int, ...], color_b: tuple[int, ...], step: int = 2) -> None:
    draw = ImageDraw.Draw(img, "RGBA")
    for y in range(y0, y1 + 1):
        for x in range(x0, x1 + 1):
            draw.point((x, y), fill=color_a if ((x // step) + (y // step)) % 2 == 0 else color_b)


def speckle(img: Image.Image, x0: int, y0: int, x1: int, y1: int,
            color: tuple[int, ...], count: int, seed: int) -> None:
    rng = random.Random(seed)
    draw = ImageDraw.Draw(img, "RGBA")
    for _ in range(count):
        x = rng.randint(x0, x1)
        y = rng.randint(y0, y1)
        draw.point((x, y), fill=color)


def pixel_text(img: Image.Image, position: tuple[int, int], text: str,
               font: ImageFont.FreeTypeFont, color: tuple[int, ...]) -> None:
    """Draw text with hard (thresholded) pixel edges."""
    mask = Image.new("L", img.size, 0)
    ImageDraw.Draw(mask).text(position, text, font=font, fill=255)
    mask = mask.point(lambda value: 255 if value >= 160 else 0)
    img.paste(Image.new("RGBA", img.size, color), (0, 0), mask)


def parchment_fill(img: Image.Image, x0: int, y0: int, x1: int, y1: int) -> None:
    dither(img, x0, y0, x1, y1, PARCHMENT, PARCHMENT_LIGHT, 4)
    speckle(img, x0, y0, x1, y1, PARCHMENT_DARK, max(2, (x1 - x0) * (y1 - y0) // 420), 7)
    speckle(img, x0, y0, x1, y1, PARCHMENT_SHADE, max(1, (x1 - x0) * (y1 - y0) // 1400), 11)


def make_open_book() -> Image.Image:
    img = Image.new("RGBA", (320, 240), LEATHER_DARK)
    draw = ImageDraw.Draw(img, "RGBA")
    dither(img, 0, 0, 319, 239, LEATHER_DARK, LEATHER, 4)
    outline(draw, 2, 2, 317, 237, INK)
    rect(draw, 3, 3, 316, 236, COVER)
    dither(img, 4, 4, 315, 235, COVER, COVER_LIGHT, 8)
    outline(draw, 6, 6, 313, 233, GOLD)
    outline(draw, 9, 9, 310, 230, GOLD_LIGHT)

    # Page block: stacked edges on the left and bottom.
    rect(draw, 20, 14, 302, 226, PARCHMENT_SHADE)
    for offset in range(4):
        outline(draw, 18 + offset, 12 + offset, 304 - offset, 224 + offset, PARCHMENT_DARK)
    page = [22, 16, 298, 222]
    rect(draw, *page, PARCHMENT)
    parchment_fill(img, page[0], page[1], page[2], page[3])
    outline(draw, page[0], page[1], page[2], page[3], INK)
    # Binding shadow on the left edge.
    for x in range(page[0], page[0] + 8):
        shade = (196, 174, 134, 255) if x % 2 else (208, 188, 150, 255)
        draw.line([x, page[1] + 1, x, page[3] - 1], fill=shade)
    # Ruled frame and corner ornaments.
    outline(draw, 34, 28, 286, 210, GOLD)
    outline(draw, 36, 30, 284, 208, PARCHMENT_SHADE)
    for cx, cy, fx, fy in ((38, 32, 1, 1), (282, 32, -1, 1), (38, 206, 1, -1), (282, 206, -1, -1)):
        for i in range(6):
            px(draw, cx + fx * i, cy, GOLD)
            px(draw, cx, cy + fy * i, GOLD)
        px(draw, cx + fx * 3, cy + fy * 3, COVER)
        px(draw, cx + fx * 4, cy + fy * 4, GOLD)
        px(draw, cx + fx * 6, cy + fy * 1, GOLD)
        px(draw, cx + fx * 1, cy + fy * 6, GOLD)
    # Top-centre ornament.
    for x in range(140, 180):
        if x % 2 == 0:
            px(draw, x, 20, GOLD)
    rect(draw, 158, 18, 162, 22, GOLD)
    px(draw, 159, 19, GOLD_LIGHT)
    # Red bookmark on the right.
    rect(draw, 268, 10, 277, 58, RED)
    rect(draw, 268, 10, 270, 58, RED_LIGHT)
    outline(draw, 268, 10, 277, 58, INK)
    draw.polygon([(268, 58), (277, 58), (272, 64)], fill=RED)
    # Aging: stains and holes.
    speckle(img, page[0] + 6, page[1] + 6, page[2] - 6, page[3] - 6, PARCHMENT_DARK, 110, 21)
    for _ in range(5):
        x = RNG.randint(page[0] + 20, page[2] - 20)
        y = RNG.randint(page[1] + 20, page[3] - 20)
        rect(draw, x, y, x + 3, y + 2, PARCHMENT_SHADE)
        px(draw, x + 1, y + 1, PARCHMENT_DARK)
    return img


def make_screen_frame() -> Image.Image:
    img = Image.new("RGBA", (320, 240), (0, 0, 0, 0))
    draw = ImageDraw.Draw(img, "RGBA")
    outline(draw, 0, 0, 319, 239, INK)
    outline(draw, 1, 1, 318, 238, GOLD)
    for x, y, fx, fy in ((3, 3, 1, 1), (316, 3, -1, 1), (3, 236, 1, -1), (316, 236, -1, -1)):
        for i in range(10):
            px(draw, x + fx * i, y, GOLD_LIGHT)
            px(draw, x, y + fy * i, GOLD_LIGHT)
    # Notched corners: leave the corners as small book corners.
    for x, y, fx, fy in ((0, 0, 1, 1), (319, 0, -1, 1), (0, 239, 1, -1), (319, 239, -1, -1)):
        rect(draw, min(x, x + fx * 5), min(y, y + fy * 8), max(x, x + fx * 5), max(y, y + fy * 8), COVER)
        outline(draw, min(x, x + fx * 6), min(y, y + fy * 9), max(x, x + fx * 6), max(y, y + fy * 9), GOLD)
        px(draw, x + fx * 8, y + fy * 1, GOLD_LIGHT)
        px(draw, x + fx * 1, y + fy * 8, GOLD_LIGHT)
    return img


def make_windowskin() -> Image.Image:
    size = 24
    img = Image.new("RGBA", (size, size), (0, 0, 0, 0))
    draw = ImageDraw.Draw(img, "RGBA")
    rect(draw, 0, 0, 23, 23, PARCHMENT)
    dither(img, 1, 1, 22, 22, PARCHMENT, PARCHMENT_LIGHT, 4)
    outline(draw, 0, 0, 23, 23, INK)
    outline(draw, 1, 1, 22, 22, GOLD)
    outline(draw, 2, 2, 21, 21, PARCHMENT_SHADE)
    outline(draw, 8, 8, 15, 15, PARCHMENT_SHADE)
    # Corner pixels (fixed 8x8 corners).
    for cx, cy, fx, fy in ((2, 2, 1, 1), (21, 2, -1, 1), (2, 21, 1, -1), (21, 21, -1, -1)):
        px(draw, cx + fx, cy, GOLD_LIGHT)
        px(draw, cx, cy + fy, GOLD_LIGHT)
        px(draw, cx + fx * 3, cy + fy * 3, GOLD)
        px(draw, cx + fx * 4, cy + fy * 1, GOLD)
        px(draw, cx + fx * 1, cy + fy * 4, GOLD)
    # Centre tile (8x8 at 8,8) is a transparent parchment dither.
    dither(img, 8, 8, 15, 15, (238, 224, 190, 232), (247, 236, 207, 232), 2)
    return img


def make_divider() -> Image.Image:
    img = Image.new("RGBA", (160, 10), (0, 0, 0, 0))
    draw = ImageDraw.Draw(img, "RGBA")
    draw.line([4, 5, 155, 5], fill=GOLD)
    for x in range(4, 156):
        if x % 8 == 0:
            px(draw, x, 4, PARCHMENT_SHADE)
    rect(draw, 78, 2, 81, 7, GOLD)
    rect(draw, 79, 3, 80, 6, GOLD_LIGHT)
    px(draw, 76, 5, GOLD_LIGHT)
    px(draw, 83, 5, GOLD_LIGHT)
    for side in (-1, 1):
        cx = 80 + side * 22
        px(draw, cx, 3, GOLD)
        px(draw, cx, 7, GOLD)
        px(draw, cx + side, 2, GOLD)
        px(draw, cx + side, 8, GOLD)
    return img


def make_ribbon_cursor() -> Image.Image:
    img = Image.new("RGBA", (10, 16), (0, 0, 0, 0))
    draw = ImageDraw.Draw(img, "RGBA")
    rect(draw, 1, 0, 8, 12, RED)
    draw.line([1, 0, 1, 12], fill=RED_LIGHT)
    outline(draw, 1, 0, 8, 12, INK)
    draw.polygon([(1, 12), (4, 15), (6, 12)], fill=RED)
    draw.polygon([(6, 12), (8, 12), (6, 15)], fill=RED)
    px(draw, 4, 2, GOLD_LIGHT)
    return img


def make_seal() -> Image.Image:
    img = Image.new("RGBA", (16, 16), (0, 0, 0, 0))
    draw = ImageDraw.Draw(img, "RGBA")
    draw.ellipse([1, 1, 14, 14], fill=RED, outline=INK)
    draw.ellipse([3, 3, 12, 12], outline=RED_LIGHT)
    rect(draw, 6, 5, 9, 10, RED_LIGHT)
    px(draw, 6, 6, GOLD)
    px(draw, 9, 6, GOLD)
    px(draw, 7, 8, GOLD_LIGHT)
    px(draw, 8, 9, GOLD_LIGHT)
    return img


def make_quest_note() -> Image.Image:
    img = Image.new("RGBA", (168, 96), (0, 0, 0, 0))
    draw = ImageDraw.Draw(img, "RGBA")
    rect(draw, 2, 2, 165, 93, PARCHMENT)
    parchment_fill(img, 3, 3, 164, 92)
    outline(draw, 2, 2, 165, 93, INK)
    outline(draw, 4, 4, 163, 91, PARCHMENT_SHADE)
    # Torn edges.
    for y in range(2, 94, 6):
        px(draw, 2 + (y % 3), y, (0, 0, 0, 0))
    # Pinned wax dot.
    rect(draw, 82, 0, 85, 4, RED)
    px(draw, 83, 1, GOLD_LIGHT)
    # Ruled lines.
    draw.line([12, 78, 156, 78], fill=PARCHMENT_SHADE)
    draw.line([12, 85, 128, 85], fill=PARCHMENT_SHADE)
    return img


def make_menu_button() -> Image.Image:
    img = Image.new("RGBA", (116, 20), (0, 0, 0, 0))
    draw = ImageDraw.Draw(img, "RGBA")
    dither(img, 2, 2, 113, 17, (238, 224, 190, 150), (247, 236, 207, 150), 4)
    draw.line([4, 2, 112, 2], fill=(96, 72, 46, 140))
    draw.line([4, 17, 112, 17], fill=(96, 72, 46, 180))
    px(draw, 2, 9, RED)
    px(draw, 3, 9, RED_LIGHT)
    return img


def make_control_buttons() -> Image.Image:
    """2x2 control-button texture used by PSDK's GenericBase (149x39)."""
    img = Image.new("RGBA", (149, 39), (0, 0, 0, 0))
    draw = ImageDraw.Draw(img, "RGBA")
    cells = [(0, 0, 73, 18, LEATHER, GOLD), (75, 0, 148, 18, COVER, GOLD_LIGHT),
             (0, 20, 73, 38, LEATHER_DARK, PARCHMENT_SHADE), (75, 20, 148, 38, (66, 24, 20, 255), GOLD)]
    for x0, y0, x1, y1, fill, accent in cells:
        rect(draw, x0, y0, x1, y1, fill)
        dither(img, x0 + 1, y0 + 1, x1 - 1, y1 - 1, fill, (fill[0] + 12, fill[1] + 8, fill[2] + 5, 255), 3)
        outline(draw, x0, y0, x1, y1, INK)
        draw.line([x0 + 2, y0 + 2, x1 - 2, y0 + 2], fill=accent)
        draw.line([x0 + 2, y1 - 2, x1 - 2, y1 - 2], fill=accent)
        # Hand-stitched ends.
        for i in range(4):
            px(draw, x0 + 6 + i * 3, y0 + 6, accent)
            px(draw, x0 + 6 + i * 3, y1 - 6, accent)
    return img


def make_notebook_page() -> Image.Image:
    """Lined notebook page used by the quest menu."""
    img = Image.new("RGBA", (320, 240), (0, 0, 0, 0))
    draw = ImageDraw.Draw(img, "RGBA")
    rect(draw, 0, 0, 319, 239, LEATHER_DARK)
    dither(img, 0, 0, 319, 239, LEATHER, LEATHER_DARK, 4)
    rect(draw, 14, 6, 316, 234, PARCHMENT)
    parchment_fill(img, 15, 7, 315, 233)
    outline(draw, 14, 6, 316, 234, INK)
    outline(draw, 16, 8, 314, 232, GOLD)
    # Stitched spine on the left.
    rect(draw, 6, 14, 13, 226, COVER)
    for y in range(18, 224, 10):
        draw.line([8, y, 11, y], fill=GOLD_LIGHT)
        px(draw, 9, y + 2, INK)
    # Ruled lines and red margin.
    for y in range(30, 228, 12):
        draw.line([30, y, 304, y], fill=PARCHMENT_SHADE)
    draw.line([34, 12, 34, 228], fill=(150, 58, 46, 255))
    draw.line([36, 12, 36, 228], fill=(190, 96, 76, 255))
    # Coffee stain and corner wear.
    draw.ellipse([220, 160, 282, 212], outline=(178, 142, 98, 255))
    draw.ellipse([232, 170, 270, 200], outline=(196, 168, 122, 255))
    for y in range(6, 30, 4):
        px(draw, 316 - (y % 5), y, PARCHMENT_DARK)
    # Small ink doodle in the lower corner.
    for i in range(8):
        px(draw, 270 + i, 220 - i // 2, INK_SOFT)
    for i in range(5):
        px(draw, 268 + i, 221, INK_SOFT)
    return img


def make_crafting_bench() -> Image.Image:
    """Wooden crafting bench background used by the crafting menu."""
    img = Image.new("RGBA", (320, 240), LEATHER_DARK)
    draw = ImageDraw.Draw(img, "RGBA")
    wood = [(78, 48, 28, 255), (92, 58, 34, 255), (66, 40, 24, 255)]
    for index, y in enumerate(range(0, 240, 24)):
        rect(draw, 0, y, 319, y + 23, wood[index % 3])
        draw.line([0, y, 319, y], fill=(46, 28, 16, 255))
        for x in range(0, 320, 17):
            px(draw, x, y + 6 + (x % 5), (56, 34, 20, 255))
            px(draw, x + 3, y + 15 + (x % 7), (104, 68, 40, 255))
    # Leather working mat.
    rect(draw, 12, 34, 308, 224, (60, 38, 24, 255))
    dither(img, 13, 35, 307, 223, (60, 38, 24, 255), (68, 44, 28, 255), 3)
    outline(draw, 12, 34, 308, 224, INK)
    outline(draw, 14, 36, 306, 222, GOLD)
    for x in range(20, 302, 16):
        px(draw, x, 39, GOLD_LIGHT)
        px(draw, x, 219, GOLD_LIGHT)
    # Brass tacks at the corners.
    for cx, cy in ((18, 40), (302, 40), (18, 218), (302, 218)):
        rect(draw, cx - 2, cy - 2, cx + 2, cy + 2, GOLD)
        px(draw, cx, cy, GOLD_LIGHT)
        outline(draw, cx - 2, cy - 2, cx + 2, cy + 2, INK)
    # Simple tool silhouettes on the bench edges.
    for i in range(9):
        rect(draw, 20 + i, 10, 20 + i + 2, 24, INK_SOFT)
        px(draw, 20 + i, 10, PARCHMENT_SHADE)
    for i in range(10):
        px(draw, 286 + i, 12 + i // 2, INK)
        px(draw, 286 + i, 13 + i // 2, INK_SOFT)
    return img


def make_fade() -> Image.Image:
    return Image.new("RGBA", (320, 240), (0, 0, 0, 255))


def make_tcard_panel() -> Image.Image:
    img = Image.new("RGBA", (320, 240), (0, 0, 0, 0))
    draw = ImageDraw.Draw(img, "RGBA")
    rect(draw, 6, 6, 313, 233, PARCHMENT)
    parchment_fill(img, 7, 7, 312, 232)
    outline(draw, 6, 6, 313, 233, INK)
    outline(draw, 8, 8, 311, 231, GOLD)
    outline(draw, 10, 10, 309, 229, PARCHMENT_SHADE)
    # Badge sockets (2 columns x 4 rows, matching the engine layout).
    for index in range(8):
        x = 14 + (index % 2) * 48
        y = 30 + (index // 2) * 49
        rect(draw, x, y, x + 31, y + 31, PARCHMENT_DARK)
        outline(draw, x, y, x + 31, y + 31, INK_SOFT)
        px(draw, x + 2, y + 2, PARCHMENT_LIGHT)
    # Photo frame, name plate and data bars on the right.
    rect(draw, 198, 16, 300, 91, PARCHMENT_DARK)
    outline(draw, 198, 16, 300, 91, INK_SOFT)
    rect(draw, 198, 94, 300, 110, PARCHMENT_DARK)
    outline(draw, 198, 94, 300, 110, INK_SOFT)
    rect(draw, 198, 120, 300, 140, PARCHMENT_DARK)
    outline(draw, 198, 120, 300, 140, INK_SOFT)
    for y in (150, 182):
        rect(draw, 120, y, 300, y + 13, PARCHMENT_DARK)
        outline(draw, 120, y, 300, y + 13, INK_SOFT)
    # Corner ornaments.
    for cx, cy, fx, fy in ((12, 12, 1, 1), (307, 12, -1, 1), (12, 227, 1, -1), (307, 227, -1, -1)):
        for i in range(7):
            px(draw, cx + fx * i, cy, GOLD)
            px(draw, cx, cy + fy * i, GOLD)
        px(draw, cx + fx * 2, cy + fy * 2, COVER)
    return img


def draw_icon(sheet: Image.Image, row: int, selected: bool, ox: int = 0) -> None:
    """Draw one 23x22 icon into the given sheet cell."""
    cell = Image.new("RGBA", (23, 22), (0, 0, 0, 0))
    draw = ImageDraw.Draw(cell, "RGBA")
    ink = (86, 60, 36, 255) if not selected else (196, 152, 76, 255)
    accent = (140, 46, 32, 255) if not selected else (196, 86, 60, 255)
    cream = (238, 224, 190, 255)
    if row == 9:  # ranking laurel
        for y in range(4, 19):
            draw.point((3, y), fill=ink)
            draw.point((19, y), fill=ink)
        for y in range(6, 17, 3):
            draw.point((2, y), fill=accent)
            draw.point((20, y), fill=accent)
        for x in range(7, 16):
            draw.point((x, 9), fill=ink)
        rect(draw, 10, 6, 12, 10, accent)
        px(draw, 11, 11, ink)
        for x in (9, 13):
            px(draw, x, 15, ink)
    elif row == 10:  # cloud saves
        for x, y in ((6, 8), (7, 7), (8, 6), (9, 6), (10, 7), (11, 8),
                     (12, 8), (13, 7), (14, 7), (15, 8)):
            px(draw, x, 8, accent)
            px(draw, x, 9, accent)
        rect(draw, 4, 13, 18, 20, cream)
        outline(draw, 4, 13, 18, 20, ink)
        draw.line([11, 14, 11, 20], fill=ink)
        for x in range(6, 10):
            px(draw, x, 15, ink)
        for x in range(12, 17):
            px(draw, x, 15, ink)
    else:  # profile seal + quill
        draw.ellipse([5, 8, 17, 20], fill=RED)
        draw.ellipse([6, 9, 16, 19], outline=cream)
        rect(draw, 9, 12, 13, 16, cream)
        px(draw, 10, 13, ink)
        for i in range(6):
            px(draw, 15 + i // 2, 8 - i, ink)
        px(draw, 20, 2, accent)
    sheet.alpha_composite(cell, (ox, row * 22))


def make_menu_critters_icon(selected: bool = False) -> Image.Image:
    """Small critter face used by the pause menu CRITTERS tab."""
    img = Image.new("RGBA", (23, 22), (0, 0, 0, 0))
    draw = ImageDraw.Draw(img, "RGBA")
    ink = (86, 60, 36, 255) if not selected else (196, 152, 76, 255)
    accent = (132, 39, 29, 255) if not selected else (196, 86, 60, 255)
    cream = (238, 224, 190, 255)
    # Ears.
    for x, y in ((3, 2), (4, 1), (5, 2), (17, 2), (18, 1), (19, 2)):
        draw.point((x, y), fill=ink)
    rect(draw, 3, 2, 6, 5, ink)
    rect(draw, 17, 2, 19, 5, ink)
    px(draw, 4, 3, accent)
    px(draw, 18, 3, accent)
    # Head.
    draw.ellipse([2, 5, 20, 20], fill=cream, outline=ink)
    rect(draw, 4, 7, 18, 18, cream)
    outline(draw, 4, 7, 18, 18, ink)
    # Eyes and snout.
    rect(draw, 7, 10, 9, 13, ink)
    rect(draw, 14, 10, 16, 13, ink)
    px(draw, 8, 11, cream)
    px(draw, 15, 11, cream)
    rect(draw, 10, 15, 13, 18, accent)
    px(draw, 11, 16, cream)
    # Tiny fangs.
    px(draw, 9, 17, cream)
    px(draw, 14, 17, cream)
    return img


def make_menu_icons() -> Image.Image:
    source = Image.open(ROOT / "graphics" / "interface" / "menu_icons.png").convert("RGBA")
    sheet = Image.new("RGBA", (46, 264), (0, 0, 0, 0))
    sheet.paste(source.crop((0, 0, 46, min(source.height, 198))), (0, 0))
    # Row 0 is the CRITTERS tab: use a critter face instead of the old bag icon.
    sheet.alpha_composite(make_menu_critters_icon(False), (0, 0))
    sheet.alpha_composite(make_menu_critters_icon(True), (23, 0))
    for row in (9, 10, 11):
        draw_icon(sheet, row, False, 0)
        draw_icon(sheet, row, True, 23)
    return sheet


def preview_screen(kind: str) -> Image.Image:
    """Compose a 320x240 preview then return it (caller scales x2 nearest)."""
    screen = Image.open(BOOK_DIR / "open_book.png").convert("RGBA")
    skin = Image.open(WINDOW_DIR / "book_page.png").convert("RGBA")
    panel = nine_patch(skin, 288, 208, border=8, middle=8)
    screen.alpha_composite(panel, (16, 16))
    draw = ImageDraw.Draw(screen, "RGBA")
    heading = ImageFont.truetype(str(PIXEL_HEADING), 24)
    heading_small = ImageFont.truetype(str(PIXEL_HEADING_SMALL), 16)
    body = ImageFont.truetype(str(PIXEL_BODY), 11)
    small = ImageFont.truetype(str(PIXEL_BODY), 10)
    divider = Image.open(BOOK_DIR / "divider.png").convert("RGBA")
    ink = INK
    muted = INK_SOFT
    gold = (150, 112, 52, 255)

    if kind == "hub":
        pixel_text(screen, (78, 26), "Account and cloud", heading, ink)
        screen.alpha_composite(divider, (80, 50))
        rows = [("I.", "Account"), ("II.", "Cloud history"), ("III.", "Public profile"), ("IV.", "Casual ranking")]
        for index, (number, label) in enumerate(rows):
            y = 72 + index * 28
            if index == 1:
                ribbon = Image.open(BOOK_DIR / "ribbon_cursor.png").convert("RGBA")
                screen.alpha_composite(ribbon, (38, y))
            pixel_text(screen, (58, y), number, body, gold)
            pixel_text(screen, (82, y), label, body, ink)
            draw.line([58, y + 16, 250, y + 16], fill=PARCHMENT_SHADE)
        pixel_text(screen, (72, 196), "Arrows: select | A: open | B: back", small, muted)
    elif kind == "pause":
        pixel_text(screen, (64, 18), "The Adventurer's Journal", heading_small, ink)
        screen.alpha_composite(divider, (80, 36))
        rows = ["Pokedex", "Party", "Bag", "Trainer", "Options", "Save", "Quit", "Quests", "Crafting", "Ranking"]
        for index, label in enumerate(rows):
            y = 56 + index * 16
            if index == 9:
                ribbon = Image.open(BOOK_DIR / "ribbon_cursor.png").convert("RGBA")
                screen.alpha_composite(ribbon, (178, y - 1))
                pixel_text(screen, (194, y), label, body, RED)
            else:
                pixel_text(screen, (194, y), label, body, ink)
        note = Image.open(BOOK_DIR / "quest_note.png").convert("RGBA")
        screen.alpha_composite(note, (16, 60))
        pixel_text(screen, (28, 68), "Active quest", small, muted)
        pixel_text(screen, (28, 82), "A light in the mine", body, ink)
        pixel_text(screen, (28, 98), "Find the miner's lantern", small, muted)
        pixel_text(screen, (28, 214), "A: open | B: close", small, muted)
    elif kind == "auth":
        pixel_text(screen, (130, 26), "Account", heading, ink)
        screen.alpha_composite(divider, (80, 50))
        pixel_text(screen, (40, 74), "Email: player@example.test", body, ink)
        draw.line([40, 90, 280, 90], fill=PARCHMENT_SHADE)
        pixel_text(screen, (40, 102), "Password: ************", body, ink)
        draw.line([40, 118, 280, 118], fill=PARCHMENT_SHADE)
        pixel_text(screen, (40, 142), "Check your email to enable the cloud.", small, muted)
        pixel_text(screen, (40, 160), "Cloud: ready", small, muted)
        seal = Image.open(BOOK_DIR / "seal.png").convert("RGBA")
        screen.alpha_composite(seal, (270, 140))
        pixel_text(screen, (28, 196), "Enter: continue | F2: register | F4: recover", small, muted)
    else:  # leaderboard
        pixel_text(screen, (80, 26), "Casual ranking", heading, ink)
        screen.alpha_composite(divider, (80, 50))
        rows = [("1.", "Luna_7 *", "Med 8 | Sp 42 | 01:02:03"),
                ("2.", "Ash", "Med 6 | Sp 31 | 00:58:11"),
                ("3.", "Misty", "Med 4 | Sp 19 | 00:41:40")]
        for index, (position, alias, details) in enumerate(rows):
            y = 74 + index * 38
            pixel_text(screen, (40, y), position, body, gold)
            pixel_text(screen, (58, y), alias, body, ink)
            pixel_text(screen, (58, y + 14), details, small, muted)
            draw.line([40, y + 30, 280, y + 30], fill=PARCHMENT_SHADE)
        pixel_text(screen, (36, 200), "Left/right: page | Up/down: rows | B: back", small, muted)
    return screen


def nine_patch(skin: Image.Image, width: int, height: int, border: int = 8,
               middle: int = 8) -> Image.Image:
    left = border
    right = skin.width - border
    top = border
    bottom = skin.height - border
    result = Image.new("RGBA", (width, height), (0, 0, 0, 0))
    corners = (
        ((0, 0, left, top), (0, 0)),
        ((right, 0, skin.width, top), (width - left, 0)),
        ((0, bottom, left, skin.height), (0, height - top)),
        ((right, bottom, skin.width, skin.height), (width - left, height - top)),
    )
    for source, destination in corners:
        result.paste(skin.crop(source), destination)
    result.paste(skin.crop((left, 0, right, top)).resize((width - 2 * border, border), Image.NEAREST),
                 (border, 0))
    result.paste(skin.crop((left, bottom, right, skin.height)).resize((width - 2 * border, border), Image.NEAREST),
                 (border, height - border))
    result.paste(skin.crop((0, top, left, bottom)).resize((border, height - 2 * border), Image.NEAREST),
                 (0, border))
    result.paste(skin.crop((right, top, skin.width, bottom)).resize((border, height - 2 * border), Image.NEAREST),
                 (width - border, border))
    tile = skin.crop((left, top, right, bottom))
    for y in range(border, height - border, tile.height):
        for x in range(border, width - border, tile.width):
            result.paste(tile, (x, y))
    return result


def upscale(image: Image.Image) -> Image.Image:
    return image.resize((image.width * 2, image.height * 2), Image.NEAREST)


def main() -> None:
    make_open_book().save(BOOK_DIR / "open_book.png")
    make_screen_frame().save(BOOK_DIR / "screen_frame.png")
    make_divider().save(BOOK_DIR / "divider.png")
    make_ribbon_cursor().save(BOOK_DIR / "ribbon_cursor.png")
    make_seal().save(BOOK_DIR / "seal.png")
    make_quest_note().save(BOOK_DIR / "quest_note.png")
    make_menu_button().save(BOOK_DIR / "menu_button.png")
    make_control_buttons().save(ROOT / "graphics" / "pokedex" / "book_buttons.png")
    make_notebook_page().save(BOOK_DIR / "notebook_page.png")
    make_crafting_bench().save(BOOK_DIR / "crafting_bench.png")
    make_fade().save(BOOK_DIR / "fade.png")
    make_tcard_panel().save(BOOK_DIR / "tcard_panel.png")
    make_windowskin().save(WINDOW_DIR / "book_page.png")
    make_menu_icons().save(ROOT / "graphics" / "interface" / "menu_icons_book.png")
    make_menu_critters_icon(False).save(ROOT / "graphics" / "icons" / "menu_critters.png")
    for kind, name in (("hub", "book-ui-preview.png"), ("pause", "book-ui-pause-preview.png"),
                       ("auth", "book-ui-auth-preview.png"), ("leaderboard", "book-ui-leaderboard-preview.png")):
        upscale(preview_screen(kind)).save(DOCS / name)
    print("Generated pixel-art book UI assets.")


if __name__ == "__main__":
    main()
