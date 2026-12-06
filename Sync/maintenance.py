"""CLI/service boundary for a future MCP transport. No source writes."""
import argparse
import json
import os
from pathlib import Path
from check_upstream import CONFIG, check, VERSION
from ledger import Ledger

class Maintenance:
    def __init__(self, db_path):
        self.ledger = Ledger(db_path)
    def close(self):
        self.ledger.close()
    def check_upstream(self, source):
        if source not in CONFIG["sources"]:
            raise ValueError("unknown upstream")
        token = os.getenv("JIHE_UPSTREAM_READ_TOKEN") if source == "jihe" and CONFIG["sources"]["jihe"].get("sync_enabled") is True else None
        report = check(source, token=token)
        return {"schema_version": VERSION, "report_id": self.ledger.record(report), "report": report}
    def list_reports(self, source, limit=20):
        return self.ledger.history(source, limit)
    def get_report(self, report_id):
        return self.ledger.get(report_id)
    def list_candidates(self, report_id):
        return self.ledger.list_candidates(report_id)
    def plan_integration(self, report_id, candidate_ids):
        if not isinstance(candidate_ids, list) or not candidate_ids or len(candidate_ids)>100 or any(not isinstance(x,str) for x in candidate_ids) or len(set(candidate_ids)) != len(candidate_ids):
            raise ValueError("invalid candidate IDs")
        return self.ledger.plan(report_id, candidate_ids)

def main():
    p = argparse.ArgumentParser()
    p.add_argument("--db", type=Path, default=Path.home()/".axilane"/"observations.sqlite3")
    sub = p.add_subparsers(dest="tool", required=True)
    sub.add_parser("check_upstream").add_argument("source", choices=CONFIG["sources"])
    h = sub.add_parser("list_reports")
    h.add_argument("source", choices=CONFIG["sources"])
    h.add_argument("--limit", type=int, default=20)
    for name in ("get_report","list_candidates","plan_integration"):
        q = sub.add_parser(name)
        q.add_argument("report_id")
        if name == "plan_integration":
            q.add_argument("candidate_ids", nargs="+")
    a = vars(p.parse_args())
    db, name = a.pop("db"), a.pop("tool")
    service = Maintenance(db)
    try:
        allowed = {k:getattr(service,k) for k in ("check_upstream","list_reports","get_report","list_candidates","plan_integration")}
        result = allowed[name](**a)
        print(json.dumps(result, ensure_ascii=False, indent=2))
        return 2 if name == "check_upstream" and result["report"]["status"] not in ("ok", "paused") else 0
    except ValueError:
        print(json.dumps({"schema_version":VERSION,"error":"invalid_request_or_report"}))
        return 2
    finally:
        service.close()

if __name__ == "__main__":
    raise SystemExit(main())
