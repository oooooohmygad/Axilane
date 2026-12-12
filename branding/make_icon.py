#!/usr/bin/env python3
"""Verify/generate POLARIS Kinetic P vector SVG and verify production raster icons.
Stdlib-only so CI and local audits require zero third-party packages.
"""
import argparse
import hashlib
import json
import re
import struct
import zlib
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
N = 1024
PALETTE = ROOT / "Polaris/Customizations/Design/AppleProPalette.swift"
BRAND_SWIFT = ROOT / "Polaris/Branding/PolarisBrand.swift"
MARK = ROOT / "Polaris/Assets.xcassets/BrandMark.imageset/BrandMark.png"
ICON = ROOT / "Polaris/Assets.xcassets/AppIcon.appiconset/icon-1024.png"
SVG = ROOT / "branding/ApplePro.svg"
LAUNCH = ROOT / "Polaris/Assets.xcassets/LaunchBackground.colorset/Contents.json"
MAGIC = b"\x89PNG\r\n\x1a\n"

EXPECTED_ICON_SHA256 = "ff528d55ceb5075c265c9b8636b393dae78af53c17679342289a4eba5a658e21"
EXPECTED_MARK_SHA256 = "56cd7d67d3d870614475ebbe4d56c5d247054f1a9ef0ce803a599bec46412acd"

CONTOURS = [
    [(35.6, 29.5), (19.0, 86.7), (35.2, 79.0), (46.5, 40.4)],
    [(26.0, 13.1), (47.9, 35.3), (66.3, 43.3), (65.3, 45.3), (47.5, 53.9), (43.3, 68.4), (79.6, 49.7), (82.8, 40.0), (80.7, 35.6)],
]


def palette_colors():
    text = PALETTE.read_text(encoding="utf-8")
    colors = {}
    for name in ("canvasDark", "accentDark"):
        matches = re.findall(r"(?m)^    static let " + name + r": UInt32 = 0x([0-9A-F]{6})$", text)
        if len(matches) != 1:
            raise ValueError("palette anchor changed: " + name)
        colors[name] = matches[0]
    return colors


def render_svg(colors):
    polys = []
    for pts in CONTOURS:
        coords = " ".join(f"{x:.1f},{y:.1f}" for x, y in pts)
        polys.append(f'<polygon fill="url(#polaris-blade)" points="{coords}"/>')
    return (
        '<svg xmlns="http://www.w3.org/2000/svg" width="1024" height="1024" viewBox="0 0 100 100">'
        "<title>POLARIS Kinetic P</title>"
        '<defs><linearGradient id="polaris-bg" x1="0" y1="0" x2="0" y2="1">'
        f'<stop offset="0%" stop-color="#0D213D"/><stop offset="100%" stop-color="#{colors["canvasDark"]}"/>'
        '</linearGradient><linearGradient id="polaris-blade" x1="0" y1="0" x2="1" y2="1">'
        f'<stop offset="0%" stop-color="#7DD3FC"/><stop offset="52%" stop-color="#{colors["accentDark"]}"/><stop offset="100%" stop-color="#1D4ED8"/>'
        "</linearGradient></defs>"
        '<rect width="100" height="100" fill="url(#polaris-bg)"/>'
        + "".join(polys)
        + "</svg>\n"
    )


def verify_png_header(data, expected_color_type):
    assert data.startswith(MAGIC), "invalid PNG signature"
    pos = 8
    header = None
    while pos < len(data):
        length = struct.unpack_from(">I", data, pos)[0]
        tag = data[pos + 4 : pos + 8]
        body = data[pos + 8 : pos + 8 + length]
        crc = struct.unpack_from(">I", data, pos + 8 + length)[0]
        assert (zlib.crc32(tag + body) & 0xFFFFFFFF) == crc, f"PNG CRC mismatch in {tag}"
        pos += 12 + length
        if tag == b"IHDR":
            header = struct.unpack(">IIBBBBB", body)
        if tag == b"IEND":
            break
    assert header == (N, N, 8, expected_color_type, 0, 0, 0), f"unexpected PNG IHDR: {header}"


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("--check", action="store_true")
    args = parser.parse_args()
    colors = palette_colors()
    art = render_svg(colors)

    if args.check:
        assert SVG.read_text(encoding="utf-8") == art, "POLARIS SVG drift"
        icon_bytes = ICON.read_bytes()
        mark_bytes = MARK.read_bytes()
        verify_png_header(icon_bytes, expected_color_type=2)  # 1024x1024 opaque RGB AppIcon
        verify_png_header(mark_bytes, expected_color_type=6)  # 1024x1024 transparent RGBA BrandMark
        assert hashlib.sha256(icon_bytes).hexdigest() == EXPECTED_ICON_SHA256, "AppIcon SHA-256 drift"
        assert hashlib.sha256(mark_bytes).hexdigest() == EXPECTED_MARK_SHA256, "BrandMark SHA-256 drift"
        launch = json.loads(LAUNCH.read_text(encoding="utf-8"))
        c = launch["colors"][0]["color"]["components"]
        launch_hex = "".join(f"{round(float(c[k]) * 255):02X}" for k in ("red", "green", "blue"))
        assert launch_hex == colors["canvasDark"], f"launch background drift: {launch_hex} != {colors['canvasDark']}"
        brand_src = BRAND_SWIFT.read_text(encoding="utf-8")
        assert 'static let name = "POLARIS"' in brand_src, "PolarisBrand name drift"
        print("POLARIS Kinetic P assets: 1024px opaque AppIcon, transparent BrandMark, vector SVG and obsidian launch background verified")
    else:
        SVG.write_text(art, encoding="utf-8")
        print("Updated branding/ApplePro.svg for POLARIS Kinetic P")


if __name__ == "__main__":
    main()
