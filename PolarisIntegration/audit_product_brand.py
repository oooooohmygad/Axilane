#!/usr/bin/env python3
"""Audit product branding without reading credential assets or printing source lines."""
from pathlib import Path
import re
import subprocess
import sys

ROOT = Path(__file__).resolve().parent.parent
paths = subprocess.check_output(["git", "-C", str(ROOT), "ls-files", "-z"], text=True).split("\0")
legacy = re.compile("jihe" + "drive|" + "Ride" + r"\s*(?:智行|智[控能]云盒)|" + "极核" + "智行", re.I)
# Owner requested exactly one voluntary WeChat reward entry. Legacy donation and partner UI stay removed.
removed = re.compile(r"Donate(?:EntryCard|View|Config|WechatQR|AlipayQR|DouyinQR)|支付宝|Alipay|请开发者喝杯咖啡|车友.{0,4}合作伙伴", re.I)
app_roots = ("Polaris/", "PolarisWidget/")
matches = []
for path in filter(None, paths):
    if legacy.search(path):
        matches.append(f"legacy filename: {path}")
    file = ROOT / path
    if not path.startswith(app_roots) or "/ThirdParty/" in path or file.suffix not in {".swift", ".plist", ".entitlements", ".strings", ".xcconfig"}:
        continue
    for number, line in enumerate(file.read_text(encoding="utf-8-sig").splitlines(), 1):
        for pattern, label in ((legacy, "legacy identity"), (removed, "removed UI")):
            if pattern.search(line):
                matches.append(f"{path}:{number}: {label}")
if matches:
    print("\n".join(matches))
    sys.exit(f"Brand audit found {len(matches)} residual references; review storage compatibility rather than blindly replacing keys.")
print("Brand audit passed: no legacy identity, partner or Alipay UI; owner-authorized WeChat reward only.")
