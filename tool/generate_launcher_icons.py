#!/usr/bin/env python3
"""Generate the Opencode legacy launcher icons (mipmap PNGs).

Uses only the Python standard library, so CI or a fresh checkout can rebuild the
icons without installing Pillow or any Android tooling:

    python3 tool/generate_launcher_icons.py

The mark is the same geometric "O" as `lib/shared/widgets/opencode_logo.dart`: a
heavy ring cut open at 3 o'clock with a dot in the opening. Keep the two in sync
if the shape changes; the adaptive-icon vector lives in
android/app/src/main/res/drawable/ic_launcher_foreground.xml.
"""

from __future__ import annotations

import math
import os
import struct
import zlib

# OpenCode blue, matching AppColors.accent / AppColors.accentDark.
ACCENT = (0x00, 0x7A, 0xFF)
ACCENT_DARK = (0x00, 0x62, 0xCC)
WHITE = (0xFF, 0xFF, 0xFF)

# Ring geometry as fractions of the icon box (matches the Flutter OpencodeLogo).
RING_RADIUS = 0.285
STROKE_HALF_WIDTH = 0.155 / 2.0
DOT_RADIUS = 0.155 * 0.42
GAP_HALF_ANGLE = 0.30  # radians either side of 3 o'clock
CORNER_RADIUS = 0.26
SUPERSAMPLE = 4

DENSITIES = {
    "mdpi": 48,
    "hdpi": 72,
    "xhdpi": 96,
    "xxhdpi": 144,
    "xxxhdpi": 192,
}


def rounded_square_distance(px: float, py: float, radius: float) -> float:
    dx = abs(px - 0.5) - (0.5 - radius)
    dy = abs(py - 0.5) - (0.5 - radius)
    ax, ay = max(dx, 0.0), max(dy, 0.0)
    return (ax * ax + ay * ay) ** 0.5 + min(max(dx, dy), 0.0) - radius


def glyph_distance(px: float, py: float) -> float:
    """Signed distance to the "O" mark: negative inside the ink."""
    dx, dy = px - 0.5, py - 0.5
    distance_from_centre = (dx * dx + dy * dy) ** 0.5
    angle = math.atan2(dy, dx)

    # The opening: the ring is simply absent here, which is why the gap has hard
    # edges instead of being painted over.
    in_gap = abs(angle) < GAP_HALF_ANGLE and distance_from_centre < RING_RADIUS
    ring = 1e9 if in_gap else abs(distance_from_centre - RING_RADIUS) - STROKE_HALF_WIDTH

    dot_dx = px - (0.5 + RING_RADIUS * 0.98)
    dot_dy = py - 0.5
    dot = (dot_dx * dot_dx + dot_dy * dot_dy) ** 0.5 - DOT_RADIUS

    return min(ring, dot)


def mix(first, second, amount: float):
    amount = max(0.0, min(1.0, amount))
    return tuple(round(first[i] + (second[i] - first[i]) * amount) for i in range(3))


def render(size: int):
    step = 1.0 / (size * SUPERSAMPLE)
    half_step = step / 2.0
    samples = SUPERSAMPLE * SUPERSAMPLE
    rows = []
    for y in range(size):
        row = []
        for x in range(size):
            inside_background = 0
            inside_glyph = 0
            for sy in range(SUPERSAMPLE):
                py = (y * SUPERSAMPLE + sy) * step + half_step
                for sx in range(SUPERSAMPLE):
                    px = (x * SUPERSAMPLE + sx) * step + half_step
                    if rounded_square_distance(px, py, CORNER_RADIUS) <= 0:
                        inside_background += 1
                        if glyph_distance(px, py) <= 0:
                            inside_glyph += 1
            if inside_background == 0:
                row.append((0, 0, 0, 0))
                continue
            background_alpha = inside_background / samples
            background = mix(ACCENT, ACCENT_DARK, (y + 0.5) / size)
            if inside_glyph == 0:
                row.append((background[0], background[1], background[2], round(255 * background_alpha)))
            else:
                colour = mix(background, WHITE, (inside_glyph / samples) / background_alpha)
                row.append((colour[0], colour[1], colour[2], round(255 * background_alpha)))
        rows.append(row)
    return rows


def write_png(path: str, size: int, rows) -> None:
    raw = bytearray()
    for row in rows:
        raw.append(0)
        for pixel in row:
            raw.extend(pixel)

    def chunk(tag: bytes, data: bytes) -> bytes:
        return struct.pack(">I", len(data)) + tag + data + struct.pack(">I", zlib.crc32(tag + data) & 0xFFFFFFFF)

    header = struct.pack(">IIBBBBB", size, size, 8, 6, 0, 0, 0)
    payload = (
        b"\x89PNG\r\n\x1a\n"
        + chunk(b"IHDR", header)
        + chunk(b"IDAT", zlib.compress(bytes(raw), 9))
        + chunk(b"IEND", b"")
    )
    with open(path, "wb") as handle:
        handle.write(payload)


def main() -> None:
    here = os.path.dirname(os.path.abspath(__file__))
    resources = os.path.normpath(os.path.join(here, "..", "android", "app", "src", "main", "res"))
    for density, size in DENSITIES.items():
        directory = os.path.join(resources, "mipmap-" + density)
        os.makedirs(directory, exist_ok=True)
        target = os.path.join(directory, "ic_launcher.png")
        write_png(target, size, render(size))
        print("wrote %s (%dx%d)" % (target, size, size))


if __name__ == "__main__":
    main()
