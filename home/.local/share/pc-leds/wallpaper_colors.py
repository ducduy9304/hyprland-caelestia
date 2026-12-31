#!/usr/bin/env python3
"""Pick LED colors from the desktop wallpaper set by caelestia.

Run it to print the colors of the current wallpaper, or of the given images.
"""
import colorsys
import os
import sys

PATH_FILE = os.path.expanduser("~/.local/state/caelestia/wallpaper/path.txt")
HUES = 36  # histogram bins of 10 degrees
MAX_COLORS = 3
MIN_DISTANCE = 4  # bins between two picked colors
MIN_SHARE = 0.12  # of the strongest color
MIN_VIVID = 0.02  # average saturation * value below this counts as a gray image
MIN_SATURATION = 0.8  # paler colors all look white on LEDs
GRAY = (221, 244, 255)


def pick_colors(path):
    """Return 1 to MAX_COLORS vivid RGB colors, the most prominent one first."""
    from PIL import Image  # large, so led-sync only loads it in a short-lived process
    with Image.open(path) as image:
        image.draft("RGB", (256, 256))  # decodes large JPEGs much faster
        image = image.convert("RGB")
        image.thumbnail((128, 128))
        pixels = list(image.getdata())
    weights, saturations = [0.0] * HUES, [0.0] * HUES
    for r, g, b in pixels:
        h, s, v = colorsys.rgb_to_hsv(r / 255, g / 255, b / 255)
        index = int(h * HUES) % HUES
        weights[index] += s * v
        saturations[index] += s * s * v
    if sum(weights) / len(pixels) < MIN_VIVID:
        return [GRAY]
    # Joining neighbors keeps one color from being split over two bins
    smooth = [weights[i - 1] / 2 + weights[i] + weights[(i + 1) % HUES] / 2 for i in range(HUES)]
    picked = []
    for i in sorted(range(HUES), key=smooth.__getitem__, reverse=True):
        if len(picked) == MAX_COLORS or smooth[i] < MIN_SHARE * max(smooth):
            break
        if all(min((i - j) % HUES, (j - i) % HUES) >= MIN_DISTANCE for j in picked):
            picked.append(i)
    colors = []
    for i in picked:
        saturation = max(MIN_SATURATION, saturations[i] / weights[i] if weights[i] else 0)
        colors.append(tuple(round(c * 255) for c in colorsys.hsv_to_rgb((i + 0.5) / HUES, saturation, 1)))
    return colors


def current_wallpaper():
    with open(PATH_FILE) as f:
        return f.read().strip()


if __name__ == "__main__":
    for name in sys.argv[1:] or [current_wallpaper()]:
        print(os.path.basename(name), end="\t")
        print(*("#%02X%02X%02X" % color for color in pick_colors(name)))
