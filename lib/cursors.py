#!/usr/bin/env python3
"""Draws the NiceRice mouse cursors: window border outside, terminal background inside.

Usage: cursors.py TARGET [PREVIEW.png]   (needs only python3-pil)
"""
import math
import pathlib
import struct
import sys

from PIL import Image, ImageChops, ImageDraw

OUTER, INNER = (0x3E, 0xBC, 0xC8), (0x6F, 0xE9, 0xF3)   # active window border
FILL, OPACITY = (0x12, 0x10, 0x1A), 0.45                # terminal background, more see-through as the area is tiny
LINE = 0.8                                              # width of each border tone
SIZES = (24, 32, 48)
SS = 8                                                  # supersampling

ARROW = [(2, 1.5), (2, 19.5), (6.4, 15.6), (9.3, 22), (12.7, 20.5), (9.9, 14.3), (15.6, 14.3)]


def rot(points, deg):
    c, s = math.cos(math.radians(deg)), math.sin(math.radians(deg))
    return [(12 + (x - 12) * c - (y - 12) * s, 12 + (x - 12) * s + (y - 12) * c) for x, y in points]


def double(deg):   # convex parts, Pillow loses the shaft of a single rotated polygon
    return [("poly", rot(part, deg)) for part in (
        [(1, 12), (7.5, 5.5), (7.5, 18.5)], [(23, 12), (16.5, 5.5), (16.5, 18.5)],
        [(7, 9.8), (17, 9.8), (17, 14.2), (7, 14.2)])]


BEAM = [(8, 4), (15, 4), (15, 20), (8, 20)]
PLUS = [(10, 1.5), (14, 1.5), (14, 10), (22.5, 10), (22.5, 14), (14, 14),
        (14, 22.5), (10, 22.5), (10, 14), (1.5, 14), (1.5, 10), (10, 10)]
GLASS = [(5, 2), (19, 2), (19, 6.5), (14, 12), (19, 17.5), (19, 22), (5, 22), (5, 17.5), (10, 12), (5, 6.5)]


def hand(tops, bottom, thumb, cut):
    """Four upright fingers, a palm, a thumb and thin lines between the fingers."""
    x = (8, 11.7, 15.4, 19.1)
    return ([("line", c, 15, c, t + 2.2, 4.4) for c, t in zip(x, tops)]
            + [("round", 5.8, 11.5, 21.3, bottom, 4), ("line", 9, 18, *thumb, 4.2)]
            + [("cut", (a + b) / 2, max(t, u) + 1.5, (a + b) / 2, cut)
               for a, b, t, u in zip(x, x[1:], tops, tops[1:])])


# The classic link hand: long index finger, knuckles falling to the right, round palm
HAND = [("line", 9, 14, 9, 3.2, 4.4), ("line", 12.3, 14, 12.3, 8.2, 4.2), ("line", 15.3, 14, 15.3, 9.2, 4.2),
        ("line", 18.2, 15, 18.2, 10.6, 4.2), ("line", 5, 12, 10, 18.4, 4.4),
        ("round", 6.8, 9.8, 20.3, 23, 6.4), ("round", 6.8, 11.5, 20.3, 18, 1),
        ("cut", 10.75, 8, 10.75, 12.6), ("cut", 13.8, 9, 13.8, 12.8), ("cut", 16.75, 10, 16.75, 13)]
OPEN = hand((2.6, 1, 1.8, 4), 22.5, (3.2, 13), 12)
HALF = hand((5.8, 4.6, 5.2, 7), 22, (4.2, 14.2), 12.5)
FIST = hand((8.4, 7.6, 8, 9), 21.5, (6, 15.6), 13)
# The open hand closes once and then stays closed. The X server plays this by itself.
CLOSING = [(120, OPEN), (80, HALF), (3_600_000, FIST)]   # milliseconds, shapes
FORBIDDEN = [("ring", 1.5, 6.2), ("poly", rot([(4, 9.8), (20, 9.8), (20, 14.2), (4, 14.2)], 45))]

# name: (hotspot, shapes, badge lines, aliases)
CURSORS = {
    "left_ptr": ((2, 1.5), [("poly", ARROW)], [], "default arrow top_left_arrow context-menu"),
    "pointer": ((9, 1), HAND, [], "hand hand1 hand2 pointing_hand"),
    # Programs show these while hovering, so the hand stays open
    "grab": ((12, 12), OPEN, [], "openhand move all-scroll all-resize size_all"),
    # Only while the button is held, xfwm4 uses fleur for dragging windows
    "grabbing": ((12, 12), CLOSING, [],
                 "closedhand dnd-move dnd-none fleur"),
    "text": ((11.5, 12), [("poly", BEAM)], [], "xterm ibeam"),
    "vertical-text": ((12, 11.5), [("poly", rot(BEAM, 90))], [], ""),
    "crosshair": ((12, 12), [("poly", PLUS)], [], "cross tcross cross_reverse diamond_cross cell"),
    "wait": ((12, 12), [("poly", GLASS)], [], "watch"),
    "progress": ((2, 1.5), [("poly", ARROW)],
                 [[(16, 2), (22, 2), (16, 10), (22, 10), (16, 2)]], "left_ptr_watch half-busy"),
    "copy": ((2, 1.5), [("poly", ARROW)], [[(19, 2), (19, 10)], [(15, 6), (23, 6)]], "dnd-copy"),
    "help": ((2, 1.5), [("poly", ARROW)],
             [[(16.2, 3.6), (17.2, 2), (20.2, 2), (21.2, 3.8), (19, 6), (19, 7.4)], [(19, 9.6), (19, 10.2)]],
             "question_arrow whats_this"),
    "not-allowed": ((12, 12), FORBIDDEN, [], "no-drop forbidden circle crossed_circle dnd-no-drop"),
    "ew-resize": ((12, 12), double(0), [],
                  "sb_h_double_arrow h_double_arrow size_hor col-resize split_h e-resize w-resize left_side right_side"),
    "ns-resize": ((12, 12), double(90), [],
                  "sb_v_double_arrow v_double_arrow size_ver row-resize split_v n-resize s-resize top_side bottom_side"),
    "nwse-resize": ((12, 12), double(45), [],
                    "bd_double_arrow size_fdiag nw-resize se-resize top_left_corner bottom_right_corner"),
    "nesw-resize": ((12, 12), double(135), [],
                    "fd_double_arrow size_bdiag ne-resize sw-resize top_right_corner bottom_left_corner"),
}


