#!/usr/bin/env python3
"""Versioned, read-only service for Actions, CLI and future MCP adapters."""
import argparse
import hashlib
import json
import os
import sys
import urllib.error
import urllib.request
from datetime import datetime, timezone
from pathlib import Path

ROOT = Path(__file__).resolve().parent
CONFIG = json.loads((ROOT / "upstreams.json").read_text())
VERSION = "1.0.0"

def api(path, token=None):
    headers = {"Accept": "application/vnd.github+json", "User-Agent": "Polaris-upstream-monitor", "X-GitHub-Api-Version": "2022-11-28"}
    if token:
        headers["Authorization"] = "Bearer " + token
    with urllib.request.urlopen(urllib.request.Request("https://api.github.com/" + path, headers=headers), timeout=30) as res:
        return json.load(res)

def error_code(exc):
    if isinstance(exc, urllib.error.HTTPError):
        return "access_blocked" if exc.code in (401, 403, 404) else "http_" + str(exc.code)
    return "request_or_payload_error"

def release_changes(cfg, request):
    # Scan bounded pages until the pinned baseline is found. Never infer chronology from IDs.
    found, recent = False, []
    for page in range(1, 11):
        rows = request("repos/" + cfg["release_repo"] + "/releases?per_page=100&page=" + str(page))
        for x in rows:
            if x["id"] == cfg["release_baseline_id"]:
                return recent, True
            if not x["draft"]:
                recent.append({"id": x["id"], "tag": x["tag_name"], "url": x["html_url"], "published": x["published_at"], "prerelease": x["prerelease"]})
        if len(rows) < 100:
            break
    return recent, found

def classify(path):
    # Use the reviewed product-path rules as well as upstream risk heuristics.
    # A renamed file is classified at both old and new paths by candidates().
    # Jihe candidates may still use the original product directory names.
    # Compare their known namespace aliases as well as the unchanged evidence path.
    root, sep, tail = path.partition("/")
    aliases = {"jihedrive": "Polaris", "jihedrivewidget": "PolarisWidget"}
    product_path = aliases.get(root.lower(), root) + sep + tail
    if any(candidate.startswith(rule) if rule.endswith("/") else candidate == rule
           for candidate in (path, product_path) for rule in CONFIG["protected_paths"]):
        return "protected_or_supply_chain", "R4"
    p = path.lower()
    if any(x in p for x in ("license", "notice", "disclaimer", "entitlement", "identity", "signing", "secret", "private", "credential", ".github/", "project.yml", "info.plist", "package.swift", "sync/", "agents.md", "build", "branding", "release")):
        return "protected_or_supply_chain", "R4"
    if any(x in p for x in ("streamer", "protocol", "bluetooth", "ble", "carplay", "mirror", "controller", "pxc", "network")):
        return "connectivity", "R3"
    if any(x in p for x in ("theme", "renderer", "canvas", "reactive", "resources/")):
        return "themes_and_rendering", "R2"
    if any(x in p for x in ("bms", "meter", "telemetry", "battery", "vehicle", "navigation")):
        return "telemetry_and_vehicle", "R2"
    return "unclassified", "R2"

def candidate_id(source, baseline, head, category):
    return source + "-" + hashlib.sha256(("|".join((source, baseline or "", head or "", category))).encode()).hexdigest()[:20]

def candidates(report):
    if report.get("source_status") not in ("candidate", "history_review_required"):
        return []
    groups = {}
    for file in report.get("files", []):
        category, risk = classify(file["path"])
        if file.get("previous_path"):
            old_category, old_risk = classify(file["previous_path"])
            if old_risk > risk:
                category, risk = old_category, old_risk
        if file["status"] in ("removed", "renamed") and risk < "R3":
            risk = "R3"
        g = groups.setdefault(category, {"risk": risk, "files": []})
        g["risk"] = max(g["risk"], risk)
        g["files"].append(file)
    return [{"id": candidate_id(report["source"], report["baseline"], report.get("head"), k),
             "category": k, "risk": v["risk"], "files": v["files"],
             "state": "blocked" if report.get("diff_may_be_incomplete") or report["source_status"] != "candidate" or v["risk"] == "R4" else "review_required",
             "dependencies": "not_analyzed", "license": "not_verified", "auto_merge": False}
            for k, v in sorted(groups.items())]

