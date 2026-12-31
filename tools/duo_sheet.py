#!/usr/bin/env python3
"""Contact sheets of the iPhone Duo store screenshots, one per picture, every language side by side,
so they can be looked over before the version goes to review.
Usage: duo_sheet.py <folder with <language>/<n>-*.png> <output folder>"""
import sys
from pathlib import Path

from PIL import Image, ImageDraw

src, out = Path(sys.argv[1]), Path(sys.argv[2])
out.mkdir(parents=True, exist_ok=True)
langs = sorted(p.name for p in src.iterdir() if p.is_dir())
for first in sorted((src / langs[0]).glob("[0-9]-*.png")):
    tiles = []
    for lang in langs:
        picture = Image.open(src / lang / first.name).convert("RGB")
        picture.thumbnail((620, 460))
        ImageDraw.Draw(picture).text((8, 8), lang, fill="red")
        tiles.append(picture)
    w, h = tiles[0].size
    columns = 4 if w > h else 7
    sheet = Image.new("RGB", ((w + 6) * columns, (h + 6) * -(-len(tiles) // columns)), "red")
    for i, tile in enumerate(tiles):
        sheet.paste(tile, ((i % columns) * (w + 6), (i // columns) * (h + 6)))
    sheet.save(out / f"{first.stem}.jpg", quality=85)