def shrink(mask, r):
    out = mask
    for i in range(32):
        a = math.tau * i / 32
        out = ImageChops.darker(out, ImageChops.offset(mask, round(r * math.cos(a)), round(r * math.sin(a))))
    return out


def draw(shapes, badge, size):
    k, n = size * SS / 24, size * SS
    pad = 2 * SS   # keeps the wrap-around of offset() away from the shape
    p = lambda pts: [(round(x * k) + pad, round(y * k) + pad) for x, y in pts]   # Pillow draws gaps with fractions
    full = Image.new("L", (n + 2 * pad,) * 2)
    d = ImageDraw.Draw(full)
    for kind, *a in shapes:
        if kind == "poly":
            d.polygon(p(a[0]), fill=255)
        elif kind == "round":
            # Not rounded_rectangle(), it leaves hairlines when the radius is near half the width
            (x0, y0), (x1, y1) = p([a[:2], a[2:4]])
            q = round(a[4] * k)
            d.rectangle((x0 + q, y0, x1 - q, y1), fill=255)
            d.rectangle((x0, y0 + q, x1, y1 - q), fill=255)
            for cx in (x0, x1 - 2 * q):
                for cy in (y0, y1 - 2 * q):
                    d.ellipse((cx, cy, cx + 2 * q, cy + 2 * q), fill=255)
        elif kind == "cut":
            continue
        elif kind == "line":   # finger with round ends
            ends, q = p([a[:2], a[2:4]]), round(a[4] * k / 2)
            d.line(ends, fill=255, width=2 * q)
            for x, y in ends:
                d.ellipse((x - q, y - q, x + q, y + q), fill=255)
        else:
            d.ellipse(p([(a[0],) * 2, (24 - a[0],) * 2]), fill=255)
            d.ellipse(p([(a[1],) * 2, (24 - a[1],) * 2]), fill=0)
    mid = shrink(full, LINE * k)
    core = shrink(mid, LINE * k)
    for kind, *a in shapes:
        if kind == "cut":
            ImageDraw.Draw(core).line(p([a[:2], a[2:4]]), fill=0, width=round(1.2 * k))
    d = ImageDraw.Draw(mid)
    for line in badge:
        for dd in (ImageDraw.Draw(full), d):
            dd.line(p(line), fill=255, width=round(1.7 * k), joint="curve")
    # Coverage per tone, scaled down, then mixed as premultiplied colour
    box = (pad, pad, pad + n, pad + n)
    small = [m.crop(box).resize((size, size), Image.BOX).tobytes() for m in (full, mid, core)]
    out = []
    for f, m, c in zip(*small):
        parts = ((OUTER, f - m), (INNER, m - c), (FILL, c * OPACITY))
        out.append(tuple(round(sum(col[i] * w for col, w in parts) / 255) for i in range(3))
                   + (round(sum(w for _, w in parts)),))
    return out


def main():
    target = pathlib.Path(sys.argv[1])
    folder = target / "cursors"
    folder.mkdir(parents=True, exist_ok=True)
    (target / "index.theme").write_text(
        "[Icon Theme]\nName=NiceRice-Cursor\nComment=Cyan border, dark see-through inside\nInherits=Adwaita\n")
    strips = []
    for name, (hot, shapes, badge, aliases) in CURSORS.items():
        frames = shapes if isinstance(shapes[0][0], int) else [(0, shapes)]
        images = []
        for size in SIZES:
            hx, hy = (min(size - 1, int(v * size / 24)) for v in hot)
            for delay, parts in frames:
                px = draw(parts, badge, size)
                images.append((size, struct.pack("<9I", 36, 0xFFFD0002, size, 1, size, size, hx, hy, delay)
                               + b"".join(struct.pack("4B", b, g, r, a) for r, g, b, a in px)))
                im = Image.new("RGBA", (size, size))
                im.putdata([tuple(min(255, v * 255 // a) for v in (r, g, b)) + (a,) if a else (0,) * 4
                            for r, g, b, a in px])
                strips.append(im)
        pos, toc = 16 + 12 * len(images), b""
        for size, im in images:
            toc += struct.pack("<3I", 0xFFFD0002, size, pos)
            pos += len(im)
        (folder / name).unlink(missing_ok=True)   # never write through an old link
        (folder / name).write_bytes(struct.pack("<4s3I", b"Xcur", 16, 0x10000, len(images)) + toc
                                    + b"".join(im for _, im in images))
        for alias in aliases.split():
            link = folder / alias
            link.unlink(missing_ok=True)
            link.symlink_to(name)
    if len(sys.argv) > 2:
        rows = [[im for im in strips if im.width == size] for size in SIZES]
        sheet = Image.new("RGBA", (len(rows[0]) * 60, 80 * len(SIZES)))
        for y, row in enumerate(rows):
            for x, im in enumerate(row):
                sheet.paste(im, (x * 60 + 6, y * 80 + 16))
        sheet.save(sys.argv[2])


if __name__ == "__main__":
    main()
