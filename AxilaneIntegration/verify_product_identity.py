#!/usr/bin/env python3
"""Check product identity in reviewed first-party surfaces, not upstream identifiers."""
import json
import plistlib
import re
from pathlib import Path

root = Path(__file__).resolve().parent.parent

def read(path):
    return (root / path).read_text(encoding="utf-8")

def require(condition, message):
    if not condition:
        raise SystemExit("Axilane identity check failed: " + message)

app = plistlib.loads((root / "JiheDrive/Info.plist").read_bytes())
widget = plistlib.loads((root / "JiheDriveWidget/Info.plist").read_bytes())
require(app["CFBundleDisplayName"] == widget["CFBundleDisplayName"] == "Axilane", "display names")
for key in ("CFBundleShortVersionString", "CFBundleVersion"):
    require(app[key] == widget[key], "app/widget " + key)
require(re.fullmatch(r"\d+\.\d+\.\d+", app["CFBundleShortVersionString"]) is not None, "three-segment version")
project = read("project.yml")
for marker in ("name: Axilane\n", "  Axilane:\n", "  AxilaneWidget:\n", "PRODUCT_NAME: Axilane\n", "PRODUCT_NAME: AxilaneWidget\n", "        Axilane: all", "        AxilaneWidget: all"):
    require(marker in project, marker)
require("PRODUCT_NAME: JiheDrive" not in project, "legacy product name")
for path in (".github/workflows/axilane-ios-validation.yml", ".github/workflows/axilane-native-ios-compile.yml"):
    require("-project Axilane.xcodeproj -scheme Axilane" in read(path), path)
for path in ("JiheDrive/Features/Login/LoginView.swift", "JiheDriveWidget/JiheDriveWidget.swift",
             "JiheDrive/Features/Settings/DisclaimerSheet.swift", "DISCLAIMER.md", "branding/README.md"):
    require(not re.search(r"ride智行|极核智行", read(path), re.I), path)
updater = read("JiheDrive/Features/Update/AppUpdateService.swift")
require("jihe-drive" not in updater.lower() and "JiheDrive" not in updater, "legacy update identity")
require('product == "Axilane"' in updater and 'product: "Axilane"' in updater and "hasDigest else" in updater, "update manifest")
require("private static let productUpdatesEnabled = false" in updater, "release gate")
require('private static let githubRepo = ""' in updater, "independent release source not yet set")
preflight = read(".github/workflows/ios-unsigned.yml")
require("exit 1" in preflight and "upload-artifact" not in preflight and "zip -q" not in preflight, "unsigned package gate")
cfg = json.loads(read("Sync/upstreams.json"))
require(cfg["identity"]["product"] == cfg["product"] == "Axilane", "maintenance identity")
require(cfg["identity"]["release_repository"] is None and not cfg["identity"]["release_enabled"], "release configuration")
require(cfg["sources"]["jihe"]["release_repo"] == "SerendipityBro/jihe-drive-releases", "real upstream release provenance")
require(cfg["sources"]["jihe"]["source_repo"] == "SerendipityBro/jihe-drive-ios", "real upstream source provenance")
require(cfg["interval_hours"] == 6, "six-hour cadence")
print("Axilane product identity, build configuration, update isolation and upstream provenance verified.")