def check(source, request=api, token=None):
    cfg = CONFIG["sources"][source]
    report = {"schema_version": VERSION, "source": source, "checked_at": datetime.now(timezone.utc).isoformat(),
              "baseline": cfg.get("source_baseline"), "integration": "not_attempted", "errors": [], "new_releases": [], "candidates": []}
    # Explicit source pause applies to releases AND source, before any network request.
    if cfg.get("sync_enabled") is not True:
        report.update(status="paused", source_status="paused", release_status="paused",
                      pause_reason=cfg.get("pause_reason", "source_not_enabled"))
        return report
    try:
        rows, complete = release_changes(cfg, request)
        report["release_status"] = "observed" if complete else "baseline_not_found_or_scan_limit"
        report["new_releases"] = rows if complete else []
        if not complete:
            report["errors"].append({"stage": "releases", "code": "release_history_incomplete"})
    except (OSError, ValueError, KeyError, TypeError) as exc:
        report["release_status"] = "request_failed"
        report["errors"].append({"stage": "releases", "code": error_code(exc)})
    try:
        repo = cfg["source_repo"]
        branch = cfg.get("source_branch") or request("repos/" + repo, token)["default_branch"]
        head = request("repos/" + repo + "/commits/" + branch, token)["sha"]
        report["head"] = head
        baseline = cfg.get("source_baseline")
        if not baseline:
            report["source_status"] = "baseline_approval_required"
        elif baseline == head:
            report["source_status"] = "unchanged"
        else:
            prefix = "repos/" + repo + "/compare/" + baseline + "..." + head
            diff = request(prefix + "?per_page=100&page=1", token)
            commits = list(diff["commits"])
            files = diff["files"]
            for page in range(2, 11):
                if len(commits) >= diff["ahead_by"]:
                    break
                batch = request(prefix + "?per_page=100&page=" + str(page), token)["commits"]
                if not batch:
                    break
                commits.extend(batch)
            report["source_status"] = "candidate" if diff["status"] == "ahead" else "history_review_required"
            report["compare_status"] = diff["status"]
            report["ahead_by"] = diff["ahead_by"]
            report["commits"] = [{"sha": c["sha"], "subject": c["commit"]["message"].splitlines()[0] if c["commit"]["message"] else ""} for c in commits]
            report["files"] = [{"path": f["filename"], "status": f["status"], "previous_path": f.get("previous_filename")} for f in files]
            report["diff_may_be_incomplete"] = diff["ahead_by"] != len({c["sha"] for c in commits}) or len(files) >= 300
    except (OSError, ValueError, KeyError, TypeError) as exc:
        code = error_code(exc)
        report["source_status"] = "access_blocked" if code == "access_blocked" else "request_failed"
        report["errors"].append({"stage": "source", "code": code})
    report["candidates"] = candidates(report)
    report["status"] = "partial" if report["errors"] or report["source_status"] in ("baseline_approval_required", "history_review_required") or report.get("diff_may_be_incomplete") else "ok"
    return report

def selection_plan(report, ids):
    if report.get("schema_version") != VERSION:
        raise ValueError("unsupported report schema")
    if CONFIG["sources"].get(report.get("source"), {}).get("sync_enabled") is not True:
        raise ValueError("upstream paused; integration planning disabled")
    by_id = {x["id"]: x for x in report["candidates"]}
    if not ids or any(i not in by_id for i in ids):
        raise ValueError("unknown or empty candidate selection")
    return {"schema_version": VERSION, "source": report["source"], "head": report.get("head"),
            "selected": [by_id[i] for i in sorted(set(ids))], "state": "review_only",
            "write_allowed": False, "required": ["source_authorization", "dependency_closure", "license_review", "protected_path_review", "tests", "approval"]}

def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("source", choices=CONFIG["sources"])
    args = parser.parse_args()
    token = os.getenv("JIHE_UPSTREAM_READ_TOKEN") if args.source == "jihe" and CONFIG["sources"]["jihe"].get("sync_enabled") is True else None
    result = check(args.source, token=token)
    print(json.dumps(result, ensure_ascii=False, indent=2))
    return 0 if result["status"] in ("ok", "paused") else 2

if __name__ == "__main__":
    sys.exit(main())
