"""Build-only mapping for upstream phone chrome. Never modify theme assets or renderers."""
import re
from pathlib import Path


def native_phone_colors(root: Path):
    source = (root / "Polaris/Customizations/Design/AppleProPalette.swift").read_text(encoding="utf-8")
    def rgb(name):
        matches = re.findall(r"(?m)^    static let " + re.escape(name) + r": UInt32 = (0x[0-9A-F]{6})$", source)
        if len(matches) != 1:
            raise ValueError("Apple Pro palette anchor changed: " + name)
        return matches[0]

    def pair(light, dark):
        return rgb(light) + ", dark: " + rgb(dark)

    return {
        "0xF3F5FA, dark: 0x0B0E14": pair("canvasLight", "canvasDark"),
        "0xFFFFFF, dark: 0x151A23": pair("surfaceLight", "surfaceDark"),
        "0xE9EDF7, dark: 0x1D2330": pair("elevatedLight", "elevatedDark"),
        "0xD3DAE7, dark: 0x292E37": pair("lineLight", "lineDark"),
        "0xE0E5EF, dark: 0x252A32": pair("lineLight", "lineDark"),
        "0x22D3EE": rgb("accentDark"),
        "0x874EFE, dark: nightAccent": rgb("accentLight") + ", dark: nightAccent",
        "0x713BD8, dark: nightAccent": rgb("accentLight") + ", dark: nightAccent",
        "0x192634, dark: 0xF1F5F9": pair("inkLight", "inkDark"),
        "0x435469, dark: 0xA1B0C3": pair("secondaryLight", "secondaryDark"),
        "0x536275, dark: 0x8B9BB0": pair("secondaryLight", "secondaryDark"),
        "0xFFFFFF, dark: 0x04141A": pair("onAccentLight", "onAccentDark"),
        "0x664297, dark: 0xAE98FC": pair("accentLight", "accentDark"),
        "cardRadius: CGFloat = 20": "cardRadius: CGFloat = 20",
        "innerRadius: CGFloat = 14": "innerRadius: CGFloat = 13",
    }


def native_gallery_layout():
    """Exact pinned phone layout anchors. Preview sizing, artwork and gestures are untouched."""
    return {
        "                        VStack(spacing: 8) {\n                            filterSection(horizontalPadding: 0)": "                        VStack(spacing: 12) {\n                            filterSection(horizontalPadding: 0)",
        "                    VStack(spacing: 8) {\n                        previewStage(maxPreviewHeight: geo.size.height * 0.27)": "                    VStack(spacing: 12) {\n                        previewStage(maxPreviewHeight: geo.size.height * 0.27)",
    }
