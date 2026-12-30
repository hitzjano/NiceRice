#!/usr/bin/env python3
"""Builds the Dracula-Blue variant from the Dracula theme (purple becomes cyan).

Usage: recolor.py SOURCE TARGET   (TARGET must not exist yet)
"""
import colorsys
import pathlib
import re
import shutil
import sys

from PIL import Image

TEXT = {".css", ".svg", ".rc", ".xpm"}
TEXT_NAMES = {"gtkrc", "themerc", "index.theme"}
SKIP = shutil.ignore_patterns(
    ".git", "node_modules", "Art", "kde", "cinnamon", "gnome-shell", "unity", "*.scss")


def shift(r, g, b):
    h, l, s = colorsys.rgb_to_hls(r / 255, g / 255, b / 255)
    if s < .2 or not .66 < h < .85:
        return r, g, b
    return tuple(round(v * 255) for v in colorsys.hls_to_rgb(184.7 / 360, l * .78, s * .87))


def hexa(m):
    return "#%02x%02x%02x" % shift(*(int(m[1][i:i + 2], 16) for i in (0, 2, 4)))


def rgb(m):
    return m[1] + ", ".join(map(str, shift(*map(int, m.group(2, 3, 4)))))


def image(f):
    b = Image.open(f).convert("RGBA")
    px, d = b.load(), {}
    for y in range(b.height):
        for x in range(b.width):
            p = px[x, y]
            if p[3]:
                if p not in d:
                    d[p] = shift(*p[:3]) + (p[3],)
                px[x, y] = d[p]
    b.save(f)


def main():
    old, new = map(pathlib.Path, sys.argv[1:3])
    shutil.copytree(old, new, symlinks=True, ignore=SKIP)
    for f in new.rglob("*"):
        if f.is_symlink() or not f.is_file():
            continue
        if f.suffix in TEXT or f.name in TEXT_NAMES:
            t = f.read_text(errors="surrogateescape")
            t = re.sub(r"#([0-9a-fA-F]{6})\b", hexa, t)
            t = re.sub(r"(rgba?\()(\d+), ?(\d+), ?(\d+)", rgb, t)
            if f == new / "index.theme":
                t = t.replace("Name=Dracula", "Name=Dracula-Blue")
            f.write_text(t, errors="surrogateescape")
        elif f.suffix == ".png" and f.stat().st_size < 50000:
            image(f)


if __name__ == "__main__":
    if len(sys.argv) != 3:
        sys.exit(__doc__)
    main()
