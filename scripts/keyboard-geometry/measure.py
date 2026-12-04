#!/usr/bin/env python3
"""Measure the Ouispr keyboard's top band from simulator screenshots, and check it.

Used by scripts/keyboard-geometry-check.sh. Standard library only: each PNG is turned
into an uncompressed BMP by `sips` (macOS), which Python reads without a decoder.

    measure.py measure <png> <screen-width-pt> <screen-height-pt>   -> one JSON line
    measure.py check <dir>                                          -> table, exit 0/1

`check` reads <dir>/<scenario>.json for every scenario and the reference values from
the environment (GEO_*), which the shell script sets at its top.

What is measured, in points, from the pixels (dark appearance):

- keyTop: top edge of the top letter row (first row crossed by ten key-wide shapes).
- gapAZ, gapOP: centres of the gaps between the first two and the last two keys.
- menu, mic: bounding box of the bright ink of the ☰ (left 70 pt) and the mic (right
  70 pt) above the keys.
- rim: the system glass's top edge, its one-row bright line, found by walking up from
  the keys in six columns clear of the end glyphs (median of the columns).
- menu, mic are searched inside the glass only (rim to keys), near-white ink only.
- band = keyTop - rim; ratio = (glyph centre - rim) / band; inkAbove = glyph top - rim;
  inkBelow = keyTop - glyph bottom; total = screen height - rim (the keyboard's height).
"""
import json
import os
import struct
import subprocess
import sys
import tempfile


