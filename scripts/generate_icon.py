#!/usr/bin/env python3
"""Generate a clean 1024x1024 blue-white waveform PNG AppIcon with zero third-party deps."""
import math
import os
import struct
import zlib

WIDTH = 1024
HEIGHT = 1024

OUT_PATH = os.path.join(
    os.path.dirname(os.path.dirname(os.path.abspath(__file__))),
    "ZhiYaoRecorder",
    "Assets.xcassets",
    "AppIcon.appiconset",
    "AppIcon.png",
)


def make_chunk(chunk_type: bytes, data: bytes) -> bytes:
    crc = zlib.crc32(chunk_type + data) & 0xFFFFFFFF
    return struct.pack(">I", len(data)) + chunk_type + data + struct.pack(">I", crc)


def render_icon() -> bytes:
    # Vertical waveform bar specs: (center_x_norm, half_height_norm)
    bars = [
        (0.24, 0.08),
        (0.32, 0.17),
        (0.40, 0.12),
        (0.48, 0.27),
        (0.56, 0.21),
        (0.64, 0.15),
        (0.72, 0.23),
        (0.80, 0.09),
    ]
    bar_half_w = 0.024

    rows = []
    for y in range(HEIGHT):
        ny = y / (HEIGHT - 1)
        row = bytearray([0])  # filter type 0
        # Soft blue gradient background
        bg_r = int(18 + (30 - 18) * ny)
        bg_g = int(96 + (62 - 96) * ny)
        bg_b = int(176 + (136 - 176) * ny)

        for x in range(WIDTH):
            nx = x / (WIDTH - 1)
            r, g, b = bg_r, bg_g, bg_b

            # Subtle radial glow in center
            dx = nx - 0.5
            dy = ny - 0.5
            dist = math.sqrt(dx * dx + dy * dy)
            if dist < 0.55:
                glow = (1.0 - dist / 0.55) ** 2 * 0.18
                r = min(255, int(r + (255 - r) * glow))
                g = min(255, int(g + (255 - g) * glow))
                b = min(255, int(b + (255 - b) * glow))

            # Draw rounded waveform bars in pure white
            in_bar = False
            for cx, hh in bars:
                bx = abs(nx - cx)
                by = abs(ny - 0.5)
                if bx <= bar_half_w and by <= hh:
                    if by <= hh - bar_half_w:
                        in_bar = True
                        break
                    else:
                        cap_dy = by - (hh - bar_half_w)
                        if bx * bx + cap_dy * cap_dy <= bar_half_w * bar_half_w:
                            in_bar = True
                            break

            if in_bar:
                r, g, b = 255, 255, 255

            row.extend((r, g, b))
        rows.append(bytes(row))

    raw = b"".join(rows)
    compressed = zlib.compress(raw, level=9)
    ihdr = struct.pack(">IIBBBBB", WIDTH, HEIGHT, 8, 2, 0, 0, 0)
    png = b"\x89PNG\r\n\x1a\n"
    png += make_chunk(b"IHDR", ihdr)
    png += make_chunk(b"IDAT", compressed)
    png += make_chunk(b"IEND", b"")
    return png


def main():
    os.makedirs(os.path.dirname(OUT_PATH), exist_ok=True)
    data = render_icon()
    with open(OUT_PATH, "wb") as f:
        f.write(data)
    print(f"Generated {OUT_PATH} ({len(data)} bytes)")


if __name__ == "__main__":
    main()
