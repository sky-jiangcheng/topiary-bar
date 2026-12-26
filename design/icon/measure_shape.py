#!/usr/bin/env python3
"""Measure the SHAPE of a macOS-rendered app icon.

Why this exists
---------------
The macOS 26+ icon pipeline treats a *translucent* artwork differently from an
opaque one: a translucent square is taken as a "content layer" and inset onto
the platform's own material plate. That showed up as a hard-edged inner
square with empty corners around it (design/icon/README.md). The defect is
invisible in the PNG we generate — it only appears after the system renders
the icon — so the generated PNG cannot be the acceptance test.

Two signals are measured on the *system-rendered* icon
(NSWorkspace.icon(forFile:)):

  mark_scale  the artwork's mark comes out at the size the artwork asks for.
              The platform maps the artwork onto its body (the body is
              824/1024 of the canvas), so a correct render lands at ~0.98 of
              the requested span. The translucent defect came out at 0.82 —
              the artwork was shrunk and centred, which is what drew the
              inner square.

  seam        a long straight edge strictly inside the body that is not the
              mark's own outline. That is the edge of the inset square: a
              hard vertical/horizontal line where the artwork was cut.

Acceptance: mark_scale >= 0.90 and no such seam.

Usage
-----
    python3 design/icon/measure_shape.py /tmp/sysicon-Topiary.app.png
    python3 design/icon/measure_shape.py before.png after.png     # compare
"""

from __future__ import annotations

import sys
from pathlib import Path

from PIL import Image

ALPHA_ON = 16          # alpha above this counts as "painted"
INK = (52, 50, 45)     # the artwork's own ink colour (generate_app_icon.py)
PAPER_MIN = 170        # a channel value above this counts as the paper mark
RAIL_SPAN = 0.42       # the v7 mark's rail span, in fractions of the artwork
SCALE_TOL = 0.90       # the mark must not be shrunk below this
STEP = 6               # channel step that counts as a visible hard edge
SEAM_MIN_ROWS = 40     # a real seam runs across many rows; noise does not
SEAM_MARGIN = 30       # ignore the body's own edge / inner shadow


def _is_paper(p):
    return p[3] > ALPHA_ON and p[0] > PAPER_MIN and p[1] > PAPER_MIN and p[2] > PAPER_MIN


def _mark_centres(px, w, h):
    """Centroid of the paper mark, split into its left and right half."""
    paper = [(x, y) for y in range(h) for x in range(w)
             if px[x, y][3] > ALPHA_ON and _is_paper(px[x, y])]
    if not paper:
        return None
    # Skip the platform's own gloss band (top ~130 px) so the centroid is the
    # artwork's, not the system's highlight.
    body = [p for p in paper if 0.15 * h < p[1] < 0.88 * h] or paper
    xs = sorted(p[0] for p in body)
    med = xs[len(xs) // 2]
    left = [p for p in body if p[0] < med]
    right = [p for p in body if p[0] >= med]
    lcx = sum(p[0] for p in left) / len(left)
    rcx = sum(p[0] for p in right) / len(right)
    return lcx, rcx


def _foreign_seams(px, w, h, cx0, cx1, cy0, cy1, skip_windows):
    """Long straight edges inside the body that are not the mark's outline.

    `skip_windows` are the horizontal ranges occupied by the mark's own rails
    — the ink/paper boundary there is the artwork, not a platform seam.
    """
    seams = []
    for x in range(cx0 + SEAM_MARGIN, cx1 - SEAM_MARGIN):
        if any(lo <= x <= hi for lo, hi in skip_windows):
            continue
        hits = 0
        for y in range(cy0 + SEAM_MARGIN, cy1 - SEAM_MARGIN):
            a, b = px[x - 1, y], px[x, y]
            if a[3] <= ALPHA_ON or b[3] <= ALPHA_ON:
                continue
            if _is_paper(a) or _is_paper(b):
                continue          # the mark's own outline, not a foreign edge
            if max(abs(a[i] - b[i]) for i in range(3)) >= STEP:
                hits += 1
        if hits >= SEAM_MIN_ROWS:
            seams.append((x, hits))
    return seams


def analyse(path: Path) -> dict:
    img = Image.open(path).convert("RGBA")
    w, h = img.size
    px = img.load()

    painted = [(x, y) for y in range(h) for x in range(w) if px[x, y][3] > ALPHA_ON]
    if not painted:
        print(f"{path.name}: nothing painted")
        return {}

    xs = [p[0] for p in painted]
    ys = [p[1] for p in painted]
    cx0, cx1, cy0, cy1 = min(xs), max(xs), min(ys), max(ys)
    body_w = cx1 - cx0 + 1

    print(f"{path.name}: {w}x{h}")
    print(f"  container : x {cx0}..{cx1} (w={body_w}, "
          f"{100 * body_w / w:.1f}% of canvas)  y {cy0}..{cy1}")

    centres = _mark_centres(px, w, h)
    expected_sep = RAIL_SPAN * body_w
    scale = None
    # The rails sit on the two mark centres, half a band wide. Everything
    # inside those windows is the artwork's own outline.
    band_half = (58 / 1024) * body_w / 2
    skip_windows = []
    if centres:
        sep = centres[1] - centres[0]
        scale = sep / expected_sep
        print(f"  mark      : centres {centres[0]:.0f} / {centres[1]:.0f} "
              f"(sep {sep:.0f} px, expected {expected_sep:.0f} px, "
              f"scale {scale:.3f})")
        for c in centres:
            skip_windows.append((c - 2 * band_half, c + 2 * band_half))

    seams = _foreign_seams(px, w, h, cx0, cx1, cy0, cy1, skip_windows)
    if seams:
        print(f"  seams     : {seams[:8]}")
    else:
        print("  seams     : none")

    problems = []
    if scale is not None and scale < SCALE_TOL:
        problems.append(f"artwork shrunk to {scale:.2f} of the requested size")
    if seams:
        problems.append(f"{len(seams)} foreign straight edge(s) inside the body")
    print(f"  verdict   : {'FAIL — ' + '; '.join(problems) if problems else 'OK'}")
    return {"file": path.name, "scale": scale, "seams": seams, "problems": problems}


def main(argv: list) -> int:
    if len(argv) < 2:
        print(__doc__)
        return 2
    results = [analyse(Path(p)) for p in argv[1:]]
    failed = any(r.get("problems") for r in results if r)
    return 1 if failed else 0


if __name__ == "__main__":
    raise SystemExit(main(sys.argv))
