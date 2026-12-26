#!/usr/bin/env python3
"""Build a throwaway .app bundle with a chosen AppIcon artwork treatment and
let the system render it, so we can compare treatments empirically.

Usage: icon_experiment.py <outdir>

Creates one .app per treatment in <outdir>:
  opaque      full-bleed square, alpha forced to 255
  translucent full-bleed square, original alpha ramp (current v7-glass)
  squircle    artwork pre-masked to the macOS squircle
  glassplate  full-bleed square whose alpha follows the squircle shape
"""
import os
import shutil
import subprocess
import sys

from PIL import Image

SRC_CATALOG = "/Users/jiangcheng/Workspace/Script/topiary-bar/Sources/topiary-bar/Resources/Assets.xcassets"
SRC_ICONSET = "/Users/jiangcheng/Workspace/Script/topiary-bar/Sources/topiary-bar/Resources/AppIcon.iconset"
SIZES = ["16x16", "16x16@2x", "32x32", "32x32@2x", "128x128", "128x128@2x",
         "256x256", "256x256@2x", "512x512", "512x512@2x"]


def squircle_mask(size, radius_ratio=0.2257, ss=4):
    """Anti-aliased squircle mask, matching the generator's shape."""
    big = size * ss
    m = Image.new("L", (big, big), 0)
    from PIL import ImageDraw
    ImageDraw.Draw(m).rounded_rectangle(
        [0, 0, big - 1, big - 1], radius=int(big * radius_ratio), fill=255
    )
    return m.resize((size, size), Image.LANCZOS)


def treatment_opaque(src):
    im = src.convert("RGBA")
    a = im.split()[3].point(lambda v: 255)
    im.putalpha(a)
    return im


def treatment_translucent(src):
    return src.convert("RGBA")


def treatment_squircle(src):
    im = src.convert("RGBA")
    m = squircle_mask(im.width)
    a = im.split()[3]
    im.putalpha(Image.composite(a, Image.new("L", im.size, 0), m))
    return im


def treatment_glassplate(src):
    """Full-bleed square, but alpha follows the squircle (so the plate is
    shaped, not square)."""
    im = src.convert("RGBA")
    m = squircle_mask(im.width)
    a = im.split()[3]
    im.putalpha(Image.composite(a, Image.new("L", im.size, 0), m))
    return im


TREATMENTS = {
    "opaque": treatment_opaque,
    "translucent": treatment_translucent,
    "squircle": treatment_squircle,
}


def build(outdir, name, fn):
    app = os.path.join(outdir, f"Icon{name}.app")
    contents = os.path.join(app, "Contents")
    resources = os.path.join(contents, "Resources")
    shutil.rmtree(app, ignore_errors=True)
    os.makedirs(resources)

    # assets catalog copy with rewritten icons
    cat = os.path.join(contents, "Assets.xcassets")
    shutil.copytree(SRC_CATALOG, cat)
    appiconset = os.path.join(cat, "AppIcon.appiconset")
    for fn_name in os.listdir(appiconset):
        if not fn_name.endswith(".png"):
            continue
        path = os.path.join(appiconset, fn_name)
        src = Image.open(path)
        out = fn(src)
        out.save(path)

    # iconset copy (the .icns fallback)
    iconset = os.path.join(resources, "AppIcon.iconset")
    shutil.copytree(SRC_ICONSET, iconset)

    plist = os.path.join(contents, "Info.plist")
    with open(plist, "w") as f:
        f.write(f"""<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
<key>CFBundleExecutable</key><string>Icon{name}</string>
<key>CFBundleIdentifier</key><string>com.test.icon{name}</string>
<key>CFBundleName</key><string>Icon{name}</string>
<key>CFBundlePackageType</key><string>APPL</string>
<key>CFBundleShortVersionString</key><string>1.0</string>
<key>CFBundleVersion</key><string>1</string>
<key>CFBundleIconName</key><string>AppIcon</string>
<key>CFBundleIconFile</key><string>AppIcon</string>
<key>LSMinimumSystemVersion</key><string>14.0</string>
</dict></plist>""")
    # fake executable
    exe = os.path.join(contents, "MacOS", f"Icon{name}")
    os.makedirs(os.path.dirname(exe))
    with open(exe, "w") as f:
        f.write("#!/bin/sh\n")
    os.chmod(exe, 0o755)

    subprocess.run([
        "xcrun", "actool", "--output-format", "human-readable-text",
        "--app-icon", "AppIcon", "--compile", resources,
        "--platform", "macosx", "--minimum-deployment-target", "14.0",
        "--target-device", "mac",
        "--output-partial-info-plist", os.path.join(contents, "partial.plist"),
        cat,
    ], check=True, capture_output=True)
    subprocess.run([
        "iconutil", "-c", "icns", iconset, "-o", os.path.join(resources, "AppIcon.icns")
    ], check=True, capture_output=True)
    return app


def main():
    outdir = sys.argv[1]
    os.makedirs(outdir, exist_ok=True)
    for name, fn in TREATMENTS.items():
        app = build(outdir, name, fn)
        print("built", app)


if __name__ == "__main__":
    main()
