"""
Writes images/, PNGs of every colour type and depth made with Python's zlib, each with the pixels it's of beside it
(.rgba: red, green, blue and alpha, a byte each), and cases.hsc, the table of them. Run it in this folder:

    python -I make_cases.py
"""
import random
import struct
import zlib
from pathlib import Path

folder = Path(__file__).resolve().parent
images = folder / "images"
images.mkdir(exist_ok=True)
draw = random.Random(7)
# Each pass of an interlaced file: its first pixel, and how far apart they are across and down
ADAM7 = ((0, 0, 8, 8), (4, 0, 8, 8), (0, 4, 4, 8), (2, 0, 4, 4), (0, 2, 2, 4), (1, 0, 2, 2), (0, 1, 1, 2))
SAMPLES = {0: 1, 2: 3, 3: 1, 4: 2, 6: 4}


def chunk(name, data):
    return struct.pack(">I", len(data)) + name + data + struct.pack(">I", zlib.crc32(name + data))


def filtered(kind, row, above, step):
    out = bytearray([kind])
    for i, byte in enumerate(row):
        a = row[i - step] if i >= step else 0
        b = above[i]
        c = above[i - step] if i >= step else 0
        p = a + b - c
        near = min((abs(p - a), 0, a), (abs(p - b), 1, b), (abs(p - c), 2, c))[2]
        out.append((byte - [0, a, b, (a + b) // 2, near][kind]) & 255)
    return bytes(out)


def make(name, kind, depth, width, height, level=9, clear=False, parts=1, strategy=zlib.Z_DEFAULT_STRATEGY, adam7=False):
    top = (1 << depth) - 1
    palette = [tuple(draw.randrange(256) for _ in range(3)) for _ in range(min(top + 1, 200))]
    alphas = [draw.randrange(256) for _ in range(len(palette) // 2)]
    most = len(palette) - 1 if kind == 3 else top
    # Smooth with some noise, so that all of the filters and codes are used
    rows = []
    for y in range(height):
        rows.append([
            [min(most, max(0, (x * most // width + y * s + draw.randrange(3)) % (most + 1))) for s in range(SAMPLES[kind])]
            for x in range(width)
        ])
    see = rows[height // 2][width // 2]
    step = max(1, SAMPLES[kind] * depth // 8)
    raw = b""
    pixels = bytearray()
    for x0, y0, across, down in ADAM7 if adam7 else ((0, 0, 1, 1),):
        part = [row[x0::across] for row in rows[y0::down]] if x0 < width else []
        above = bytes((len(part[0]) * SAMPLES[kind] * depth + 7) // 8) if part else b""
        # The paeth filter first, which reads the most of the row above, that starts again with each pass
        for y, row in enumerate(part):
            bits = "".join(format(sample, f"0{depth}b") for pixel in row for sample in pixel)
            bits += "0" * (-len(bits) % 8)
            data = bytes(int(bits[i:i + 8], 2) for i in range(0, len(bits), 8))
            raw += filtered((4 - y) % 5 if adam7 else y % 5, data, above, step)
            above = data
    for row in rows:
        for pixel in row:
            eight = [s >> 8 if depth == 16 else s * 255 // top for s in pixel]
            if kind == 3:
                rgb, alpha = palette[pixel[0]], alphas[pixel[0]] if clear and pixel[0] < len(alphas) else 255
            else:
                rgb = eight[:3] if kind & 2 else eight[:1] * 3
                alpha = eight[-1] if kind & 4 else 0 if clear and pixel == see else 255
            pixels += bytes(rgb) + bytes([alpha])
    packer = zlib.compressobj(level, zlib.DEFLATED, 15, 9, strategy)
    packed = packer.compress(raw) + packer.flush()
    file = b"\x89PNG\r\n\x1a\n" + chunk(b"IHDR", struct.pack(">IIBBBBB", width, height, depth, kind, 0, 0, int(adam7)))
    file += chunk(b"tEXt", b"Comment\0skipped")
    if kind == 3:
        file += chunk(b"PLTE", b"".join(bytes(colour) for colour in palette))
    if clear:
        file += chunk(b"tRNS", bytes(alphas) if kind == 3 else b"".join(struct.pack(">H", s) for s in see))
    size = len(packed) // parts + 1
    for at in range(0, len(packed), size):
        file += chunk(b"IDAT", packed[at:at + size])
    file += chunk(b"IEND", b"")
    (images / f"{name}.png").write_bytes(file)
    (images / f"{name}.rgba").write_bytes(pixels)
    names.append((name, width, height))


names = []
for kind, depths in ((0, (1, 2, 4, 8, 16)), (2, (8, 16)), (3, (1, 2, 4, 8)), (4, (8, 16)), (6, (8, 16))):
    for depth in depths:
        make(f"kind{kind}_depth{depth}", kind, depth, 13, 7)
        if kind in (0, 2, 3):
            make(f"kind{kind}_depth{depth}_clear", kind, depth, 13, 7, clear=True)
make("codes", 6, 8, 60, 50)
make("stored", 2, 8, 60, 50, level=0)
make("fixed", 2, 8, 60, 50, strategy=zlib.Z_FIXED)
make("no_repeats", 2, 8, 60, 50, strategy=zlib.Z_HUFFMAN_ONLY)
make("parts", 6, 8, 60, 50, parts=7)
make("one", 6, 8, 1, 1)
# Interlaced: every size to 8 by 8 has passes with nothing in them, of which these are the most different
make("passes_depth1", 0, 1, 13, 11, adam7=True)
make("passes_palette", 3, 2, 21, 9, clear=True, adam7=True)
make("passes_depth16", 2, 16, 10, 17, clear=True, adam7=True)
make("passes", 6, 8, 60, 50, adam7=True)
for width, height in ((1, 1), (2, 1), (1, 2), (3, 5), (5, 3), (4, 8), (8, 4), (9, 9)):
    make(f"passes_{width}_by_{height}", 6, 8, width, height, adam7=True)

lines = ["package png_test", "", "// Written by make_cases.py", ""]
for name, _, _ in names:
    upper = name.upper()
    lines.append(f'{upper}_PNG :: #file_data("images/{name}.png")')
    lines.append(f'{upper}_RGBA :: #file_data("images/{name}.rgba")')
lines += ["", "/** Every one of images/. */", "CASES :: Case.["]
for name, width, height in names:
    upper = name.upper()
    lines.append(
        f'    .{{name = "{name}", png = {upper}_PNG, rgba = {upper}_RGBA, width = {width}, height = {height}}},')
lines[-1] = lines[-1][:-1]
lines += ["]", ""]
(folder / "cases.hsc").write_text("\n".join(lines), encoding="utf-8", newline="\n")
