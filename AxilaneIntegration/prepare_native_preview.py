#!/usr/bin/env python3
"""Generate an opt-in private evaluation project, not a release configuration."""
import argparse
import json
import subprocess
import tempfile
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
CONTRACT = json.loads((ROOT / "AxilaneIntegration/NinebotDashContract.json").read_text())

def git(path, *args):
    return subprocess.check_output(["git", "-C", str(path), *args], text=True).strip()

def generate(upstream, acknowledged):
    if not acknowledged:
        raise ValueError("Explicit private-evaluation acknowledgement is required")
    upstream = Path(upstream).resolve()
    if upstream == ROOT or ROOT in upstream.parents:
        raise ValueError("Use a separate upstream checkout, outside this repository")
    if git(upstream, "rev-parse", "HEAD") != CONTRACT["source"]["commit"]:
        raise ValueError("NinebotDash revision mismatch")
    if git(upstream, "status", "--porcelain", "--untracked-files=all"):
        raise ValueError("Upstream checkout must be clean")
    for name in ("Package.swift", "LICENSE", "NOTICE"):
        if not (upstream / name).is_file():
            raise ValueError("Missing upstream manifest or legal notice")
    spec = (ROOT / "project.yml").read_text()
    anchor = "targets:\n  JiheDrive:"
    dep = "    dependencies:\n      - target: JiheDriveWidget"
    if spec.count(anchor) != 1 or spec.count(dep) != 1 or "\npackages:" in spec:
        raise ValueError("Base project structure changed; review generator")
    # Use an absolute local package path. Do not mutate the tracked project spec.
    spec = spec.replace(anchor, "packages:\n  NinebotDash:\n    path: " + json.dumps(str(upstream)) + "\n\n" + anchor)
    spec = spec.replace(dep, "    dependencies:\n      - package: NinebotDash\n        product: NinebotDashCore\n      - target: JiheDriveWidget")
    with tempfile.NamedTemporaryFile(mode="w", suffix=".yml", prefix=".axilane-preview-", dir=ROOT) as f:
        f.write(spec)
        f.flush()
        subprocess.run(["xcodegen", "generate", "--spec", f.name], cwd=ROOT, check=True)
    print("Private preview project generated. Do not archive, sign or distribute.")

def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--upstream", type=Path, required=True)
    parser.add_argument("--acknowledge-private-evaluation", action="store_true")
    args = parser.parse_args()
    generate(args.upstream, args.acknowledge_private_evaluation)

if __name__ == "__main__":
    main()
