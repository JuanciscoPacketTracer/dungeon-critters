#!/usr/bin/env python3
"""Generate the Critter Cell item icons, animation sheets and text catalog.

Source of truth: Data/configs/critter_cells.json
Outputs:
  graphics/icons/cell_<key>.png       32x32 monochrome cell icons
  graphics/icons/res_<key>.png        32x32 material icons
  graphics/ball/critter_cell_<key>.png 64x2048 animation sheets
  Data/Text/Dialogs/190002.csv/.dat   localized names/descriptions
"""

from __future__ import annotations

import csv
import json
import subprocess
from pathlib import Path

from PIL import Image, ImageDraw, ImageFont

ROOT = Path(__file__).resolve().parent.parent
CATALOG_PATH = ROOT / "Data" / "configs" / "critter_cells.json"
ICON_DIR = ROOT / "graphics" / "icons"
BALL_DIR = ROOT / "graphics" / "ball"
TEXT_CSV = ROOT / "Data" / "Text" / "Dialogs" / "190002.csv"
BASE_BALL = BALL_DIR / "ball_1.png"

PARCHMENT = (238, 224, 190, 255)
INK = (45, 30, 20, 255)


def clamp(value: int) -> int:
    return max(0, min(255, value))


def shade(color: list[int], factor: float) -> tuple[int, int, int, int]:
    return (clamp(int(color[0] * factor)), clamp(int(color[1] * factor)),
            clamp(int(color[2] * factor)), 255)


def _ramp(color):
    return (shade(color, 0.34), shade(color, 0.62), shade(color, 1.0), shade(color, 1.28), shade(color, 0.18))


