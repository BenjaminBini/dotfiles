#!/usr/bin/env python3
"""Icon cache for the hyper overlay (see hyperhint.lua).

For each <cache>/<bundle id>.src.png: if the icon sits on a tile of one flat
color, clear everything outside the tile's rounded rectangle (its edge and drop
shadow) and flood the tile color to transparent from points just inside its
corners and edges. Icons listed in SATURATION_KEYED are keyed on color
saturation instead, which also clears white or grey regions enclosed by the
logo. Icons in UNTOUCHED and icons without a flat tile keep their tile. Every
icon is then cropped to its visible pixels and padded to a square, so tiles
and bare logos draw at the same size.
Writes <bundle id>.png and deletes the source.
"""
import glob
import os
import sys

from PIL import Image, ImageChops, ImageDraw

FLAT_TOLERANCE = 24  # max channel difference between sample points of one flat tile
FILL_THRESHOLD = 120  # summed channel distance from the seed that still floods (tiles carry a slight gradient)
PAD = 0.04  # margin around the cropped logo, fraction of its side
TILE_RADIUS = 0.225  # macOS tile corner radius, fraction of the tile side
TILE_INSET = 0.015  # shrink of the tile mask that removes its anti-aliased edge
SATURATION_FULL = 80  # max-minus-min channel spread at which a pixel is fully kept

# Logos with no white or grey of their own: every achromatic pixel is tile,
# shadow, or an enclosed hole, so the key can run over the whole image.
SATURATION_KEYED = {"com.microsoft.VSCode"}

# Icons kept exactly as the app ships them, tile included.
UNTOUCHED = {"com.googlecode.iterm2", "com.apple.ActivityMonitor"}


def is_flat(pixels):
    if any(p[3] < 250 for p in pixels):
        return False
    first = pixels[0]
    return all(max(abs(a - b) for a, b in zip(p[:3], first[:3])) <= FLAT_TOLERANCE for p in pixels)


def seeds(w, h):
    # A macOS tile spans roughly 10%..90% of the image with rounded corners of
    # about 20%, so these sit inside it, clear of the corner arcs.
    corners = [(int(w * fx), int(h * fy)) for fx in (0.2, 0.8) for fy in (0.2, 0.8)]
    edges = [(w // 2, int(h * 0.13)), (w // 2, int(h * 0.87)), (int(w * 0.13), h // 2), (int(w * 0.87), h // 2)]
    return corners + edges


def tile_mask(im, box):
    """Opaque inside the tile's rounded rectangle, inset to drop its edge and shadow."""
    x0, y0, x1, y1 = box
    inset = int((x1 - x0) * TILE_INSET)
    mask = Image.new("L", im.size, 0)
    ImageDraw.Draw(mask).rounded_rectangle(
        (x0 + inset, y0 + inset, x1 - inset, y1 - inset), radius=int((x1 - x0) * TILE_RADIUS), fill=255
    )
    return mask


def saturation_key(im):
    r, g, b, alpha = im.split()
    spread = ImageChops.subtract(ImageChops.lighter(r, ImageChops.lighter(g, b)), ImageChops.darker(r, ImageChops.darker(g, b)))
    keyed = spread.point(lambda v: min(255, v * 255 // SATURATION_FULL))
    im.putalpha(ImageChops.darker(alpha, keyed))
    return im


def crop_to_logo(im):
    # Faint fringe pixels would pad the crop, so only visible alpha counts.
    box = im.getchannel("A").point(lambda a: 255 if a > 16 else 0).getbbox()
    if not box:
        return im
    logo = im.crop(box)
    side = int(max(logo.size) * (1 + 2 * PAD))
    out = Image.new("RGBA", (side, side), (0, 0, 0, 0))
    out.paste(logo, ((side - logo.width) // 2, (side - logo.height) // 2))
    return out


def strip(im, bundle_id):
    im = im.convert("RGBA")
    if bundle_id in UNTOUCHED:
        return im
    if bundle_id in SATURATION_KEYED:
        return saturation_key(im)
    w, h = im.size
    points = seeds(w, h)
    if not is_flat([im.getpixel(p) for p in points]):
        return im
    alpha = im.getchannel("A")
    box = alpha.point(lambda a: 255 if a == 255 else 0).getbbox()  # the tile: fully opaque pixels
    if not box:
        return im
    im.putalpha(ImageChops.darker(alpha, tile_mask(im, box)))
    for p in points:
        if im.getpixel(p)[3] != 0:
            ImageDraw.floodfill(im, p, (0, 0, 0, 0), thresh=FILL_THRESHOLD)
    return im


def main(cache):
    for src in glob.glob(os.path.join(cache, "*.src.png")):
        dest = src[: -len(".src.png")] + ".png"
        bundle_id = os.path.basename(dest)[: -len(".png")]
        try:
            with Image.open(src) as im:
                crop_to_logo(strip(im, bundle_id)).save(dest)
        except Exception as err:  # one bad icon must not block the others
            print(f"stripiconbg: {os.path.basename(src)}: {err}", file=sys.stderr)
            continue
        os.remove(src)


if __name__ == "__main__":
    if len(sys.argv) != 2:
        sys.exit("usage: stripiconbg.py <cache dir>")
    main(sys.argv[1])
