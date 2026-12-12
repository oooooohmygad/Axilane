"""Operator-local candidate preference history; never an authorization to integrate."""
import argparse
import json
from datetime import datetime, timezone
from pathlib import Path
from ledger import Ledger, digest

STATES = ("selected", "deferred", "rejected", "reconsidered")

class Decisions:
    def __init__(self, ledger):
        self.ledger = ledger
        self.db = ledger.db
        self.db.execute("""CREATE TABLE IF NOT EXISTS decisions (
            seq INTEGER PRIMARY KEY AUTOINCREMENT,
            event_id TEXT UNIQUE NOT NULL,
            report_id TEXT NOT NULL REFERENCES observations(id),
            candidate_id TEXT NOT NULL,
            body TEXT NOT NULL
        )""")
    def record(self, report_id, candidate_id, state, reason):
        if state not in STATES or not isinstance(reason, str) or not 1 <= len(reason.strip()) <= 1000:
            raise ValueError("invalid preference")
        report = self.ledger.get(report_id)
        item = next((c for c in report["candidates"] if c["id"] == candidate_id), None)
        if item is None:
            raise ValueError("candidate not found")
        event = {"report_id": report_id, "candidate_id": candidate_id, "source": report["source"],
                 "head": report.get("head"), "state": state, "reason": reason.strip(),
                 "recorded_at": datetime.now(timezone.utc).isoformat(),
                 "risk": item["risk"], "candidate_state": item["state"], "write_allowed": False}
        eid = digest(event)
        with self.db:
            self.db.execute("INSERT OR IGNORE INTO decisions(event_id,report_id,candidate_id,body) VALUES(?,?,?,?)",
                            (eid, report_id, candidate_id, json.dumps(event, ensure_ascii=False, sort_keys=True)))
        return {"event_id":eid, **event}
    def history(self, report_id, candidate_id):
        if not any(c["id"] == candidate_id for c in self.ledger.get(report_id)["candidates"]):
            raise ValueError("candidate not found")
        rows = self.db.execute("SELECT event_id, body FROM decisions WHERE report_id=? AND candidate_id=? ORDER BY seq",
                               (report_id, candidate_id)).fetchall()
        result = []
        for eid, body in rows:
            event = json.loads(body)
            if digest(event) != eid:
                raise ValueError("decision integrity mismatch")
            result.append({"event_id":eid, **event})
        return result

def main():
    p = argparse.ArgumentParser(description=__doc__)
    p.add_argument("--db", type=Path, default=Path.home()/".polaris"/"observations.sqlite3")
    sub = p.add_subparsers(dest="command",required=True)
    for name in ("record","history"):
        q = sub.add_parser(name)
        q.add_argument("report_id")
        q.add_argument("candidate_id")
        if name == "record":
            q.add_argument("state", choices=STATES)
            q.add_argument("--reason", required=True)
    a = vars(p.parse_args())
    db, cmd = a.pop("db"), a.pop("command")
    ledger = Ledger(db)
    try:
        print(json.dumps(getattr(Decisions(ledger),cmd)(**a),ensure_ascii=False,indent=2))
    except ValueError:
        print(json.dumps({"error":"invalid_request_or_record"}))
        return 2
    finally:
        ledger.close()
    return 0

if __name__ == "__main__":
    raise SystemExit(main())
