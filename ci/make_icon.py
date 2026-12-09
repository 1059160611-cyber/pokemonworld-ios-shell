# -*- coding: utf-8 -*-
"""生成 1024x1024 的精灵球 AppIcon（纯标准库，无 PIL、无网络）。

CI 里优先用项目自己的 512 图标放大；这个脚本只是网络拿不到图标时的兜底，
保证 Assets.car 里一定有一张合法的 AppIcon，不至于让 xcodebuild 报错。

用法：python3 ci/make_icon.py out.png [size]
"""
import struct
import sys
import zlib


def png_write(path: str, w: int, h: int, rgb_rows) -> None:
    raw = bytearray()
    for row in rgb_rows:
        raw.append(0)  # filter type 0
        raw.extend(row)

    def chunk(tag: bytes, data: bytes) -> bytes:
        return struct.pack(">I", len(data)) + tag + data + struct.pack(">I", zlib.crc32(tag + data) & 0xFFFFFFFF)

    ihdr = struct.pack(">IIBBBBB", w, h, 8, 2, 0, 0, 0)
    out = b"\x89PNG\r\n\x1a\n" + chunk(b"IHDR", ihdr) + chunk(b"IDAT", zlib.compress(bytes(raw), 9)) + chunk(b"IEND", b"")
    with open(path, "wb") as f:
        f.write(out)


def ball_color(u: float, v: float):
    """u,v in [0,1]；返回 (r,g,b)。"""
    bg = (18, 20, 24)
    cx, cy, rad = 0.5, 0.5, 0.40
    dx, dy = u - cx, v - cy
    d = (dx * dx + dy * dy) ** 0.5
    if d > rad + 0.012:
        return bg
    if d > rad - 0.012:
        return (24, 24, 28)
    if abs(dy) <= 0.035:
        return (24, 24, 28)
    if dy < 0:
        body = (214, 60, 52)
    else:
        body = (242, 242, 236)
    bd = (dx * dx + dy * dy) ** 0.5
    if bd <= 0.115:
        if bd > 0.098:
            return (24, 24, 28)
        if bd > 0.062:
            return (242, 242, 236)
        if bd > 0.040:
            return (24, 24, 28)
        return (226, 226, 220)
    return body


def main() -> int:
    path = sys.argv[1] if len(sys.argv) > 1 else "icon-1024.png"
    size = int(sys.argv[2]) if len(sys.argv) > 2 else 1024
    ss = 2  # 2x2 超采样
    inv = 1.0 / (size * ss)
    rows = []
    for y in range(size):
        row = bytearray()
        for x in range(size):
            ar = ag = ab = 0
            for sy in range(ss):
                for sx in range(ss):
                    u = (x * ss + sx + 0.5) * inv
                    v = (y * ss + sy + 0.5) * inv
                    c = ball_color(u, v)
                    ar += c[0]
                    ag += c[1]
                    ab += c[2]
            n = ss * ss
            row += bytes((ar // n, ag // n, ab // n))
        rows.append(row)
    png_write(path, size, size, rows)
    print(f"OK {path} {size}x{size}")
    return 0


if __name__ == "__main__":
    sys.exit(main())