def _icon_rock(d, color, kind):
    dark, mid, light, hi, ink = _ramp(color)
    d.polygon([(3, 20), (6, 9), (15, 4), (27, 10), (29, 21), (23, 29), (8, 29)], fill=mid, outline=ink)
    d.polygon([(65 // 8, 202 // 8), (9, 8), (16, 7), (24, 12), (23, 17), (14, 16)], fill=light)
    d.polygon([(7, 24), (15, 17), (27, 22), (23, 28), (10, 28)], fill=dark)
    if kind == "ore":
        for line in [((6, 22), (14, 17), (25, 23)), ((10, 9), (17, 13), (22, 10))]:
            d.line(list(line), fill=hi)
        for x, y in ((8, 13), (18, 8), (25, 18), (13, 25)):
            d.point((x, y), fill=light)
    elif kind == "coal":
        d.line([(8, 12), (13, 17), (10, 23)], fill=(66, 62, 58, 255))
        d.line([(20, 10), (17, 18), (24, 24)], fill=(66, 62, 58, 255))
        d.point((14, 11), fill=(110, 104, 96, 255))
    elif kind == "sulfur":
        for x, y in ((10, 12), (20, 10), (25, 20), (12, 24), (18, 25)):
            d.rectangle([x, y, x + 1, y + 1], fill=(246, 232, 128, 255))
    elif kind == "magma":
        for line in [((6, 23), (14, 16), (12, 9)), ((20, 8), (17, 17), (25, 23))]:
            d.line(list(line), fill=(244, 128, 58, 255))
        d.point((13, 21), fill=(255, 190, 88, 255))
    elif kind == "meteor":
        for x, y, r in ((11, 13, 2), (20, 19, 3), (9, 23, 1), (24, 10, 1)):
            d.ellipse([x - r, y - r, x + r, y + r], outline=(64, 56, 68, 255))


def _icon_ingot(d, color):
    dark, mid, light, hi, ink = _ramp(color)
    d.polygon([(3, 23), (7, 13), (25, 13), (29, 23), (5, 28)], fill=mid, outline=ink)
    d.polygon([(7, 15), (24, 15), (26, 20), (7, 20)], fill=light)
    d.line([(5, 24), (27, 24)], fill=dark)
    d.line([(8, 16), (23, 16)], fill=hi)
    d.point((12, 18), fill=hi)
    d.point((20, 21), fill=dark)


def _icon_crystal(d, color, cluster=1):
    dark, mid, light, hi, ink = _ramp(color)
    d.polygon([(16, 2), (27, 14), (21, 30), (10, 27), (6, 13)], fill=mid, outline=ink)
    d.polygon([(16, 7), (22, 14), (18, 25), (12, 21), (10, 13)], fill=light)
    d.polygon([(14, 10), (16, 13), (13, 17)], fill=hi)
    if cluster:
        d.polygon([(4, 23), (8, 14), (12, 24)], fill=dark, outline=ink)
        d.polygon([(26, 8), (29, 18), (23, 16)], fill=dark, outline=ink)


def draw_material_icon(kind, color):
    img = Image.new("RGBA", (32, 32), (0, 0, 0, 0))
    d = ImageDraw.Draw(img, "RGBA")
    dark, mid, light, hi, ink = _ramp(color)
    if kind == "res_stick":
        d.line([(4, 27), (27, 6)], fill=ink, width=5)
        d.line([(5, 27), (27, 7)], fill=mid, width=3)
        d.line([(8, 25), (25, 9)], fill=light, width=1)
        d.line([(9, 12), (15, 8)], fill=dark, width=1)
        d.line([(20, 22), (26, 19)], fill=dark, width=2)
        d.polygon([(24, 5), (30, 3), (28, 9)], fill=light, outline=ink)
    elif kind == "res_wood":
        d.rectangle([4, 12, 27, 23], fill=mid, outline=ink)
        d.ellipse([25, 12, 30, 23], fill=light, outline=ink)
        d.ellipse([27, 15, 29, 20], outline=dark)
        d.line([(6, 15), (24, 15)], fill=light)
        d.line([(6, 20), (24, 20)], fill=dark)
    elif kind in ("res_copper_ore", "res_iron_ore", "res_coal", "res_meteorite", "res_magma_core", "res_sulfur"):
        labels = {"res_copper_ore": "ore", "res_iron_ore": "ore", "res_coal": "coal",
                  "res_meteorite": "meteor", "res_magma_core": "magma", "res_sulfur": "sulfur"}
        _icon_rock(d, color, labels[kind])
    elif kind in ("res_copper_ingot", "res_iron_ingot", "res_gold_ingot"):
        _icon_ingot(d, color)
    elif kind == "res_moss":
        d.ellipse([3, 13, 29, 28], fill=mid, outline=ink)
        for x, y in ((6, 17), (10, 14), (15, 12), (20, 14), (25, 18), (9, 23), (18, 24), (24, 22)):
            d.ellipse([x - 2, y - 2, x + 1, y + 1], fill=light)
            d.point((x, y + 1), fill=dark)
        for x, y in ((4, 12), (12, 9), (21, 10), (27, 13)):
            d.line([(x, y), (x + 2, y - 3)], fill=light)
    elif kind == "res_spore":
        d.line([(15, 28), (15, 17)], fill=shade(color, 0.7), width=3)
        d.ellipse([5, 6, 27, 20], fill=mid, outline=ink)
        d.ellipse([8, 8, 24, 14], fill=light)
        for x, y in ((10, 11), (15, 9), (19, 12), (13, 15), (21, 15)):
            d.rectangle([x, y, x + 1, y + 1], fill=hi)
        d.line([(15, 20), (15, 25)], fill=light)
    elif kind == "res_river_stone":
        d.ellipse([3, 13, 28, 27], fill=mid, outline=ink)
        d.ellipse([5, 14, 19, 22], fill=light)
        d.arc([8, 16, 25, 26], 20, 150, fill=dark)
        d.ellipse([3, 23, 12, 28], fill=dark, outline=ink)
    elif kind == "res_water_essence":
        d.polygon([(16, 2), (28, 18), (24, 28), (9, 28), (4, 18)], fill=mid, outline=ink)
        d.polygon([(16, 7), (23, 18), (19, 25), (12, 23), (9, 18)], fill=light)
        d.ellipse([13, 13, 17, 18], fill=hi)
        for x, y in ((22, 12), (25, 16), (8, 14)):
            d.point((x, y), fill=hi)
    elif kind == "res_spirit_essence":
        d.ellipse([8, 8, 25, 28], fill=mid, outline=ink)
        d.ellipse([12, 12, 21, 23], fill=light)
        d.ellipse([14, 15, 19, 20], fill=hi)
        d.line([(5, 10), (9, 13), (7, 18)], fill=light)
        d.line([(28, 12), (24, 16), (26, 21)], fill=light)
        for x, y in ((6, 6), (26, 6), (16, 3)):
            d.point((x, y), fill=hi)
    elif kind == "res_haunted_crystal":
        _icon_crystal(d, color)
        d.line([(17, 9), (15, 20), (18, 25)], fill=(226, 210, 248, 255))
    elif kind == "res_root_fiber":
        for line in [[(6, 28), (10, 20), (8, 12), (14, 5)],
                     [(26, 27), (22, 19), (25, 12), (19, 6)],
                     [(16, 28), (16, 20), (18, 13), (14, 9)]]:
            d.line(line, fill=mid, width=2)
            d.line(line, fill=light, width=1)
        for x, y in ((9, 16), (23, 15), (15, 23)):
            d.ellipse([x, y, x + 4, y + 3], outline=ink)
    elif kind == "res_luminous_sap":
        d.polygon([(16, 2), (27, 17), (23, 28), (9, 28), (5, 17)], fill=mid, outline=ink)
        d.ellipse([11, 12, 21, 26], fill=light)
        d.ellipse([14, 15, 18, 22], fill=(252, 242, 176, 255))
        d.point((16, 5), fill=hi)
        for x, y in ((8, 14), (24, 15), (16, 27)):
            d.point((x, y), fill=hi)
    elif kind == "res_crystal_shard":
        d.polygon([(16, 2), (28, 18), (20, 29), (9, 23), (6, 12)], fill=mid, outline=ink)
        d.polygon([(16, 7), (23, 18), (18, 25), (12, 20), (11, 12)], fill=light)
        d.line([(16, 8), (16, 20)], fill=hi)
    elif kind == "res_quartz":
        d.polygon([(6, 28), (7, 14), (13, 5), (20, 8), (24, 16), (27, 28)], fill=mid, outline=ink)
        d.polygon([(10, 25), (11, 15), (14, 9), (18, 12), (19, 23), (16, 27)], fill=light)
        d.polygon([(20, 10), (23, 16), (22, 26)], fill=dark)
    elif kind == "res_luminous_crystal":
        _icon_crystal(d, color)
        d.point((14, 10), fill=(252, 248, 204, 255))
        d.line([(6, 17), (2, 14)], fill=hi)
        d.line([(26, 15), (30, 12)], fill=hi)
    elif kind == "res_nether_crystal":
        _icon_crystal(d, color)
        d.line([(12, 24), (17, 16), (22, 21)], fill=(244, 96, 72, 255))
        d.line([(10, 12), (15, 16)], fill=(244, 96, 72, 255))
    else:
        d.ellipse([4, 8, 28, 28], fill=mid, outline=ink)
        d.ellipse([8, 10, 21, 20], fill=light)
        d.point((16, 16), fill=hi)
    return img


def draw_cell_icon(cell):
    color = cell["color"]
    dark, mid, light, hi, ink = _ramp(color)
    img = Image.new("RGBA", (32, 32), (0, 0, 0, 0))
    d = ImageDraw.Draw(img, "RGBA")
    d.ellipse([1, 3, 30, 31], fill=dark, outline=ink)
    d.ellipse([3, 4, 28, 29], fill=mid)
    d.arc([3, 4, 28, 29], 185, 320, fill=light)
    d.arc([4, 5, 27, 28], 10, 155, fill=dark)
    for angle in range(0, 360, 30):
        x = 16 + int(14 * __import__("math").cos(angle * 3.14159265 / 180))
        y = 17 + int(13 * __import__("math").sin(angle * 3.14159265 / 180))
        d.point((x, y), fill=light if angle % 60 == 0 else dark)
    layer = Image.new("RGBA", (32, 32), (0, 0, 0, 0))
    td = ImageDraw.Draw(layer, "RGBA")
    pattern = cell.get("pattern", "rough")
    if pattern == "rough":
        for line in [[(7, 10), (11, 14), (9, 19), (13, 23)],
                     [(22, 8), (20, 14), (24, 18), (21, 24)],
                     [(12, 25), (15, 21), (18, 26)]]:
            td.line(line, fill=dark)
        for x, y in ((6, 16), (26, 12), (11, 7), (24, 25)):
            td.point((x, y), fill=light)
    elif pattern == "copper":
        for line in [[(5, 10), (12, 7), (18, 10), (26, 8)],
                     [(5, 22), (12, 25), (20, 22), (27, 24)]]:
            td.line(line, fill=light)
        for x, y in ((8, 13), (23, 13), (8, 20), (23, 20), (16, 9)):
            td.point((x, y), fill=hi)
            td.point((x + 1, y + 1), fill=dark)
    elif pattern == "iron":
        td.line([(16, 5), (16, 28)], fill=dark, width=2)
        td.line([(4, 16), (28, 16)], fill=dark)
        for x, y in ((8, 8), (24, 8), (8, 24), (24, 24), (16, 16)):
            td.rectangle([x - 1, y - 1, x + 1, y + 1], fill=light)
            td.point((x, y), fill=ink)
    elif pattern == "moss":
        for x, y in ((5, 9), (8, 6), (13, 7), (20, 6), (25, 9), (27, 15),
                     (5, 20), (8, 25), (14, 27), (22, 26), (26, 22)):
            td.ellipse([x - 1, y - 1, x + 1, y + 1], fill=light)
            td.point((x, y), fill=dark)
        for line in [[(9, 5), (11, 2)], [(19, 5), (21, 2)], [(25, 13), (29, 11)]]:
            td.line(line, fill=light)
    elif pattern == "river":
        for y in (9, 15, 21):
            td.arc([4, y - 3, 28, y + 4], 190, 350, fill=light)
        for x, y in ((7, 11), (23, 13), (12, 23), (20, 20)):
            td.point((x, y), fill=hi)
    elif pattern == "spirit":
        td.arc([5, 6, 26, 26], 30, 300, fill=light)
        for x, y in ((6, 8), (25, 10), (4, 20), (27, 21), (16, 4), (16, 28)):
            td.point((x, y), fill=hi)
            td.point((x + 1, y + 1), fill=dark)
    elif pattern == "root":
        for line in [[(4, 27), (10, 19), (8, 11), (13, 6)],
                     [(28, 26), (22, 18), (25, 11), (20, 5)],
                     [(10, 28), (15, 21), (13, 14)],
                     [(22, 28), (18, 21), (21, 13)]]:
            td.line(line, fill=dark, width=2)
            td.line(line, fill=light, width=1)
    elif pattern == "starfall":
        for x, y in ((6, 8), (24, 7), (9, 24), (23, 23), (16, 6), (5, 16), (27, 16)):
            td.point((x, y), fill=(250, 242, 198, 255))
            td.point((x + 1, y), fill=light)
            td.point((x, y + 1), fill=light)
        td.line([(7, 9), (12, 14), (23, 8)], fill=dark)
    elif pattern == "nether":
        for line in [[(6, 7), (11, 14), (8, 21), (14, 27)],
                     [(25, 7), (20, 14), (24, 20), (18, 28)],
                     [(9, 24), (16, 19), (23, 25)]]:
            td.line(line, fill=(244, 112, 72, 255), width=2)
            td.line(line, fill=(255, 186, 106, 255), width=1)
    mask = Image.new("L", (32, 32), 0)
    ImageDraw.Draw(mask).ellipse([3, 4, 28, 29], fill=255)
    layer.putalpha(layer.getchannel("A").point(lambda v: 255 if v else 0))
    layer.putalpha(Image.composite(layer.getchannel("A"), Image.new("L", (32, 32), 0), mask))
    img.alpha_composite(layer)
    d.rectangle([3, 14, 28, 18], fill=light)
    d.line([(3, 14), (28, 14)], fill=ink)
    d.line([(3, 18), (28, 18)], fill=ink)
    for x in range(5, 28, 3):
        d.point((x, 16), fill=dark)
        d.point((x + 1, 17), fill=dark)
    d.ellipse([11, 11, 20, 20], fill=PARCHMENT, outline=ink)
    d.ellipse([13, 13, 18, 18], fill=light, outline=dark)
    d.point((16, 16), fill=ink)
    for x, y in ((7, 8), (24, 8), (7, 24), (24, 24)):
        d.rectangle([x, y, x + 1, y + 1], fill=ink)
        d.point((x, y), fill=hi)
    d.arc([5, 4, 27, 20], 200, 330, fill=hi)
    return img


def recolor_ball_sheet(base: Image.Image, cell: dict) -> Image.Image:
    color = cell["color"]
    dark = shade(color, 0.38)
    mid = shade(color, 0.8)
    light = shade(color, 1.18)
    highlight = shade(color, 1.42)
    source = base.convert("RGBA")
    out = Image.new("RGBA", source.size, (0, 0, 0, 0))
    src = source.load()
    dst = out.load()
    for y in range(source.height):
        for x in range(source.width):
            r, g, b, a = src[x, y]
            if a == 0:
                continue
            level = (r * 3 + g * 6 + b) / 10
            if level > 195:
                px = highlight
            elif level > 140:
                px = light
            elif level > 80:
                px = mid
            else:
                px = dark
            dst[x, y] = (px[0], px[1], px[2], a)
    draw = ImageDraw.Draw(out, "RGBA")
    pattern = cell.get("pattern", "rough")
    if pattern == "copper":
        for y in range(0, out.height, 4):
            draw.line([(0, y), (63, y)], fill=shade(color, 1.05))
    elif pattern == "iron":
        for x in (16, 48):
            draw.line([(x, 0), (x, out.height)], fill=shade(color, 0.6))
    elif pattern == "moss":
        for i in range(0, out.height, 9):
            for x in (10, 24, 42, 55):
                draw.point((x, i + x % 7), fill=shade(color, 1.3))
    elif pattern == "river":
        for i in range(0, out.height, 14):
            draw.arc([10, i + 12, 54, i + 34], 200, 340, fill=shade(color, 1.25))
    elif pattern == "spirit":
        for i in range(0, out.height, 11):
            for x in (13, 31, 50):
                draw.point((x, i + 5), fill=shade(color, 1.45))
    elif pattern == "root":
        for i in range(0, out.height, 16):
            draw.line([(6, i + 12), (18, i + 26), (12, i + 38)], fill=shade(color, 0.5))
    elif pattern == "starfall":
        for i in range(0, out.height, 10):
            for x, y in ((12, i + 18), (32, i + 25), (52, i + 14)):
                draw.point((x, y), fill=(250, 240, 196, 255))
    elif pattern == "nether":
        for i in range(0, out.height, 18):
            draw.line([(12, i + 8), (20, i + 20), (14, i + 32)], fill=(238, 106, 74, 255))
            draw.line([(44, i + 6), (36, i + 18), (46, i + 30)], fill=(238, 106, 74, 255))
    # Material patterns must not paint on transparent areas.
    out.putalpha(source.getchannel("A"))
    add_sheet_grain(out, source)
    return out


def add_sheet_grain(image: Image.Image, source: Image.Image) -> None:
    """Subtle material grain inside the silhouette, without reshaping frames."""
    pixels = image.load()
    alpha = source.getchannel("A").load()
    for y in range(image.height):
        for x in range(image.width):
            if alpha[x, y] == 0:
                continue
            grain = (x * 13 + y * 7) % 23
            r, g, b, a = pixels[x, y]
            if grain < 2:
                pixels[x, y] = (clamp(r - 10), clamp(g - 10), clamp(b - 10), a)
            elif grain == 7:
                pixels[x, y] = (clamp(r + 10), clamp(g + 10), clamp(b + 10), a)


def write_texts(catalog: dict) -> None:
    rows = []
    names = []
    for material in catalog["materials"]:
        rows.append([material["name"], material["name_es"]])
        rows.append([material["description"], material["description_es"]])
        names.append((material["name"], material["name_es"]))
    for cell in catalog["cells"]:
        rows.append([cell["name"], cell["name_es"]])
        rows.append([cell["description"], cell["description_es"]])
        names.append((cell["name"], cell["name_es"]))
    rows.append([catalog["category_name"]["en"], catalog["category_name"]["es"]])
    with TEXT_CSV.open("w", encoding="utf-8", newline="") as handle:
        writer = csv.writer(handle, lineterminator="\n")
        writer.writerow(["en", "es"])
        writer.writerows(rows)
    ruby = (
        "require 'csv'; rows=CSV.read(ARGV[0], encoding:'UTF-8'); h=rows.shift; "
        "%w[en es].each_with_index do |l,i|; dat=ARGV[1].sub('.csv', \".#{l}.dat\"); "
        "File.binwrite(dat, Marshal.dump(rows.map { |r| r[i].to_s })); end"
    )
    subprocess.run(["ruby", "-e", ruby, str(TEXT_CSV), str(TEXT_CSV)], check=False)
    write_plural_items_catalog(names)
    print(f"Wrote {len(rows)} text rows to {TEXT_CSV}")


def write_plural_items_catalog(names: list[tuple[str, str]]) -> None:
    """9001.csv is read directly by the shop for plural item names."""
    path = ROOT / "Data" / "Text" / "Dialogs" / "9001.csv"
    with path.open("r", encoding="utf-8", newline="") as handle:
        rows = list(csv.reader(handle))
    header = rows.pop(0)
    base = 1_151
    while len(rows) < base:
        rows.append([""] * len(header))
    prefix = len(rows)
    rows[base:base + len(names)] = [
        [english, english, english, english, spanish, english, english]
        for english, spanish in names
    ]
    with path.open("w", encoding="utf-8", newline="") as handle:
        writer = csv.writer(handle, lineterminator="\n")
        writer.writerow(header)
        writer.writerows(rows)
    ruby = (
        "require 'csv'; path=ARGV[0]; rows=CSV.read(path, encoding:'UTF-8'); h=rows.shift; "
        "%w[en fr it de es ko kana].each_with_index do |l,i|; dat=path.sub('.csv', \".#{l}.dat\"); "
        "next unless File.file?(dat); File.binwrite(dat, Marshal.dump(rows.map { |r| r[i].to_s })); end"
    )
    subprocess.run(["ruby", "-e", ruby, str(path)], check=False)
    print(f"Extended 9001 plural catalog to {prefix} items.")


def main() -> None:
    catalog = json.loads(CATALOG_PATH.read_text(encoding="utf-8"))
    ICON_DIR.mkdir(parents=True, exist_ok=True)
    BALL_DIR.mkdir(parents=True, exist_ok=True)
    for material in catalog["materials"]:
        draw_material_icon(material["icon"], material["color"]).save(ICON_DIR / f"{material['icon']}.png")
    for cell in catalog["cells"]:
        draw_cell_icon(cell).save(ICON_DIR / f"{cell['icon']}.png")
    with Image.open(BASE_BALL) as base:
        for cell in catalog["cells"]:
            recolor_ball_sheet(base, cell).save(BALL_DIR / f"{cell['sprite']}.png")
    write_texts(catalog)
    print(f"Generated {len(catalog['materials'])} material icons, "
          f"{len(catalog['cells'])} cell icons and animation sheets.")


if __name__ == "__main__":
    main()
