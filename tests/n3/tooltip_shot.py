"""Checks the tooltip on a PPM screenshot (P6) of the headless output, black behind the shell.

  tooltip_shot.py <ppm> <bar_height> <button_centre_x> <width> <height> <border_hex> <bg_hex>

The bar's window ends at row bar_height - 1; the tooltip hangs from row bar_height. Prints JSON:
the bounding box of the lit pixels from row bar_height + 1 down, its centre against the button's,
the border and background colours at fixed points, and how many interior pixels are neither.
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
    return int(fields[1]), int(fields[2]), data[pos:]


def main():
    path, bar_h, cx, w, h = sys.argv[1], int(sys.argv[2]), float(sys.argv[3]), int(sys.argv[4]), int(sys.argv[5])
    border = [int(sys.argv[6].lstrip("#")[i : i + 2], 16) for i in (0, 2, 4)]
    bg = [int(sys.argv[7].lstrip("#")[i : i + 2], 16) for i in (0, 2, 4)]
    width, height, px = read_ppm(path)

    def at(x, y):
        i = (y * width + x) * 3
        return [px[i], px[i + 1], px[i + 2]]

    def near(a, b, tol=3):
        return all(abs(p - q) <= tol for p, q in zip(a, b))

    xs, ys = [], []
    for y in range(bar_h + 1, height):
        for x in range(width):
            if any(at(x, y)):
                xs.append(x)
                ys.append(y)
    if not xs:
        print(json.dumps({"empty": True}))
        return
    x0, x1, y1 = min(xs), max(xs), max(ys)
    ymid = bar_h + h // 2
    xc = round((x0 + x1) / 2)
    # Interior: inside the 2 px border, one row in from the top and bottom (rows with a straight edge).
    ix0, ix1, iy0, iy1 = x0 + 4, x1 - 4, bar_h + 3, bar_h + h - 4
    text = sum(1 for y in range(iy0, iy1 + 1) for x in range(ix0, ix1 + 1) if not near(at(x, y), bg, 8))
    print(
        json.dumps(
            {
                "empty": False,
                "x0": x0,
                "x1": x1,
                "y1": y1,
                "box_width": x1 - x0 + 1,
                "box_height": y1 - bar_h + 1,
                "centre_error": abs((x0 + x1) / 2 - cx),
                "left_border_ok": near(at(x0, ymid), border) and near(at(x0 + 1, ymid), border),
                "top_border_ok": near(at(xc, bar_h), border) and near(at(xc, bar_h + 1), border),
                "background_ok": near(at(x0 + 3, ymid), bg),
                "text_pixels": text,
            }
        )
    )


if __name__ == "__main__":
    main()
