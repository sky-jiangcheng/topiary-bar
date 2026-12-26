#!/usr/bin/env python3
"""Measure action-button geometry in a macOS window screenshot.

Source images come from `screencapture -l <windowID>`. It renders the window
at the display scale (2x on this machine) and surrounds it with the window's
drop shadow, so the image is larger than the window. The shadow margin is
derived from the window size reported by CGWindowList (passed in as WxH in
points), which keeps every number in app points.

Detection
---------
Colour masks, then connected components (scipy) so unrelated pixels of the
same hue — a blue folder icon in the sidebar, the blue search field border —
never merge into one blob:

* accent : saturated system-blue. The primary button is a *filled* rounded
  rectangle, so its component is a big solid area; icons and the focus ring
  are thin and are filtered out by the fill ratio.
* orange : saturated warning-orange -> the destructive button's glyph.

A component qualifies as a filled button when it is both wide and tall and
almost entirely covered by the mask (fill ratio > 0.75).

Usage: measure_buttons.py <shot.png>[:WxH] [more.png ...]
        WxH is the window size in points (from CGWindowList), e.g. 700x552.
"""
import sys

import numpy as np
from PIL import Image
from scipy import ndimage

SCALE = 2.0
MIN_FILL_RATIO = 0.72
MIN_BUTTON_PT = 18.0


def masks(arr):
    r = arr[:, :, 0].astype(np.int16)
    g = arr[:, :, 1].astype(np.int16)
    b = arr[:, :, 2].astype(np.int16)
    mx = arr.max(axis=2).astype(np.int16)
    mn = arr.min(axis=2).astype(np.int16)
    sat = np.where(mx > 0, (mx - mn) / np.maximum(mx, 1), 0.0)

    accent = (sat > 0.40) & (b > r + 40) & (b > g + 20)
    orange = (sat > 0.40) & (r > b + 40) & (g > b + 5) & (g < r)
    return {"accent": accent, "orange": orange}


def components(mask):
    labels, n = ndimage.label(mask)
    out = []
    for i in range(1, n + 1):
        ys, xs = np.nonzero(labels == i)
        if len(xs) == 0:
            continue
        x0, x1 = xs.min(), xs.max() + 1
        y0, y1 = ys.min(), ys.max() + 1
        area = (x1 - x0) * (y1 - y0)
        out.append({
            "x0": x0, "x1": x1, "y0": y0, "y1": y1,
            "n": len(xs), "area": area,
            "fill": len(xs) / area,
        })
    return out


def main(path, win_w=None, win_h=None):
    im = Image.open(path).convert("RGB")
    arr = np.asarray(im)
    w, h = arr.shape[1], arr.shape[0]

    margin = 0
    if win_w and win_h:
        margin = round((w - win_w * SCALE) / 2)

    def pt(v):
        return (v - margin) / SCALE

    print(f"{path}  ({w}x{h} px, margin={margin}px)")
    for kind, mask in masks(arr).items():
        for c in components(mask):
            bw = pt(c["x1"]) - pt(c["x0"])
            bh = pt(c["y1"]) - pt(c["y0"])
            if kind == "accent":
                if bh < MIN_BUTTON_PT or bw < 40 or c["fill"] < MIN_FILL_RATIO:
                    continue
                tag = "accent-button"
            else:
                if c["n"] < 120:
                    continue
                tag = "orange-glyph "
            print(f"  {tag} x={pt(c['x0']):7.1f}..{pt(c['x1']):7.1f} (w={bw:6.1f}) "
                  f"y={pt(c['y0']):7.1f}..{pt(c['y1']):7.1f} (h={bh:5.1f})  "
                  f"fill={c['fill']:.2f} px={c['n']}")


if __name__ == "__main__":
    for arg in sys.argv[1:]:
        path, _, size = arg.partition(":")
        ww = hh = None
        if size:
            ww, _, hh = size.partition("x")
            ww, hh = float(ww), float(hh)
        main(path, ww, hh)
