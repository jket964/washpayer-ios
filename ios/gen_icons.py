#!/usr/bin/env python3
# -*- coding: utf-8 -*-
"""生成 iOS 应用图标（纯标准库，不依赖 PIL）。
输出到 ios/WashpayerLoop/Icons/：
  AppIcon60x60@1x.png (60)  AppIcon60x60@2x.png (120)  AppIcon60x60@3x.png (180)  AppIcon1024.png (1024)
设计：绿底(#1f7a4d) + 白色闪电（与安卓版图标一致），3x 超采样抗锯齿。
"""
import os
import struct
import zlib

OUT_DIR = os.path.join(os.path.dirname(os.path.abspath(__file__)), "WashpayerLoop", "Icons")
BG = (0x1f, 0x7a, 0x4d)
FG = (0xff, 0xff, 0xff)

# 192x192 设计坐标系下的闪电多边形
BOLT = [(118, 14), (52, 110), (92, 110), (74, 178), (146, 82), (104, 82), (128, 14)]
DESIGN = 192.0


def in_poly(x, y, poly):
    inside = False
    n = len(poly)
    j = n - 1
    for i in range(n):
        xi, yi = poly[i]
        xj, yj = poly[j]
        if ((yi > y) != (yj > y)) and (x < (xj - xi) * (y - yi) / (yj - yi + 1e-12) + xi):
            inside = not inside
        j = i
    return inside


def render(size):
    ss = 3
    big = size * ss
    scale = DESIGN / big
    rows = bytearray()
    for y in range(size):
        rows.append(0)  # PNG filter type 0
        for x in range(size):
            hit = 0
            for dy in range(ss):
                py = (y * ss + dy + 0.5) * scale
                for dx in range(ss):
                    px = (x * ss + dx + 0.5) * scale
                    if in_poly(px, py, BOLT):
                        hit += 1
            if hit == 0:
                rows += bytes(BG)
            elif hit == ss * ss:
                rows += bytes(FG)
            else:
                t = hit / float(ss * ss)
                rows += bytes((int(BG[0] + (FG[0] - BG[0]) * t),
                               int(BG[1] + (FG[1] - BG[1]) * t),
                               int(BG[2] + (FG[2] - BG[2]) * t)))
    return bytes(rows)


def png_chunk(tag, data):
    return struct.pack(">I", len(data)) + tag + data + struct.pack(">I", zlib.crc32(tag + data) & 0xffffffff)


def write_png(path, size):
    raw = render(size)
    ihdr = struct.pack(">IIBBBBB", size, size, 8, 2, 0, 0, 0)  # 8-bit RGB
    png = b"\x89PNG\r\n\x1a\n" + png_chunk(b"IHDR", ihdr) + png_chunk(b"IDAT", zlib.compress(raw, 9)) + png_chunk(b"IEND", b"")
    with open(path, "wb") as f:
        f.write(png)
    return len(png)


def main():
    os.makedirs(OUT_DIR, exist_ok=True)
    targets = [
        ("AppIcon60x60@1x.png", 60),
        ("AppIcon60x60@2x.png", 120),
        ("AppIcon60x60@3x.png", 180),
        ("AppIcon1024.png", 1024),
    ]
    for name, size in targets:
        n = write_png(os.path.join(OUT_DIR, name), size)
        print("%-24s %4dpx  %d bytes" % (name, size, n))


if __name__ == "__main__":
    main()
