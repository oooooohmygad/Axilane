#!/usr/bin/env python3
"""Resolve the official stable NinebotDash release and prepare an MCP task."""
import argparse
import json
import re
import subprocess
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]
REPOSITORY = "oooooohmygad/Axilane"
UPSTREAM = "zyfzsi/NinebotDash"
REQUIRED_CHECKS = [
    "stable_source",
    "portable_contracts",
    "full_runtime_compile",
    "protected_upstream",
    "independent_review",
]


def command(*args):
    return subprocess.run(
        args, cwd=ROOT, capture_output=True, text=True, check=True, timeout=30
    ).stdout.strip()


def commit(value):
    if not isinstance(value, str) or not re.fullmatch(r"[a-f0-9]{40}", value):
        raise ValueError("Expected an exact GitHub commit SHA")
    return value


def file_at(revision, path):
    return json.loads(command("git", "show", f"{revision}:{path}"))


def release_commit(tag):
    api = f"repos/{UPSTREAM}/git"
    ref = json.loads(command("gh", "api", f"{api}/ref/tags/{tag}"))
    if ref["ref"] != f"refs/tags/{tag}":
        raise ValueError("GitHub returned an unexpected release ref")
    target = ref["object"]
    for _ in range(8):
        if target["type"] == "commit":
            return commit(target["sha"])
        if target["type"] != "tag":
            break
        oid = commit(target["sha"])
        target = json.loads(command("gh", "api", f"{api}/tags/{oid}"))["object"]
    raise ValueError("Stable release tag does not resolve to a Git commit")


def prepare(revision):
    host = commit(command("git", "rev-parse", "--verify", "--end-of-options", f"{revision}^{{commit}}"))
    sync = file_at(host, "Sync/upstreams.json")["sources"]["ninebot"]
    lock = file_at(host, "AxilaneIntegration/FullRuntimeLock.json")
    contract = file_at(host, "AxilaneIntegration/NinebotDashContract.json")
    if (sync["source_repo"], sync["release_repo"], lock["upstream"], contract["source"]["repository"]) != (UPSTREAM,) * 4:
        raise ValueError("Axilane source configuration disagrees with its runtime provenance")

    baseline = commit(sync["source_baseline"])
    installed = (
        lock["commit"], contract["source"]["commit"], contract["full_runtime"]["source_commit"]
    )
    if installed != (baseline,) * 3:
        raise ValueError("Runtime, sync and contract pins disagree; review the Axilane baseline")

    release = json.loads(command("gh", "api", f"repos/{UPSTREAM}/releases/latest"))
    tag = release["tag_name"]
    if release["draft"] is not False or release["prerelease"] is not False or not re.fullmatch(r"v\d+\.\d+\.\d+", tag):
        raise ValueError("Latest release is not a supported stable version")
    identifier = release["id"]
    if type(identifier) is not int or identifier < 1:
        raise ValueError("GitHub returned an invalid release ID")
    target = release_commit(tag)
    current = target == baseline and sync["release_baseline_id"] == identifier
    return {
        "status": "already_current" if current else "integration_review_required",
        "release": {"tag": tag, "id": identifier, "url": release["html_url"], "commit": target},
        "spec": {
            "goal": f"Integrate and verify the NinebotDash {tag} instrument in Axilane",
            "repository": REPOSITORY,
            "target_branch": "main",
            "upstream_repository": UPSTREAM,
            "host_revision": host,
            "upstream_base_revision": baseline,
            "upstream_target_revision": target,
            "integration_branch": f"integration/ninebotdash-{tag}",
            "required_checks": REQUIRED_CHECKS,
        },
    }


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--revision", default="origin/main", help="Fetched Axilane revision")
    args = parser.parse_args()
    try:
        report = prepare(args.revision)
    except (subprocess.SubprocessError, OSError, ValueError, KeyError, TypeError) as error:
        parser.exit(2, f"Unable to prepare the instrument task: {error}\n")
    print(json.dumps(report, indent=2))


if __name__ == "__main__":
    main()
