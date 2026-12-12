#!/usr/bin/env python3
"""Generate an opt-in private evaluation project, not a release configuration."""
import argparse
import json
import subprocess
import tempfile
from apply_transport_overlay import BLOBS, CORE, git_blob, transform
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
CONTRACT = json.loads((ROOT / "PolarisIntegration/NinebotDashContract.json").read_text())

def git(path, *args):
    return subprocess.check_output(["git", "-C", str(path), *args], text=True).strip()

def generate(upstream, acknowledged, transport_overlay=False):
    if not acknowledged:
        raise ValueError("Explicit private-evaluation acknowledgement is required")
    from customization_overlay import validated_project_spec
    spec = validated_project_spec(ROOT)
    upstream = Path(upstream).resolve()
    if upstream == ROOT or ROOT in upstream.parents:
        raise ValueError("Use a separate upstream checkout, outside this repository")
    if git(upstream, "rev-parse", "HEAD") != CONTRACT["source"]["commit"]:
        raise ValueError("NinebotDash revision mismatch")
    status = git(upstream, "status", "--porcelain", "--untracked-files=all")
    if transport_overlay:
        # Accept only the deterministic overlay bytes on top of the pinned revision.
        expected = {" M " + CORE + name for name in BLOBS}
        actual = set(subprocess.check_output(
            ["git", "-C", str(upstream), "status", "--porcelain", "--untracked-files=all"],
            text=True).splitlines())
        if actual != expected:
            raise ValueError("Unexpected transport checkout changes")
        for name, blob in BLOBS.items():
            original = subprocess.check_output(["git", "-C", str(upstream), "show", "HEAD:" + CORE + name])
            if git_blob(original) != blob or (upstream / CORE / name).read_bytes() != transform(name, original.decode("utf-8")).encode("utf-8"):
                raise ValueError("Transport overlay content differs from reviewed transformation")
    elif status:
        raise ValueError("Upstream checkout must be clean")
    for name in ("Package.swift", "LICENSE", "NOTICE"):
        if not (upstream / name).is_file():
            raise ValueError("Missing upstream manifest or legal notice")
    anchor = "targets:\n  Polaris:"
    dep = "    dependencies:\n      - target: PolarisWidget"
    if spec.count(anchor) != 1 or spec.count(dep) != 1 or "\npackages:" in spec:
        raise ValueError("Base project structure changed; review generator")
    # Use an absolute local package path. Do not mutate the tracked project spec.
    spec = spec.replace(anchor, "packages:\n  NinebotDash:\n    path: " + json.dumps(str(upstream)) + "\n\n" + anchor)
    spec = spec.replace(dep, "    dependencies:\n      - package: NinebotDash\n        product: NinebotDashCore\n      - target: PolarisWidget")
    setting = "        PRODUCT_BUNDLE_IDENTIFIER: com.hanlin.polaris\n"
    if spec.count(setting) != 1:
        raise ValueError("App settings changed; review generator")
    flags = "POLARIS_REGRESSION_BUILD"
    if transport_overlay:
        flags += " POLARIS_NATIVE_TRANSPORT"
    spec = spec.replace(setting, setting + '        SWIFT_ACTIVE_COMPILATION_CONDITIONS: "$(inherited) ' + flags + '"\n')
    with tempfile.NamedTemporaryFile(mode="w", suffix=".yml", prefix=".polaris-preview-", dir=ROOT) as f:
        f.write(spec)
        f.flush()
        subprocess.run(["xcodegen", "generate", "--spec", f.name], cwd=ROOT, check=True)
    print("Private preview project generated. Do not archive, sign or distribute.")

def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--upstream", type=Path, required=True)
    parser.add_argument("--acknowledge-private-evaluation", action="store_true")
    parser.add_argument("--transport-overlay", action="store_true", help="Compile reviewed transport adapter in private evaluation only")
    args = parser.parse_args()
    generate(args.upstream, args.acknowledge_private_evaluation, args.transport_overlay)

if __name__ == "__main__":
    main()