class Image:
    def __init__(self, png):
        with tempfile.TemporaryDirectory() as tmp:
            bmp = os.path.join(tmp, "shot.bmp")
            subprocess.run(["sips", "-s", "format", "bmp", png, "--out", bmp],
                           check=True, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
            # sips exits 0 even when it cannot read its input.
            if not os.path.exists(bmp):
                raise SystemExit(f"sips could not convert {png}")
            data = open(bmp, "rb").read()
        offset = struct.unpack_from("<I", data, 10)[0]
        header = struct.unpack_from("<I", data, 14)[0]
        self.w, h = struct.unpack_from("<ii", data, 18)
        bpp = struct.unpack_from("<H", data, 28)[0]
        compression = struct.unpack_from("<I", data, 30)[0]
        if bpp not in (24, 32):
            raise SystemExit(f"unsupported BMP depth {bpp} for {png}")
        self.top_down = h < 0
        self.h = abs(h)
        self.bpp = bpp // 8
        self.stride = (self.w * self.bpp + 3) & ~3
        # Channel byte positions: BI_BITFIELDS (3) carries masks right after the 40-byte
        # header; plain BI_RGB is BGR(A).
        if compression == 3 and header >= 52:
            masks = struct.unpack_from("<III", data, 54)
            self.r, self.g, self.b = (m.bit_length() // 8 - 1 for m in masks)
        else:
            self.r, self.g, self.b = 2, 1, 0
        self.data = memoryview(data)[offset:]

    def rgb(self, x, y):
        row = y if self.top_down else self.h - 1 - y
        i = row * self.stride + x * self.bpp
        d = self.data
        return d[i + self.r], d[i + self.g], d[i + self.b]

    def lum(self, x, y):
        r, g, b = self.rgb(x, y)
        return r * 0.299 + g * 0.587 + b * 0.114


def segments(flags, min_len):
    out, start = [], None
    for i, v in enumerate(flags):
        if v and start is None:
            start = i
        elif not v and start is not None:
            if i - start >= min_len:
                out.append((start, i))
            start = None
    if start is not None and len(flags) - start >= min_len:
        out.append((start, len(flags)))
    return out


def median(values):
    s = sorted(values)
    return s[len(s) // 2]


def measure(png, width_pt, height_pt):
    im = Image(png)
    sc = im.w / width_pt
    # Glass colour: the empty glass under the bottom row, between the globe and the home
    # indicator (the indicator, lighter, sits at the centre on some captures).
    glass = median([im.lum(x, y) for y in range(im.h - int(14 * sc), im.h - int(7 * sc))
                    for x in range(int(im.w * 0.18), int(im.w * 0.27), 4)])
    key_len = int(im.w * 0.055)
    # Keys are lighter than the glass (dark appearance: ~60 against ~31-34). The glass
    # between keys takes a tint from what is behind it (up to ~44 over Safari's
    # favourites), so the threshold sits between the two, relative to the glass.
    key_min = glass + 10
    key_top = None
    for y in range(int(im.h * 0.45), im.h - 10):
        row = [im.lum(x, y) > key_min for x in range(im.w)]
        if len(segments(row, key_len)) >= 10:
            key_top = y
            break
    if key_top is None:
        return {"error": "no key row found"}
    # The keys' rounded corners make their first rows narrower than a key: walk up to
    # the first row that still crosses ten (shorter) key shapes, the visible top edge.
    while key_top > 0 and len(segments([im.lum(x, key_top - 1) > key_min for x in range(im.w)],
                                       int(im.w * 0.02))) >= 10:
        key_top -= 1
    y_keys = key_top + int(8 * sc)
    keys = segments([im.lum(x, y_keys) > key_min for x in range(im.w)], key_len)
    if len(keys) != 10:
        return {"error": f"top row has {len(keys)} keys, expected 10"}
    gap_az = (keys[0][1] + keys[1][0]) / 2 / sc
    gap_op = (keys[8][1] + keys[9][0]) / 2 / sc

    kt = key_top / sc

    # Glass rim first, independently of the glyphs: walking up from just above the keys,
    # the glass's top edge is a one-row bright line (about 25 levels over the glass just
    # under it), sharper than anything blurred behind the glass. Several columns, away
    # from the ends' glyphs; the median ignores one that crosses centre content.
    rims = []
    for xpt in (70, 85, 100, width_pt - 100, width_pt - 85, width_pt - 70):
        xc = int(xpt * sc)
        col = lambda y: sum(im.lum(x, y) for x in range(xc - 3, xc + 3)) / 6
        y = key_top - int(3 * sc)
        while y > int(kt * sc - 120 * sc):
            if col(y) - col(y + 2) > 15 and col(y) - col(y + 3) > 15:
                rims.append(y / sc)
                break
            y -= 1
    if len(rims) < 3:
        return {"error": "glass top edge not found", "keyTop": round(kt, 1)}
    rim = median(rims)

    def ink(x0, x1):
        # Near-white ink only, inside the glass: nothing behind the glass or above it.
        y0, y1 = int((rim + 2) * sc), key_top - 2
        xs, ys = [], []
        for y in range(y0, y1):
            for x in range(x0, x1):
                r, g, b = im.rgb(x, y)
                if r * 0.299 + g * 0.587 + b * 0.114 > 190 and max(r, g, b) - min(r, g, b) < 40:
                    xs.append(x)
                    ys.append(y)
        if not xs:
            return None
        return {"left": min(xs) / sc, "right": (max(xs) + 1) / sc,
                "top": min(ys) / sc, "bottom": (max(ys) + 1) / sc,
                "cx": (min(xs) + max(xs) + 1) / 2 / sc, "cy": (min(ys) + max(ys) + 1) / 2 / sc}

    menu = ink(0, int(70 * sc))
    mic = ink(im.w - int(70 * sc), im.w)
    if menu is None or mic is None:
        return {"error": "☰ or mic ink not found in the band (Ouispr keyboard not shown?)",
                "keyTop": round(kt, 1), "rim": round(rim, 1)}
    band = kt - rim
    cy = (menu["cy"] + mic["cy"]) / 2
    r = lambda v: round(v, 1)
    return {
        "keyTop": r(kt), "rim": r(rim), "rims": [r(v) for v in rims], "band": r(band),
        "total": r(height_pt - rim), "ratio": round((cy - rim) / band, 3),
        "gapAZ": r(gap_az), "gapOP": r(gap_op),
        "menu": {k: r(v) for k, v in menu.items()}, "mic": {k: r(v) for k, v in mic.items()},
        "menuAbove": r(menu["top"] - rim), "micAbove": r(mic["top"] - rim),
        "menuBelow": r(kt - menu["bottom"]), "micBelow": r(kt - mic["bottom"]),
    }


def check(directory):
    env = os.environ
    f = lambda k: float(env[k])
    scenarios = env["GEO_SCENARIOS"].split()
    expect = dict(item.split(":") for item in env["GEO_EXPECT_STRIP"].split())
    band_no, band_yes, band_tol = f("GEO_BAND_NO_STRIP"), f("GEO_BAND_STRIP"), f("GEO_BAND_TOL")
    gap_tol, view_tol = f("GEO_GAP_TOL"), f("GEO_VIEW_TOL")
    menu_below, mic_below = f("GEO_MENU_BELOW"), f("GEO_MIC_BELOW")
    growth_max = f("GEO_SWITCH_GROWTH_MAX") + band_tol

    failures, rows, data = [], [], {}
    for s in scenarios:
        path = os.path.join(directory, s + ".json")
        m = json.load(open(path)) if os.path.exists(path) else {"error": "no measurement"}
        data[s] = m
        if "error" in m:
            failures.append(f"{s}: {m['error']}")
            rows.append([s] + ["—"] * 9)
            continue
        if abs(m["band"] - band_no) <= band_tol:
            strip = "no"
        elif abs(m["band"] - band_yes) <= band_tol:
            strip = "yes"
        else:
            strip = "?"
            failures.append(f"{s}: band {m['band']} pt is neither {band_no} nor {band_yes} (±{band_tol})")
        want = expect.get(s, "any")
        if strip != "?" and want != "any" and strip != want:
            failures.append(f"{s}: system strip {'present' if strip == 'yes' else 'absent'}, expected {'present' if want == 'yes' else 'absent'}")
        ratio_want = {"yes": f("GEO_RATIO_STRIP"), "no": f("GEO_RATIO_NO_STRIP")}.get(strip)
        if ratio_want is not None and abs(m["ratio"] - ratio_want) > f("GEO_RATIO_TOL"):
            failures.append(f"{s}: glyph centre at {m['ratio']:.3f} of the band, expected {ratio_want} (±{f('GEO_RATIO_TOL')})")
        d_menu = m["menu"]["cx"] - m["gapAZ"]
        d_mic = m["mic"]["cx"] - m["gapOP"]
        if abs(d_menu) > gap_tol:
            failures.append(f"{s}: ☰ centre {m['menu']['cx']} is {d_menu:+.1f} pt off the A|Z gap {m['gapAZ']}")
        if abs(d_mic) > gap_tol:
            failures.append(f"{s}: mic centre {m['mic']['cx']} is {d_mic:+.1f} pt off the O|P gap {m['gapOP']}")
        if abs(m["menuBelow"] - menu_below) > view_tol:
            failures.append(f"{s}: ☰ ink {m['menuBelow']} pt above the keys, expected {menu_below} (±{view_tol})")
        if abs(m["micBelow"] - mic_below) > view_tol:
            failures.append(f"{s}: mic ink {m['micBelow']} pt above the keys, expected {mic_below} (±{view_tol})")
        rows.append([s, f"{m['band']:.1f}", strip, f"{m['ratio']:.3f}", f"{d_menu:+.1f}", f"{d_mic:+.1f}",
                     f"{m['menuAbove']:.1f}/{m['micAbove']:.1f}", f"{m['menuBelow']:.1f}/{m['micBelow']:.1f}",
                     f"{m['total']:.1f}", f"{m['keyTop']:.1f}"])

    for app in sorted({s.split("-")[0] for s in scenarios}):
        first, switched = data.get(app + "-first", {}), data.get(app + "-switch", {})
        if "total" in first and "total" in switched:
            growth = switched["total"] - first["total"]
            if growth > growth_max:
                failures.append(f"{app}: keyboard {growth:+.1f} pt taller after a switch, more than {growth_max:.1f}")

    head = ["scenario", "band", "strip", "ratio", "☰−A|Z", "mic−O|P", "above ☰/mic", "below ☰/mic", "height", "keyTop"]
    widths = [max(len(str(r[i])) for r in rows + [head]) for i in range(len(head))]
    lines = ["  ".join(str(c).ljust(w) for c, w in zip(r, widths)).rstrip() for r in [head] + rows]
    lines += ["  FAIL " + line for line in failures]
    print("\n".join(lines))
    with open(os.path.join(directory, "table.txt"), "w") as out:
        out.write("\n".join(lines) + "\n")
    with open(os.path.join(directory, "verdict"), "w") as out:
        out.write(("FAIL " + failures[0]) if failures else "PASS")
    return 1 if failures else 0


if __name__ == "__main__":
    if len(sys.argv) == 5 and sys.argv[1] == "measure":
        print(json.dumps(measure(sys.argv[2], float(sys.argv[3]), float(sys.argv[4]))))
    elif len(sys.argv) == 3 and sys.argv[1] == "check":
        sys.exit(check(sys.argv[2]))
    else:
        sys.exit(__doc__)
