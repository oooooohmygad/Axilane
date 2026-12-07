import json
import subprocess
import tempfile
import unittest
from pathlib import Path
from check_upstream import check
import test_upstream
from ledger import Ledger
from protection import verify
from maintenance import Maintenance

class LedgerTests(unittest.TestCase):
    def test_reopen_and_review_only(self):
        with tempfile.TemporaryDirectory() as d:
            path = Path(d)/"ledger.sqlite3"
            a = Ledger(path)
            report = check("ninebot", test_upstream.SyncTests().request)
            rid = a.record(report)
            self.assertEqual(a.record(report),rid)
            a.close()
            b = Ledger(path)
            self.assertEqual(b.history("ninebot")[0]["report_id"],rid)
            ids = [x["id"] for x in b.list_candidates(rid)]
            self.assertFalse(b.plan(rid,ids)["write_allowed"])
            self.assertEqual(b.plan(rid,ids), b.plan(rid,ids))
            b.close()
    def test_corruption_and_unknown(self):
        with tempfile.TemporaryDirectory() as d:
            a = Ledger(Path(d)/"ledger")
            rid = a.record(check("ninebot", test_upstream.SyncTests().request))
            with a.db:
                a.db.execute("UPDATE observations SET body='{}' WHERE id=?", (rid,))
            with self.assertRaises(ValueError):
                a.get(rid)
            with self.assertRaises(ValueError):
                a.get("../report")
            a.close()
    def test_no_write_tools(self):
        with tempfile.TemporaryDirectory() as d:
            m = Maintenance(Path(d)/"db")
            self.assertFalse(hasattr(m,"merge_integration"))
            with self.assertRaises(ValueError):
                m.plan_integration("a"*64, [])
            m.close()

class ProtectionTests(unittest.TestCase):
    def test_add_delete_and_policy_tampering(self):
        with tempfile.TemporaryDirectory() as d:
            p = Path(d)
            def git(*a):
                return subprocess.check_output(["git","-C",d,*a], stderr=subprocess.DEVNULL).decode().strip()
            def commit():
                git("add","-A")
                git("commit","-m","test")
                return git("rev-parse","HEAD")
            git("init")
            git("config","user.email","test@example.invalid")
            git("config","user.name","Test")
            (p/"Sync").mkdir()
            (p/"Sync/upstreams.json").write_text(json.dumps({"protected_paths":["Custom/"]}))
            (p/"Custom").mkdir()
            (p/"Custom/a").write_text("original")
            base=commit()
            (p/"unprotected").write_text("new")
            clean=commit()
            self.assertEqual(verify(p,base,clean)["status"],"pass")
            (p/"Custom/a").unlink()
            (p/"Custom/b").write_text("new")
            (p/"Sync/upstreams.json").write_text(json.dumps({"protected_paths":["other"]}))
            changed=verify(p,base,commit())
            self.assertEqual(changed["status"],"blocked")
            self.assertEqual({x["path"] for x in changed["changes"]},{"Custom/a","Custom/b","Sync/upstreams.json"})
