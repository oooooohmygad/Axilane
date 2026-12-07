"""Compare protected paths against a reviewed Git commit, including adds/deletes/mode changes.
Run with trusted code and policy, outside the candidate's execution context.
"""
import argparse
import hashlib
import json
import re
import subprocess
from pathlib import Path

def git(repo, *args):
    return subprocess.check_output(["git", "-C", str(repo), *args])

def sha(value):
    if not re.fullmatch(r"[a-f0-9]{40}", value):
        raise ValueError("immutable full commit SHA required")
    return value

def tree(repo, commit):
    commit = sha(commit)
    if git(repo, "cat-file", "-t", commit).strip() != b"commit":
        raise ValueError("expected commit")
    result = {}
    for row in git(repo, "ls-tree", "-r", "-z", commit).split(b"\0"):
        if not row:
            continue
        meta, path = row.split(b"\t", 1)
        mode, kind, oid = meta.decode("ascii").split()
        result[path.decode("utf-8", errors="strict")] = (mode, kind, oid)
    return result

def matches(path, rules):
    return any(path.startswith(rule) if rule.endswith("/") else path == rule for rule in rules)

def manifest(repo, commit, rules):
    output = {}
    for path, (mode, kind, oid) in tree(repo, commit).items():
        if matches(path, rules):
            # Submodules are not regular files; record their commit ID and mode.
            content = git(repo, "cat-file", "blob", oid) if kind == "blob" else oid.encode("ascii")
            output[path] = {"mode": mode, "kind": kind, "sha256": hashlib.sha256(content).hexdigest()}
    return output

def verify(repo, baseline, candidate):
    # Policy comes ONLY from baseline, never from candidate.
    raw = git(repo, "show", sha(baseline) + ":Sync/upstreams.json")
    rules = json.loads(raw)["protected_paths"]
    if not isinstance(rules, list) or not rules or any(not isinstance(x,str) or not x for x in rules):
        raise ValueError("invalid trusted protection rules")
    rules = sorted(set(rules + ["AGENTS.md", ".github/", "Sync/", "AxilaneIntegration/", ".gitmodules"]))
    old, new = manifest(repo, baseline, rules), manifest(repo, candidate, rules)
    changes = []
    for path in sorted(old.keys() | new.keys()):
        if old.get(path) != new.get(path):
            changes.append({"path": path, "status": "added" if path not in old else "deleted" if path not in new else "modified",
                            "before": old.get(path), "after": new.get(path)})
    return {"schema_version": "1.0.0", "baseline": baseline, "candidate": candidate,
            "status": "blocked" if changes else "pass", "changes": changes, "protected_count": len(old)}

def main():
    p = argparse.ArgumentParser()
    p.add_argument("--repo", type=Path, default=Path.cwd())
    p.add_argument("--baseline", required=True)
    p.add_argument("--candidate", required=True)
    a = p.parse_args()
    result = verify(a.repo, a.baseline, a.candidate)
    print(json.dumps(result, ensure_ascii=False, indent=2))
    return 0 if result["status"] == "pass" else 2

if __name__ == "__main__":
    raise SystemExit(main())
