"""Local durable observation ledger. No code integration or approval authority."""
import hashlib
import json
import re
import sqlite3
from pathlib import Path
from check_upstream import CONFIG, VERSION, selection_plan

def canonical(value):
    return json.dumps(value, sort_keys=True, separators=(",", ":"), ensure_ascii=False)

def digest(value):
    return hashlib.sha256(canonical(value).encode("utf-8")).hexdigest()

class Ledger:
    def __init__(self, path):
        self.path = Path(path)
        self.path.parent.mkdir(parents=True, exist_ok=True)
        self.db = sqlite3.connect(self.path, timeout=15)
        self.db.execute("PRAGMA foreign_keys=ON")
        self.db.executescript("""
        CREATE TABLE IF NOT EXISTS observations (
            id TEXT PRIMARY KEY, source TEXT NOT NULL, checked_at TEXT NOT NULL,
            body TEXT NOT NULL
        );
        CREATE INDEX IF NOT EXISTS observation_source_time
            ON observations(source, checked_at, id);
        CREATE TABLE IF NOT EXISTS candidate_history (
            report_id TEXT NOT NULL REFERENCES observations(id),
            candidate_id TEXT NOT NULL, PRIMARY KEY(report_id, candidate_id)
        );
        """)
    def close(self):
        self.db.close()
    def record(self, report):
        if (report.get("schema_version") != VERSION or report.get("source") not in CONFIG["sources"]
                or not isinstance(report.get("checked_at"), str) or not isinstance(report.get("candidates"), list)):
            raise ValueError("invalid observation")
        # Only the trusted runner may call record; never expose it as an MCP tool.
        rid = digest(report)
        with self.db:
            self.db.execute("INSERT OR IGNORE INTO observations VALUES (?, ?, ?, ?)",
                            (rid, report["source"], report["checked_at"], canonical(report)))
            for item in report["candidates"]:
                self.db.execute("INSERT OR IGNORE INTO candidate_history VALUES (?, ?)", (rid, item["id"]))
        return rid
    def get(self, rid):
        if not isinstance(rid, str) or not re.fullmatch(r"[a-f0-9]{64}", rid):
            raise ValueError("invalid report ID")
        row = self.db.execute("SELECT body FROM observations WHERE id=?", (rid,)).fetchone()
        if row is None:
            raise ValueError("report not found")
        report = json.loads(row[0])
        if digest(report) != rid:
            raise ValueError("report integrity mismatch")
        return report
    def history(self, source, limit=20):
        if source not in CONFIG["sources"] or type(limit) is not int or not 1 <= limit <= 100:
            raise ValueError("invalid history query")
        rows = self.db.execute("SELECT id, checked_at FROM observations WHERE source=? ORDER BY checked_at DESC, id DESC LIMIT ?",
                               (source, limit)).fetchall()
        return [{"report_id": rid, "checked_at": stamp} for rid, stamp in rows]
    def list_candidates(self, rid):
        return self.get(rid)["candidates"]
    def plan(self, rid, ids):
        report = self.get(rid)
        plan = selection_plan(report, ids)
        plan["report_id"] = rid
        plan["plan_digest"] = digest(plan)
        return plan
