#!/usr/bin/env python3
"""Packs Assets/AppIcon.iconset into Assets/AppIcon.icns, keeping the PNG bytes as they are.

iconutil re-encodes the images and doubles the file size, so the app ships this file instead.
An @2x image with the same bytes as a 1x image (32, 256 and 512 px) is packed once:
macOS picks images by pixel size, so the 1x entry also serves the smaller size at 2x.
Run it again after changing the iconset.
"""
import pathlib
import struct

ROOT = pathlib.Path(__file__).resolve().parent.parent
ICONSET = ROOT / "Assets" / "AppIcon.iconset"
# 1x types first, so a duplicate @2x image is the one left out.
TYPES = {
    "icon_16x16.png": b"icp4", "icon_32x32.png": b"icp5",
    "icon_128x128.png": b"ic07", "icon_256x256.png": b"ic08", "icon_512x512.png": b"ic09",
    "icon_16x16@2x.png": b"ic11", "icon_32x32@2x.png": b"ic12",
    "icon_128x128@2x.png": b"ic13", "icon_256x256@2x.png": b"ic14",
    "icon_512x512@2x.png": b"ic10",
}

seen = set()
body = b""
for name, kind in TYPES.items():
    data = (ICONSET / name).read_bytes()
    if data in seen:
        continue
    seen.add(data)
    body += kind + struct.pack(">I", 8 + len(data)) + data
(ROOT / "Assets" / "AppIcon.icns").write_bytes(b"icns" + struct.pack(">I", 8 + len(body)) + body)
