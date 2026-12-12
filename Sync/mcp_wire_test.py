"""MCP stdio wire tests; run only in the dedicated SDK-enabled job."""
import asyncio
import json
import os
import sys
import tempfile
import unittest
from pathlib import Path
from mcp import ClientSession, StdioServerParameters
from mcp.client.stdio import stdio_client
from check_upstream import check
from ledger import Ledger
import test_upstream

ROOT = Path(__file__).resolve().parent

class WireTests(unittest.TestCase):
    def test_stdio_round_trip(self):
        async def run():
            with tempfile.TemporaryDirectory() as d:
                db = Path(d)/"observations.sqlite3"
                ledger = Ledger(db)
                report = check("ninebot", test_upstream.SyncTests().request)
                rid = ledger.record(report)
                cid = report["candidates"][0]["id"]
                ledger.close()
                params = StdioServerParameters(command=sys.executable,
                    args=[str(ROOT/"mcp_server.py")],
                    env={"POLARIS_LEDGER_PATH":str(db)})
                async with stdio_client(params) as (reader,writer):
                    async with ClientSession(reader,writer) as client:
                        init = await client.initialize()
                        self.assertEqual(init.serverInfo.name,"polaris-maintenance")
                        tools = await client.list_tools()
                        self.assertEqual({t.name for t in tools.tools},
                            {"check_upstream","list_reports","get_report","list_candidates","plan_integration"})
                        self.assertTrue(all(t.outputSchema["type"]=="object" for t in tools.tools))
                        history = await client.call_tool("list_reports",{"source":"ninebot"})
                        self.assertFalse(history.isError)
                        self.assertEqual(history.structuredContent["items"][0]["report_id"],rid)
                        result = await client.call_tool("get_report",{"report_id":rid})
                        self.assertFalse(result.isError)
                        self.assertEqual(result.structuredContent,report)
                        plan = await client.call_tool("plan_integration",{"report_id":rid,"candidate_ids":[cid]})
                        self.assertFalse(plan.isError)
                        self.assertFalse(plan.structuredContent["write_allowed"])
                        bad = await client.call_tool("list_reports",{"source":"ninebot","limit":0})
                        self.assertTrue(bad.isError)
                        bad = await client.call_tool("plan_integration",{"report_id":rid,"candidate_ids":[cid],"approved":True})
                        self.assertTrue(bad.isError)
                        resources = await client.list_resources()
                        self.assertEqual(len(resources.resources),5)
                        dashboard = await client.read_resource("polaris://dashboard-contract")
                        contract = json.loads(dashboard.contents[0].text)
                        self.assertEqual(len(contract["preview"]["model_catalog"]),5)
                        self.assertEqual(contract["preview"]["render_test_cases"],15)
                        self.assertFalse(contract["preview"]["release_allowed"])
                        result = await client.read_resource("polaris://upstreams")
                        upstream = json.loads(result.contents[0].text)
                        self.assertEqual(upstream["interval_hours"],6)
                        self.assertFalse(upstream["sources"]["jihe"]["sync_enabled"])
                        self.assertTrue(upstream["sources"]["ninebot"]["sync_enabled"])
                        paused = await client.call_tool("check_upstream", {"source":"jihe"})
                        self.assertFalse(paused.isError)
                        self.assertEqual(paused.structuredContent["report"]["status"], "paused")
                        self.assertEqual(paused.structuredContent["report"]["candidates"], [])
                        self.assertEqual(paused.structuredContent["report"]["release_status"], "paused")
                        self.assertNotIn("head", paused.structuredContent["report"])
                        policy = upstream["design_policy"]
                        self.assertEqual(policy, contract["design_policy"])
                        self.assertEqual(policy["visual_style"]["source"], "Color Bento")
                        self.assertEqual(policy["app_structure"]["source"], "jihe-drive-ios user reference screenshots")
                        self.assertEqual(policy["app_structure"]["tabs"], ["车辆","设备","仪表","我的"])
                        self.assertEqual(policy["dashboard_structure"]["source"], "NinebotDash user reference screenshots")
                        self.assertEqual(policy["dashboard_structure"]["scope"], "third tab 仪表 only")
                        self.assertIn("standalone telemetry metric grid", policy["dashboard_structure"]["prohibited"])
                        self.assertTrue(policy["review"]["screenshot_review_required"])
                        result = await client.read_resource("polaris://reports/"+rid)
                        self.assertEqual(json.loads(result.contents[0].text),report)
        asyncio.run(asyncio.wait_for(run(),timeout=45))

if __name__ == "__main__":
    unittest.main()
