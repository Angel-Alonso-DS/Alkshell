"""Measures the bar on a PPM screenshot (P6) of the headless output, black behind it.

Prints JSON {width, height, bar_height, left_margin, right_margin}: the bar is the
non-black area at the top; margins are measured on a row in the middle of the bar.
Usage: python3 -I geometry.py shot.ppm
"""
import json
import sys


def read_ppm(path):
    with open(path, "rb") as f:
        data = f.read()
    # Header: P6 <width> <height> <maxval>, whitespace-separated, then the raw pixels.
    fields, pos = [], 0
    while len(fields) < 4:
        while data[pos : pos + 1].isspace():
            pos += 1
        start = pos
        while not data[pos : pos + 1].isspace():
            pos += 1
        fields.append(data[start:pos])
    pos += 1
    assert fields[0] == b"P6" and fields[3] == b"255", fields
    return int(fields[1]), int(fields[2]), data[pos:]


def main():
    width, height, px = read_ppm(sys.argv[1])

    def lit(x, y):
        i = (y * width + x) * 3
        return px[i] or px[i + 1] or px[i + 2]

    mid = width // 2
    bar_height = 0
    while bar_height < height and lit(mid, bar_height):
        bar_height += 1
    row = bar_height // 2
    xs = [x for x in range(width) if lit(x, row)]
    print(json.dumps({
        "width": width,
        "height": height,
        "bar_height": bar_height,
        "left_margin": xs[0] if xs else None,
        "right_margin": width - 1 - xs[-1] if xs else None,
    }))


main()
