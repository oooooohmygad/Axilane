#!/usr/bin/env python3
"""Generate/check the opaque Apple Pro icon from the shared palette and reviewed AX contours.
No third-party packages; --check verifies decoded pixels, not compressor-specific bytes.
Historical import assets are read-only.
"""
import argparse
import json
import re
import struct
import zlib
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
N = 1024
S = 2
PALETTE = ROOT / "Axilane/Customizations/Design/AppleProPalette.swift"
SOURCE = ROOT / "AxilaneIntegration/BrandingImport/Axilane/Branding/design-tokens.json"
MARK = ROOT / "Axilane/Assets.xcassets/BrandMark.imageset/BrandMark.png"
ICON = ROOT / "Axilane/Assets.xcassets/AppIcon.appiconset/icon-1024.png"
SVG = ROOT / "branding/ApplePro.svg"
MAGIC = b"\x89PNG\r\n\x1a\n"


def inputs():
    text = PALETTE.read_text()
    names = ("canvasDark", "accentDark", "chargeDark")
    colors = []
    for name in names:
        matches = re.findall(r"(?m)^    static let " + name + r": UInt32 = 0x([0-9A-F]{6})$", text)
        if len(matches) != 1:
            raise ValueError("palette anchor changed: " + name)
        colors.append(bytes.fromhex(matches[0]))
    source = json.loads(SOURCE.read_text())
    assert source["mark"]["viewport"] == 100
    contours = [c["points"] for c in source["mark"]["contours"]]
    assert len(contours) == 2
    return colors, contours


def vector(colors, contours):
    parts = ['<svg xmlns="http://www.w3.org/2000/svg" width="1024" height="1024" viewBox="0 0 100 100"><title>Axilane Apple Pro AX</title>']
    parts.append('<rect width="100" height="100" fill="#' + colors[0].hex().upper() + '"/>')
    for color, points in zip(colors[1:], contours):
        coords = " ".join(f"{x},{y}" for x, y in points)
        parts.append(f'<polygon fill="#{color.hex().upper()}" points="{coords}"/>')
    return "".join(parts) + "</svg>\n"


def pixels(colors, contours):
    from math import ceil
    rows = bytearray()
    for y in range(N):
        scans = []
        for sy in range(S):
            yy = (y*S+sy+.5)*100/(N*S)
            row = bytearray(N*S)
            for index, points in enumerate(contours, 1):
                xs = []
                for (x1,y1),(x2,y2) in zip(points, points[1:]+points[:1]):
                    if (y1 <= yy < y2) or (y2 <= yy < y1):
                        xs.append(x1+(yy-y1)*(x2-x1)/(y2-y1))
                xs.sort()
                for left,right in zip(xs[::2],xs[1::2]):
                    lo=max(0,ceil(left*N*S/100-.5))
                    hi=min(N*S,ceil(right*N*S/100-.5))
                    row[lo:hi]=bytes([index])*(hi-lo)
            scans.append(row)
        rows.append(0)
        for x in range(N):
            c = [colors[row[x*S+sx]] for row in scans for sx in range(S)]
            rows.extend((sum(pixel[i] for pixel in c)+2)//4 for i in range(3))
    return bytes(rows)


def chunk(tag, data):
    return struct.pack(">I",len(data))+tag+data+struct.pack(">I",zlib.crc32(tag+data))


def encode(raw):
    return MAGIC+chunk(b"IHDR",struct.pack(">IIBBBBB",N,N,8,2,0,0,0))+chunk(b"IDAT",zlib.compress(raw,9))+chunk(b"IEND",b"")


def decode(data):
    assert data.startswith(MAGIC)
    pos=8
    compressed=[]
    header=None
    while pos<len(data):
        length=struct.unpack_from(">I",data,pos)[0]
        tag=data[pos+4:pos+8]
        body=data[pos+8:pos+8+length]
        assert zlib.crc32(tag+body)==struct.unpack_from(">I",data,pos+8+length)[0]
        pos+=12+length
        if tag==b"IHDR": header=struct.unpack(">IIBBBBB",body)
        if tag==b"IDAT": compressed.append(body)
        if tag==b"IEND": break
    assert header==(N,N,8,2,0,0,0) and pos==len(data)
    return zlib.decompress(b"".join(compressed))


def main():
    parser=argparse.ArgumentParser()
    parser.add_argument("--check",action="store_true")
    args=parser.parse_args()
    colors, contours=inputs()
    raw=pixels(colors,contours)
    art=vector(colors,contours)
    if args.check:
        assert SVG.read_text()==art, "SVG drift"
        assert MARK.read_bytes()==ICON.read_bytes(), "app icon and brand mark diverged"
        assert decode(MARK.read_bytes())==raw, "brand raster drift"
        launch=json.loads((ROOT/"Axilane/Assets.xcassets/LaunchBackground.colorset/Contents.json").read_text())
        c=launch["colors"][0]["color"]["components"]
        assert bytes(round(float(c[k])*255) for k in ("red","green","blue"))==colors[0], "launch background drift"
        print("Apple Pro icon: 1024px opaque RGB, exact AX geometry and shared palette verified")
    else:
        encoded=encode(raw)
        SVG.write_text(art)
        MARK.write_bytes(encoded)
        ICON.write_bytes(encoded)
        print("Generated Apple Pro icon and brand mark")


if __name__=="__main__":
    main()
