"""Make the light map of the texture of each item of clothes of MakeHuman.

    python3 scripts/lights.py

At near, an item with a color in its order has its light map in place of
its texture, and the color of the order as the factor of its material
(World.People.Human, plan 0022, D5). The light map gives only the light
of the texture (a seam, a stripe, the shadow of a fold), not its hues: so
the color of the order is the main color of the item. A tint of the
texture kept its hues and its dark parts (W5 of Vung Tau: the blue top and
the black trousers of female_sportsuit01 in a red order were near black).

The light map is gray (the same value in red, green and blue, with the
alpha of the texture), next to the texture:
priv/makehuman/clothes/NAME.light.png. Each texel is the luminance of the
texture there (ITU-R BT.709, in linear light) over the median luminance
of the texture at the UVs of the item, at 0.85 to 1.2 of it, over 1.2: in
linear light 0.708 to 1, and the median is 235 (sRGB). These limits are
the limits of the light of a point at mid and far (`@light` in
World.People.Human): 5 % in from the limits of D5 (80 % to 125 %).

World cannot read a JPEG file, so a script makes the light maps, as the
swatches (scripts/swatches.py). The garments of World (World.Sewing) have
no light map: each one is of one fabric, and the tint of its texture
gives the color of the order.

It needs Pillow. Run it again when the textures of the clothes change.
"""

import gzip
import json
import os

from PIL import Image

LOW, HIGH = 0.85, 1.2
ROOT = os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "priv", "makehuman")


def linear(c):
    c = c / 255
    return c / 12.92 if c <= 0.04045 else ((c + 0.055) / 1.055) ** 2.4


def srgb(v):
    c = v * 12.92 if v <= 0.0031308 else 1.055 * v ** (1 / 2.4) - 0.055
    return min(255, max(0, round(c * 255)))


# The luminance (linear light) of each value of a channel of 8 bits.
LINEAR = [linear(c) for c in range(256)]


def luminance(r, g, b):
    return 0.2126 * LINEAR[r] + 0.7152 * LINEAR[g] + 0.0722 * LINEAR[b]


def uvs(path):
    with gzip.open(path, "rt") as f:
        return [tuple(float(x) for x in line.split()[1:3]) for line in f if line.startswith("vt ")]


def main():
    with open(os.path.join(ROOT, "assets.json")) as f:
        clothes = json.load(f)["clothes"]

    folder = os.path.join(ROOT, "clothes")
    count = 0

    for name, entry in sorted(clothes.items()):
        # (The swatch tells an item of MakeHuman: a garment of World has none.)
        if not entry.get("texture") or not os.path.exists(os.path.join(folder, name + ".swatch.png")):
            continue

        image = Image.open(os.path.join(folder, entry["texture"])).convert("RGBA")
        w, h = image.size
        px = image.load()

        # The median luminance of the texture at the UVs of the item (as World.People.Human samples
        # its swatch): the light of the cloth, not of the empty texels round the charts.
        lights = sorted(
            luminance(*px[int(u * w) % w, int((1 - v) * h) % h][:3]) for u, v in uvs(os.path.join(folder, entry["obj"]))
        )
        ref = max(lights[len(lights) // 2], 1e-4)

        gray = Image.new("L", (w, h))
        gray.putdata([srgb(min(HIGH, max(LOW, luminance(r, g, b) / ref)) / HIGH) for r, g, b, _ in image.get_flattened_data()])
        alpha = image.getchannel("A")
        bands = (gray, gray, gray, alpha) if alpha.getextrema()[0] < 255 else (gray, gray, gray)
        light = Image.merge("RGBA" if len(bands) == 4 else "RGB", bands)
        light.save(os.path.join(folder, name + ".light.png"), optimize=True)
        count += 1

    print("Wrote %d light maps." % count)


if __name__ == "__main__":
    main()
