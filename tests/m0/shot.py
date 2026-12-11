"""Measures PPM screenshots (P6) of the headless sway output, black behind the shell.

  shot.py bbox <ppm> <y0>             bounding box of the non-black pixels from row y0 down
  shot.py runs <ppm> <y> <hex> <tol>  runs of pixels within <tol> per channel of <hex>, on row y
  shot.py px <ppm> <x> <y>            colour of one pixel
All answers are JSON. Usage: python3 -I shot.py ...
"""
import json
import sys


def read_ppm(path):
    with open(path, "rb") as f:
        data = f.read()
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
    cmd, path = sys.argv[1], sys.argv[2]
    width, height, px = read_ppm(path)

    def at(x, y):
        i = (y * width + x) * 3
        return px[i], px[i + 1], px[i + 2]

    if cmd == "bbox":
        y0 = int(sys.argv[3])
        xs, ys = [], []
        for y in range(y0, height):
            for x in range(width):
                if any(at(x, y)):
                    xs.append(x)
                    ys.append(y)
        print(json.dumps({"x0": min(xs), "x1": max(xs), "y0": min(ys), "y1": max(ys), "width": width, "height": height} if xs else {"empty": True, "width": width, "height": height}))
    elif cmd == "runs":
        y, want, tol = int(sys.argv[3]), sys.argv[4].lstrip("#"), int(sys.argv[5])
        rgb = [int(want[i : i + 2], 16) for i in (0, 2, 4)]
        runs, start = [], None
        for x in range(width + 1):
            hit = x < width and all(abs(a - b) <= tol for a, b in zip(at(x, y), rgb))
            if hit and start is None:
                start = x
            elif not hit and start is not None:
                runs.append([start, x - 1])
                start = None
        print(json.dumps(runs))
    elif cmd == "px":
        print(json.dumps(list(at(int(sys.argv[3]), int(sys.argv[4])))))


main()
