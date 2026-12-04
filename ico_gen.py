# -*- coding: utf-8 -*-
"""生成一个简单的 32x32 图标（纯标准库，无依赖）"""
import struct

SIZE = 32
NAVY = (0x1F, 0x27, 0x33)
BLUE = (0x3F, 0x6F, 0xD8)
GREEN = (0x22, 0xA0, 0x6B)


def in_round_rect(x, y, x0, y0, x1, y1, r):
    if x < x0 or x > x1 or y < y0 or y > y1:
        return False
    # 四角圆角
    for cx, cy in ((x0 + r, y0 + r), (x1 - r, y0 + r), (x0 + r, y1 - r), (x1 - r, y1 - r)):
        if (x < x0 + r and y < y0 + r and cx == x0 + r and cy == y0 + r) or \
           (x > x1 - r and y < y0 + r and cx == x1 - r and cy == y0 + r) or \
           (x < x0 + r and y > y1 - r and cx == x0 + r and cy == y1 - r) or \
           (x > x1 - r and y > y1 - r and cx == x1 - r and cy == y1 - r):
            if (x - cx) ** 2 + (y - cy) ** 2 > r * r:
                return False
    return True


def build():
    px = [[(0, 0, 0, 0)] * SIZE for _ in range(SIZE)]

    # 背景：圆角深色方块
    for y in range(SIZE):
        for x in range(SIZE):
            if in_round_rect(x, y, 1, 1, SIZE - 2, SIZE - 2, 7):
                px[y][x] = NAVY + (255,)

    # 两条横向胶囊：上蓝（境外流量）下绿（直连）
    def pill(x0, y0, x1, y1, r, color):
        for y in range(y0, y1 + 1):
            for x in range(x0, x1 + 1):
                dx = min(abs(x - (x0 + r)), abs(x - (x1 - r))) if x0 + r <= x <= x1 - r else 0
                if x < x0 + r:
                    dx = x0 + r - x
                elif x > x1 - r:
                    dx = x - (x1 - r)
                else:
                    dx = 0
                if y < y0 + r:
                    dy = y0 + r - y
                elif y > y1 - r:
                    dy = y - (y1 - r)
                else:
                    dy = 0
                if dx * dx + dy * dy <= r * r:
                    px[y][x] = color + (255,)

    pill(6, 8, 25, 14, 3, BLUE)
    pill(6, 18, 25, 24, 3, GREEN)
    return px


def write_ico(path, px):
    hdr = struct.pack('<HHH', 0, 1, 1)
    # BMP：高度要 ×2（含 AND mask）
    bi = struct.pack('<IiiHHIIiiII', 40, SIZE, SIZE * 2, 1, 32, 0, 0, 0, 0, 0, 0)
    body = b''
    for y in range(SIZE - 1, -1, -1):          # 自下而上
        for x in range(SIZE):
            r, g, b, a = px[y][x]
            body += struct.pack('<BBBB', b, g, r, a)
    and_mask = b'\x00' * (4 * SIZE)            # 全 0 = 不透明
    img = bi + body + and_mask
    entry = struct.pack('<BBBBHHII', SIZE, SIZE, 0, 0, 1, 32, len(img), 6 + 16)
    with open(path, 'wb') as f:
        f.write(hdr + entry + img)
    return len(img)


if __name__ == '__main__':
    import sys
    out = sys.argv[1] if len(sys.argv) > 1 else 'mihomo.ico'
    n = write_ico(out, build())
    print("写入", out, n, "字节图像数据")
