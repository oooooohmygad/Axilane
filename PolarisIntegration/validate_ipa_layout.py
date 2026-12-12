#!/usr/bin/env python3
"""Validate an unsigned IPA; optionally retain only the verified archive for self-signing."""
import argparse
import hashlib
import json
import plistlib
import stat
import shutil
import subprocess
import tempfile
import zipfile
from pathlib import Path, PurePosixPath

ROOT = Path(__file__).resolve().parent.parent
FORBIDDEN = {"certificate.p7b", "leaf.cer", "private.x963"}
PREFIX = "Payload/Polaris.app/"

def require(ok, message):
    if not ok:
        raise ValueError(message)

def forbidden(path):
    name = path.name.lower()
    return name in FORBIDDEN or name.endswith((".x963", ".p12", ".pfx"))

def verify(ipa, expected, allow_mfi=False, expected_mfi=False):
    with zipfile.ZipFile(ipa) as archive:
        entries = archive.infolist()
        names = {entry.filename for entry in entries}
        require(len(names) == len(entries), "duplicate archive paths")
        require(archive.testzip() is None, "IPA CRC verification failed")
        for entry in entries:
            path = PurePosixPath(entry.filename)
            require(not path.is_absolute() and ".." not in path.parts and "\\" not in entry.filename,
                    "unsafe archive path")
            require(entry.filename == "Payload/" or entry.filename.startswith(PREFIX),
                    "unexpected IPA root")
            # Identity resources are allowed only at the app root and only when explicitly expected.
            at_app_root = entry.filename.startswith(PREFIX) and path.parent == PurePosixPath(PREFIX.rstrip('/'))
            identity_at_root = path.name in FORBIDDEN and at_app_root
            require(not forbidden(path) or (allow_mfi and identity_at_root),
                    "unexpected sensitive identity resource")
            require(not stat.S_ISLNK(entry.external_attr >> 16), "unexpected symlink in IPA")
        for prefix, bundle_id, package_type in (
            (PREFIX, "com.hanlin.polaris", "APPL"),
            (PREFIX + "PlugIns/PolarisWidget.appex/", "com.hanlin.polaris.widget", "XPC!"),
        ):
            info = plistlib.loads(archive.read(prefix + "Info.plist"))
            require(info["CFBundleIdentifier"] == bundle_id, bundle_id + " identifier")
            require(info["CFBundleShortVersionString"] == expected["version"], bundle_id + " version")
            require(str(info["CFBundleVersion"]) == str(expected["build"]), bundle_id + " build")
            require(info.get("CFBundlePackageType") == package_type, bundle_id + " package type")
            executable = info.get("CFBundleExecutable")
            require(isinstance(executable, str) and executable and PurePosixPath(executable).name == executable and "$(" not in executable, bundle_id + " missing or invalid CFBundleExecutable")
            require(prefix + executable in names, bundle_id + " executable missing from archive")
            item = archive.getinfo(prefix + executable)
            require(item.file_size > 0 and item.external_attr >> 16 & 0o111, bundle_id + " executable")
            print(f"{bundle_id}: {executable}, {package_type}, {expected['version']} ({expected['build']}) verified in IPA")
        lock = json.loads((ROOT / "PolarisIntegration/FullRuntimeLock.json").read_text())
        resource = lock["core_resources"]
        # The locked Git blob digest covers the actual packaged bytes.
        for name, oid in resource["files"].items():
            suffix = "/" + resource["bundle"] + "/Resources/" + name
            matches = [entry for entry in names if entry.endswith(suffix)]
            require(len(matches) == 1, "missing or duplicate locked resource: " + name)
            data = archive.read(matches[0])
            digest = hashlib.sha1(b"blob " + str(len(data)).encode() + b"\0" + data).hexdigest()
            require(digest == oid, "locked resource digest mismatch: " + name)
        if expected_mfi:
            for name in sorted(FORBIDDEN):
                require(PREFIX + name in names, "missing bundled identity resource: " + name)
                require(archive.getinfo(PREFIX + name).file_size > 0, "empty bundled identity resource: " + name)
            print("Bundled MFi identity resources verified in IPA.")
    digest = hashlib.sha256()
    with ipa.open("rb") as stream:
        for block in iter(lambda: stream.read(1024 * 1024), b""):
            digest.update(block)
    print(f"IPA layout verified: {ipa.name}, {ipa.stat().st_size} bytes")
    print(f"SHA256: {digest.hexdigest()}")
    return digest.hexdigest()

def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--app", type=Path, required=True)
    parser.add_argument("--output-dir", type=Path, help="Retain verified unsigned IPA and checksums")
    parser.add_argument("--allow-mfi", action="store_true", help="Allow bundled identity resources at the app root")
    parser.add_argument("--expected-mfi", action="store_true", help="Require all three bundled identity resources")
    args = parser.parse_args()
    app = args.app.resolve(strict=True)
    require(app.is_dir() and app.name == "Polaris.app", "expected built Polaris.app")
    for path in app.rglob("*"):
        identity_at_root = path.name in FORBIDDEN and path.parent == app
        require(not forbidden(path) or (args.allow_mfi and identity_at_root),
                "unexpected sensitive identity resource")
        require(not path.is_symlink(), "unexpected symlink in built app")
    expected = json.loads((ROOT / "Sync/upstreams.json").read_text())["identity"]["release_candidate"]
    require(expected["ipa"] == "Polaris-" + expected["version"] + ".ipa", "invalid IPA name")
    with tempfile.TemporaryDirectory(prefix="polaris-ipa-validation-") as work:
        root = Path(work)
        payload = root / "Payload"
        payload.mkdir()
        subprocess.run(["ditto", str(app), str(payload / app.name)], check=True)
        ipa = root / expected["ipa"]
        subprocess.run(["ditto", "-c", "-k", "--norsrc", "--keepParent", str(payload), str(ipa)], check=True)
        digest = verify(ipa, expected, allow_mfi=args.allow_mfi, expected_mfi=args.expected_mfi)
        if args.output_dir is not None:
            out = args.output_dir.resolve()
            out.mkdir(parents=True, exist_ok=False)
            shutil.copy2(ipa, out / ipa.name)
            (out / "SHA256SUMS.txt").write_text(f"{digest}  {ipa.name}\n", encoding="ascii")
            print("Retained verified unsigned IPA for self-signing.")
    print("Temporary archive removed.")

if __name__ == "__main__":
    main()
