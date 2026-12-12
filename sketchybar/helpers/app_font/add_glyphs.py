#!/usr/bin/env python3
"""Adds this folder's glyphs to the installed sketchybar-app-font.

The font has no icon for some apps. Each `:name:.svg` here (one path, 24x24
viewBox, as in the font's own source) becomes the glyph and ligature `:name:`.
Run again after updating the font, which drops them; needs `pip install fonttools`.
The glyphs already present are left alone, so running it twice is harmless.
"""
import glob, os, re, shutil
from fontTools.pens.cu2quPen import Cu2QuPen
from fontTools.pens.transformPen import TransformPen
from fontTools.pens.ttGlyphPen import TTGlyphPen
from fontTools.svgLib.path import parse_path
from fontTools.ttLib import TTFont
from fontTools.ttLib.tables import otTables

FONT = os.path.expanduser("~/Library/Fonts/sketchybar-app-font.ttf")
BACKUP = os.path.expanduser("~/.cache/sketchybar-app-font.original.ttf")
HERE = os.path.dirname(os.path.abspath(__file__))
ADVANCE = 1411  # the advance width of every app glyph in the font

font = TTFont(FONT)
cmap = font.getBestCmap()
chars = {chr(code): glyph for code, glyph in cmap.items()}
order = list(font.getGlyphOrder())
ligatures = font["GSUB"].table.LookupList.Lookup[0].SubTable[0].ligatures[chars[":"]]
code = max(cmap) + 1
added = []

for path in sorted(glob.glob(os.path.join(HERE, ":*:.svg"))):
    name = os.path.basename(path)[: -len(".svg")]
    if name in order:
        continue
    outline = re.search(r' d="([^"]+)"', open(path).read()).group(1)
    pen = TTGlyphPen(None)
    # SVG: 24 units, y down. Font: 1000 units, y up, so contours are reversed
    # to keep the winding TrueType expects.
    flip = (1000 / 24, 0, 0, -1000 / 24, 0, 1000)
    parse_path(outline, TransformPen(Cu2QuPen(pen, 1.0, reverse_direction=True), flip))

    order.append(name)
    font.setGlyphOrder(order)
    font["glyf"].glyphOrder = order
    font["glyf"][name] = pen.glyph()
    font["hmtx"][name] = (ADVANCE, 0)
    for table in font["cmap"].tables:
        if table.isUnicode():
            table.cmap[code] = name
    code += 1

    ligature = otTables.Ligature()
    ligature.LigGlyph = name
    ligature.Component = [chars[c] for c in name[1:]]
    ligatures.append(ligature)
    added.append(name)

if added:
    # A longer ligature must come before any shorter one it starts with.
    ligatures.sort(key=lambda entry: -len(entry.Component))
    os.makedirs(os.path.dirname(BACKUP), exist_ok=True)
    shutil.copyfile(FONT, BACKUP)
    font.save(FONT)
print("added:", ", ".join(added) or "nothing, all present")
