#!/usr/bin/env python3
"""Copy the verified Axilane brand mark to the app icon; never use the old mascot."""
from pathlib import Path
import shutil

root = Path(__file__).resolve().parent.parent
assets = root / "JiheDrive" / "Assets.xcassets"
mark = assets / "BrandMark.imageset" / "BrandMark.png"
icon = assets / "AppIcon.appiconset" / "icon-1024.png"
if not mark.is_file():
    raise SystemExit("Missing Axilane brand mark")
shutil.copyfile(mark, icon)
print("Axilane icon restored from the tracked brand mark.")
