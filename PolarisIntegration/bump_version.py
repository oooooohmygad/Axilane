#!/usr/bin/env python3
"""Bump or initialize Polaris release versions using base-10 carry-over rules.

Version rule:
  - Format: MAJOR.MINOR.PATCH with MINOR in 0..9 and PATCH in 0..9.
  - Incrementing PATCH past 9 carries into MINOR (e.g. 1.0.9 -> 1.1.0).
  - Incrementing MINOR past 9 carries into MAJOR (e.g. 1.9.9 -> 2.0.0).
  - Build number increments monotonically by 1 on each bump.
"""
import argparse
import json
import re
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
APP_PLIST = ROOT / "Polaris" / "Info.plist"
WIDGET_PLIST = ROOT / "PolarisWidget" / "Info.plist"
UPSTREAMS = ROOT / "Sync" / "upstreams.json"

VERSION_RE = re.compile(r"^(\d+)\.([0-9])\.([0-9])$")


def parse_version(version: str) -> tuple[int, int, int]:
    match = VERSION_RE.fullmatch(version.strip())
    if not match:
        raise ValueError(
            f"Invalid base-10 version {version!r}: expected MAJOR.MINOR.PATCH with MINOR/PATCH in 0..9"
        )
    return int(match.group(1)), int(match.group(2)), int(match.group(3))


def next_version(current: str) -> str:
    major, minor, patch = parse_version(current)
    patch += 1
    if patch >= 10:
        patch = 0
        minor += 1
    if minor >= 10:
        minor = 0
        major += 1
    return f"{major}.{minor}.{patch}"


def _replace_plist_key(path: Path, key: str, value: str) -> None:
    text = path.read_text(encoding="utf-8")
    pattern = re.compile(
        rf"(<key>{re.escape(key)}</key>\s*<string>)([^<]*)(</string>)"
    )
    updated, count = pattern.subn(rf"\g<1>{value}\g<3>", text, count=1)
    if count != 1:
        raise ValueError(f"Expected exactly one {key} entry in {path}")
    path.write_text(updated, encoding="utf-8")


def apply_version(
    version: str,
    build: int,
    state: str | None = None,
    changes: list[str] | None = None,
    root: Path = ROOT,
) -> dict:
    parse_version(version)
    if not isinstance(build, int) or build <= 0:
        raise ValueError(f"Build number must be a positive integer, got {build!r}")

    app_plist = root / "Polaris" / "Info.plist"
    widget_plist = root / "PolarisWidget" / "Info.plist"
    upstreams_path = root / "Sync" / "upstreams.json"

    for plist_path in (app_plist, widget_plist):
        _replace_plist_key(plist_path, "CFBundleShortVersionString", version)
        _replace_plist_key(plist_path, "CFBundleVersion", str(build))

    data = json.loads(upstreams_path.read_text(encoding="utf-8"))
    rc = data["identity"]["release_candidate"]
    rc["version"] = version
    rc["build"] = build
    rc["tag"] = f"v{version}"
    rc["name"] = f"Polaris v{version}"
    rc["ipa"] = f"Polaris-{version}.ipa"
    rc["build_metadata"] = (
        f"<!-- Polaris build metadata\n"
        f"build: {build}\n"
        f"SHA256: <64 hex>\n"
        f"size: <bytes>\n"
        f"-->"
    )
    if state is not None:
        rc["state"] = state
    if changes is not None:
        rc["changes"] = changes

    upstreams_path.write_text(
        json.dumps(data, ensure_ascii=False, indent=2) + "\n", encoding="utf-8"
    )
    return rc


def main() -> None:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument(
        "--set",
        dest="set_version",
        help="Explicitly set version (e.g. 1.0.0) instead of incrementing",
    )
    parser.add_argument(
        "--build",
        type=int,
        help="Explicitly set integer build number (defaults to current + 1)",
    )
    parser.add_argument("--state", help="Optional release_candidate.state text")
    parser.add_argument(
        "--change",
        action="append",
        dest="changes",
        help="Release change bullet (repeatable)",
    )
    parser.add_argument(
        "--dry-run",
        action="store_true",
        help="Print the computed next version/build without editing files",
    )
    args = parser.parse_args()

    data = json.loads(UPSTREAMS.read_text(encoding="utf-8"))
    rc = data["identity"]["release_candidate"]
    current_version = rc["version"]
    current_build = int(rc["build"])

    target_version = args.set_version if args.set_version else next_version(current_version)
    parse_version(target_version)
    target_build = args.build if args.build is not None else current_build + 1

    if args.dry_run:
        print(f"{current_version} ({current_build}) -> {target_version} ({target_build})")
        return

    apply_version(
        target_version,
        target_build,
        state=args.state,
        changes=args.changes,
    )
    print(f"Updated Polaris release candidate: {current_version} ({current_build}) -> {target_version} ({target_build})")


if __name__ == "__main__":
    main()
