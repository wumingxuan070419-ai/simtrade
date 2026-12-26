#!/usr/bin/env python3
"""Generate the original 1024x1024 app icon with only the standard library.

The GitHub snapshot push only carries UTF-8 text files, so CI regenerates
the PNG icon from this script before building.
"""
import struct
import zlib
from pathlib import Path

W = H = 1024
pixels = bytearray(W * H * 3)


def set_px(x, y, color):
    if 0 <= x < W and 0 <= y < H:
        i = (y * W + x) * 3
        pixels[i:i + 3] = bytes(color)


def rect(x0, y0, x1, y1, color):
    for y in range(max(0, y0), min(H, y1)):
        for x in range(max(0, x0), min(W, x1)):
            set_px(x, y, color)


def thick_line(x0, y0, x1, y1, color, width=14):
    steps = max(abs(x1 - x0), abs(y1 - y0), 1)
    r = width // 2
    for s in range(steps + 1):
        cx = x0 + (x1 - x0) * s // steps
        cy = y0 + (y1 - y0) * s // steps
        rect(cx - r, cy - r, cx + r, cy + r, color)


# Deep-sea gradient background
for y in range(H):
    row = bytes((4, 10 + 22 * y // H, 26 + 48 * y // H)) * W
    pixels[y * W * 3:(y + 1) * W * 3] = row

# Candles
candles = [(180, 620, 760), (330, 520, 680), (480, 560, 720),
           (630, 380, 560), (780, 280, 470)]
for i, (x, top, bottom) in enumerate(candles):
    color = (0, 220, 190) if i % 2 == 0 else (255, 90, 90)
    thick_line(x + 45, top - 70, x + 45, bottom + 70, color, 16)
    rect(x, top, x + 90, bottom, color)

# Wave line
points = [(90, 800), (300, 720), (500, 760), (700, 610), (940, 470)]
for (x0, y0), (x1, y1) in zip(points, points[1:]):
    thick_line(x0, y0, x1, y1, (0, 200, 255), 26)
for x, y in points:
    rect(x - 20, y - 20, x + 20, y + 20, (180, 240, 255))

raw = b"".join(b"\x00" + bytes(pixels[y * W * 3:(y + 1) * W * 3]) for y in range(H))


def chunk(tag, data):
    body = tag + data
    return struct.pack(">I", len(data)) + body + struct.pack(">I", zlib.crc32(body) & 0xFFFFFFFF)


png = (b"\x89PNG\r\n\x1a\n"
       + chunk(b"IHDR", struct.pack(">IIBBBBB", W, H, 8, 2, 0, 0, 0))
       + chunk(b"IDAT", zlib.compress(raw, 9))
       + chunk(b"IEND", b""))

out = Path(__file__).resolve().parent.parent / "App/Assets.xcassets/AppIcon.appiconset/icon-1024.png"
out.parent.mkdir(parents=True, exist_ok=True)
out.write_bytes(png)
print(f"icon written: {out} ({len(png)} bytes)")
