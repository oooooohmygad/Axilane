import tempfile
import unittest
from pathlib import Path
from ledger import Ledger
from decisions import Decisions
from check_upstream import check
import test_upstream

class DecisionTests(unittest.TestCase):
    def test_history_never_grants_write_permission(self):
        with tempfile.TemporaryDirectory() as d:
            path=Path(d)/"ledger"
            ledger=Ledger(path)
            report=check("ninebot",test_upstream.SyncTests().request)
            rid=ledger.record(report)
            cid=report["candidates"][0]["id"]
            decisions=Decisions(ledger)
            for state in ("deferred","reconsidered","selected"):
                result=decisions.record(rid,cid,state,"operator preference")
                self.assertFalse(result["write_allowed"])
            with self.assertRaises(ValueError):
                decisions.record(rid,cid,"approved","invalid")
            ledger.close()
            ledger=Ledger(path)
            self.assertEqual([e["state"] for e in Decisions(ledger).history(rid,cid)],["deferred","reconsidered","selected"])
            self.assertFalse(ledger.plan(rid,[cid])["write_allowed"])
            ledger.close()
