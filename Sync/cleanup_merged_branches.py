#!/usr/bin/env python3
"""Clean up only integrated, inactive Axilane development refs in this repository."""
import json
import os
import re
import subprocess

REPO = "oooooohmygad/Axilane"
KEEP = {"main", "axilane/bootstrap", "jihe-baseline"}

def run(*args):
    return subprocess.check_output(args, text=True).strip()

def api(path, paginate=False):
    cmd = ["gh", "api"]
    if paginate:
        cmd += ["--paginate", "--slurp"]
    result = json.loads(run(*cmd, path))
    return [item for page in result for item in page] if paginate else result

def active_branches():
    active = set()
    for pr in api(f"repos/{REPO}/pulls?state=open&per_page=100", True):
        for endpoint in (pr["head"], pr["base"]):
            if endpoint.get("repo") and endpoint["repo"]["full_name"].lower() == REPO.lower():
                active.add(endpoint["ref"])
    return active

def main():
    if os.environ.get("GITHUB_REPOSITORY") != REPO or os.environ.get("GITHUB_REF") != "refs/heads/main":
        raise SystemExit("Cleanup is restricted to trusted Axilane Main.")
    main_sha = api(f"repos/{REPO}/git/ref/heads/main")["object"]["sha"]
    if run("git", "rev-parse", "HEAD") != main_sha:
        raise SystemExit("Main changed during setup; no branches removed.")
    for item in api(f"repos/{REPO}/branches?per_page=100", True):
        branch = item["name"]
        sha = item["commit"]["sha"]
        if branch in KEEP or not re.fullmatch(r"axilane/[A-Za-z0-9._/-]+", branch) or item.get("protected"):
            continue
        if not re.fullmatch(r"[0-9a-f]{40}", sha):
            raise SystemExit("Invalid branch SHA.")
        if subprocess.run(["git", "merge-base", "--is-ancestor", sha, main_sha], stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL).returncode != 0:
            print(f"Retained unmerged or unrelated branch: {branch}")
            continue
        if branch in active_branches():
            print(f"Retained branch used by an open PR: {branch}")
            continue
        if api(f"repos/{REPO}/git/ref/heads/main")["object"]["sha"] != main_sha:
            raise SystemExit("Main changed; stopping cleanup.")
        ref = "refs/heads/" + branch
        # The lease checks the exact reviewed branch tip, preventing deletion
        # if someone has pushed new work after the ancestry check.
        subprocess.run(["git", "push", f"--force-with-lease={ref}:{sha}", "origin", f":{ref}"], check=True)
        print(f"Deleted merged branch: {branch} ({sha[:12]})")

if __name__ == "__main__":
    main()
