#!/usr/bin/env python3
"""Read-only upstream discovery. Never executes upstream code or advances integration locks."""
import json
import os
import sys
import urllib.request
import urllib.error
from pathlib import Path

ROOT = Path(__file__).resolve().parent
CONFIG = json.loads((ROOT / "upstreams.json").read_text())
def api(path, token=None):
    headers = {"Accept": "application/vnd.github+json", "User-Agent": "Axilane-upstream-monitor", "X-GitHub-Api-Version": "2022-11-28"}
    if token:
        headers["Authorization"] = "Bearer " + token
    with urllib.request.urlopen(urllib.request.Request("https://api.github.com/" + path, headers=headers), timeout=30) as res:
        return json.load(res)

def check(source):
    cfg = CONFIG["sources"][source]
    report = {"source": source, "integration": "not_attempted", "errors": []}
    try:
        releases = api("repos/" + cfg["release_repo"] + "/releases?per_page=20")
        report["releases"] = [{"id": x["id"], "tag": x["tag_name"], "url": x["html_url"], "published": x["published_at"]} for x in releases if not x["draft"]]
        report["new_releases"] = [x for x in report["releases"] if x["id"] > cfg["release_baseline_id"]]
    except (OSError, ValueError, KeyError) as exc:
        report["errors"].append("release check: " + str(exc))
    try:
        token = os.getenv("JIHE_UPSTREAM_READ_TOKEN") if source == "jihe" else None
        repo = cfg["source_repo"]
        branch = cfg.get("source_branch")
        if not branch:
            branch = api("repos/" + repo, token)["default_branch"]
        head = api("repos/" + repo + "/commits/" + branch, token)["sha"]
        report["head"] = head
        baseline = cfg.get("source_baseline")
        if not baseline:
            report["source_status"] = "baseline_approval_required"
        elif baseline == head:
            report["source_status"] = "unchanged"
        else:
            diff = api("repos/" + repo + "/compare/" + baseline + "..." + head, token)
            report["source_status"] = "candidate" if diff["status"] == "ahead" else "history_review_required"
            report["compare_status"] = diff["status"]
            report["ahead_by"] = diff["ahead_by"]
            report["commits"] = [{"sha": c["sha"], "subject": c["commit"]["message"].splitlines()[0]} for c in diff.get("commits", [])]
            report["files"] = [{"path": f["filename"], "status": f["status"], "previous_path": f.get("previous_filename")} for f in diff.get("files", [])]
            report["diff_may_be_incomplete"] = diff["ahead_by"] > len(report["commits"]) or len(report["files"]) >= 300
    except urllib.error.HTTPError as exc:
        report["source_status"] = "access_blocked" if exc.code in (401,403,404) else "request_failed"
        report["errors"].append("source check: HTTP " + str(exc.code))
    except (OSError, ValueError, KeyError) as exc:
        report["source_status"] = "request_failed"
        report["errors"].append("source check: " + str(exc))
    return report

if __name__ == "__main__":
    source = sys.argv[1]
    if source not in CONFIG["sources"]:
        raise SystemExit("unknown source")
    result = check(source)
    print(json.dumps(result, ensure_ascii=False, indent=2))
    # Keep release observations even if private source is unavailable.
    sys.exit(1 if result["errors"] else 0)
