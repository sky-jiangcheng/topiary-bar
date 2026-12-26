#!/usr/bin/env python3
"""Measure the COLOUR of the action buttons in a real window screenshot.

Why this exists
---------------
The detail-pane row used to paint "取消常驻" (a reversible state) and "退出"
(destructive) in the *same* orange, so the two buttons were indistinguishable
by colour — the budget says orange belongs to danger alone. Eyeballing a
screenshot cannot settle that: both read as "warm" at a glance. So the
colours are measured instead.

What it measures
----------------
Given a `screencapture -l <windowID>` image of the main window, it finds the
three buttons of the detail row by their own geometry — the primary button is
the only filled accent rectangle, the destructive one is the only orange
glyph — and reports, for each:

  fill   the colour of the button's own background (the median of its area)
  label  the colour of its glyph (pixels that differ from the card behind it)
  class  accent | neutral | danger, derived from the label's hue

Acceptance: exactly one danger (orange) label, exactly one accent (blue)
label, and every other label achromatic.

Usage: measure_button_colors.py <shot.png>[:WxH]
       WxH is the window size in points (from CGWindowList), e.g. 700x552.
"""

from __future__ import annotations

import sys
from pathlib import Path

import numpy as np
from PIL import Image
from scipy import ndimage

SCALE = 2.0
ACCENT_MIN_FILL = 0.72
MIN_BUTTON_PT = 18.0


def _masks(arr):
    r = arr[:, :, 0].astype(np.int16)
    g = arr[:, :, 1].astype(np.int16)
    b = arr[:, :, 2].astype(np.int16)
    mx = arr.max(axis=2).astype(np.int16)
    mn = arr.min(axis=2).astype(np.int16)
    sat = np.where(mx > 0, (mx - mn) / np.maximum(mx, 1), 0.0)
    accent = (sat > 0.40) & (b > r + 40) & (b > g + 20)
    orange = (sat > 0.40) & (r > b + 40) & (g > b + 5) & (g < r)
    return accent, orange


def _components(mask):
    labels, n = ndimage.label(mask)
    out = []
    for i in range(1, n + 1):
        ys, xs = np.nonzero(labels == i)
        if len(xs) == 0:
            continue
        x0, x1 = xs.min(), xs.max() + 1
        y0, y1 = ys.min(), ys.max() + 1
        area = (x1 - x0) * (y1 - y0)
        out.append({"x0": x0, "x1": x1, "y0": y0, "y1": y1,
                    "n": len(xs), "fill": len(xs) / area})
    return out


def _median_color(pixels):
    if len(pixels) == 0:
        return None
    return tuple(int(round(np.median(pixels[:, i]))) for i in range(3))


def _chroma(c):
    return max(c) - min(c)


def _classify(c):
    r, g, b = c
    chroma = _chroma(c)
    if chroma < 40:
        return "neutral"
    if b > r and b > g:
        return "accent"
    if r > b and g > b:
        return "danger"
    return "other"


def main(path: str, win_w=None, win_h=None) -> int:
    arr = np.asarray(Image.open(path).convert("RGB"))
    h, w = arr.shape[:2]
    margin = round((w - win_w * SCALE) / 2) if win_w and win_h else 0

    accent_mask, orange_mask = _masks(arr)

    # 1. the primary button: the only big, almost-solid accent rectangle
    primary = None
    for c in _components(accent_mask):
        bw = (c["x1"] - c["x0"]) / SCALE
        bh = (c["y1"] - c["y0"]) / SCALE
        if bh >= MIN_BUTTON_PT and bw >= 40 and c["fill"] >= ACCENT_MIN_FILL:
            if primary is None or c["n"] > primary["n"]:
                primary = c
    if primary is None:
        print(f"{path}: no primary (accent) button found")
        return 2

    # 2. the destructive glyph: the orange component inside the primary's row
    band_y0, band_y1 = primary["y0"], primary["y1"]
    row_orange = orange_mask.copy()
    row_orange[:band_y0, :] = False
    row_orange[band_y1:, :] = False
    row_orange[:, :primary["x1"]] = False
    danger = None
    for c in _components(row_orange):
        if danger is None or c["n"] > danger["n"]:
            danger = c
    if danger is None:
        print(f"{path}: no destructive (orange) glyph in the row")
        return 2

    # 3. the state button: the lit glyph between the primary and the danger
    x0 = primary["x1"]
    x1 = danger["x0"]
    region = arr[band_y0:band_y1, x0:x1]
    if region.size == 0:
        print(f"{path}: no room for a state button between the two")
        return 2
    flat = region.reshape(-1, 3)
    card = _median_color(flat)                     # the modal background
    diff = np.abs(flat.astype(np.int16) - np.array(card)).max(axis=1)
    glyph = flat[diff > 28]
    if len(glyph) == 0:
        print(f"{path}: could not find the state button's glyph")
        return 2

    primary_fill = _median_color(arr[primary["y0"]:primary["y1"],
                                     primary["x0"]:primary["x1"]].reshape(-1, 3)
                                 [accent_mask[primary["y0"]:primary["y1"],
                                              primary["x0"]:primary["x1"]].reshape(-1)])
    danger_label = _median_color(arr[danger["y0"]:danger["y1"],
                                     danger["x0"]:danger["x1"]].reshape(-1, 3)
                                 [orange_mask[danger["y0"]:danger["y1"],
                                              danger["x0"]:danger["x1"]].reshape(-1)])
    state_label = _median_color(glyph)

    print(f"{path}  ({w}x{h} px, margin={margin}px)")
    rows = [
        ("primary  ", primary_fill, None),
        ("state    ", state_label, None),
        ("destructive", danger_label, None),
    ]
    classes = {}
    for name, color, _ in rows:
        if color is None:
            print(f"  {name}: n/a")
            continue
        cls = _classify(color)
        classes[name.strip()] = cls
        print(f"  {name}: rgb{color}  chroma={_chroma(color):3d}  class={cls}")

    ok = (classes.get("primary") == "accent"
          and classes.get("destructive") == "danger"
          and classes.get("state") == "neutral")
    print(f"  verdict  : {'OK' if ok else 'FAIL'} — "
          + f"primary={classes.get('primary')} state={classes.get('state')} "
          + f"destructive={classes.get('destructive')}")
    return 0 if ok else 1


if __name__ == "__main__":
    arg = sys.argv[1] if len(sys.argv) > 1 else ""
    path, _, size = arg.partition(":")
    ww = hh = None
    if size:
        ww, _, hh = size.partition("x")
        ww, hh = float(ww), float(hh)
    raise SystemExit(main(path, ww, hh))
