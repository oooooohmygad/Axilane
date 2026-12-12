import unittest
from unittest.mock import patch
from urllib.error import HTTPError
from check_upstream import check, CONFIG, selection_plan, candidates, classify, VERSION

class SyncTests(unittest.TestCase):
    def request(self, path, token=None):
        cfg = CONFIG["sources"]["ninebot"]
        if "/releases?" in path:
            return [{"id": cfg["release_baseline_id"], "draft": False}]
        if "/commits/" in path:
            return {"sha": "a"*40}
        if "/compare/" in path:
            return {"status": "ahead", "ahead_by": 1,
                    "commits": [{"sha": "a"*40, "commit": {"message": "new theme"}}],
                    "files": [{"filename": "Sources/Themes/Test.swift", "status": "added"}]}
        raise AssertionError(path)

    def test_candidate_stable_and_read_only(self):
        a, b = check("ninebot", self.request), check("ninebot", self.request)
        self.assertEqual(a["status"], "ok")
        self.assertEqual(a["candidates"], b["candidates"])
        item = a["candidates"][0]
        self.assertEqual(item["state"], "review_required")
        self.assertFalse(selection_plan(a, [item["id"]])["write_allowed"])

    def test_unknown_selection(self):
        with self.assertRaises(ValueError):
            selection_plan(check("ninebot", self.request), ["bad"])

    def test_protected(self):
        self.assertEqual(classify(".github/workflows/build.yml")[1], "R4")

    def test_local_customizations_are_review_protected(self):
        paths = (
            "Polaris/Features/Device/Views/DeviceSharedViews.swift",
            "Polaris/Features/Device/BLE/HuangjinProtocol.swift",
            "Polaris/Customizations/Device/HuangjinProtocol.swift",
            "Polaris/Features/Settings/AuthorRewardSheet.swift",
            "Polaris/Assets.xcassets/AuthorWeChatReward.imageset/AuthorWeChatReward.png",
            "Polaris/Features/Mirror/BMSOverlayCard.swift",
            "Polaris/Customizations/Projection/CPVideoTranscoder.swift",
            "Polaris/Customizations/Projection/MirrorView.swift",
            "Polaris/Features/Mirror/MirrorView+Settings.swift",
            "Polaris/App/MainTabView.swift",
        )
        for path in paths:
            with self.subTest(path=path):
                self.assertEqual(classify(path), ("protected_or_supply_chain", "R4"))
                report = check("ninebot", self.request)
                report["files"][0]["path"] = path
                self.assertEqual(candidates(report)[0]["state"], "blocked")
                report["files"][0]["path"] = "Sources/Ordinary.swift"
                report["files"][0]["previous_path"] = path
                report["files"][0]["status"] = "renamed"
                self.assertEqual(candidates(report)[0]["state"], "blocked")

    def test_legacy_namespace_and_renames_for_both_sources(self):
        cases = (
            ("JiHeDrive/Features/Mirror/MirrorView.swift", "removed", None),
            ("Sources/Moved.swift", "renamed", "JiHeDrive/Features/Settings/SettingsView.swift"),
            ("JiHeDriveWidget/NewWidget.swift", "added", None),
            ("Polaris/Customizations/Design/BentoMainTabBar.swift", "modified", None),
            ("Polaris/Customizations/Vehicle/VehicleActionControls.swift", "renamed", "Sources/Old.swift"),
        )
        for source in ("jihe", "ninebot"):
            for path, status, previous in cases:
                with self.subTest(source=source, path=path):
                    report = {"source": source, "baseline": "b"*40, "head": "a"*40,
                              "source_status": "candidate", "files": [
                                  {"path": path, "status": status, "previous_path": previous},
                                  {"path": "Sources/Themes/Independent.swift", "status": "added"}]}
                    items = candidates(report)
                    protected = next(x for x in items if x["risk"] == "R4")
                    self.assertEqual(protected["state"], "blocked")
                    self.assertEqual(protected["files"][0]["path"], path)
                    self.assertTrue(all(not x["auto_merge"] for x in items))
                    self.assertIn("review_required", [x["state"] for x in items])

    def test_incomplete(self):
        r = check("ninebot", self.request)
        r["diff_may_be_incomplete"] = True
        self.assertEqual(candidates(r)[0]["state"], "blocked")

    def test_private_unavailable(self):
        def request(path, token=None):
            if "/releases?" in path:
                return [{"id": CONFIG["sources"]["jihe"]["release_baseline_id"], "draft": False}]
            raise HTTPError(path, 404, "Not Found", {}, None)
        with patch.dict(CONFIG["sources"]["jihe"], {"sync_enabled": True}):
            r = check("jihe", request)
        self.assertEqual(r["source_status"], "access_blocked")
        self.assertEqual(r["release_status"], "observed")
        self.assertEqual(r["status"], "partial")

    def test_paused_source_never_requests_network(self):
        def forbidden(*args, **kwargs):
            self.fail("paused source made a network request")
        r = check("jihe", forbidden, token="fixture-not-a-real-token")
        self.assertEqual(r["status"], "paused")
        self.assertEqual(r["source_status"], "paused")
        self.assertEqual(r["release_status"], "paused")
        self.assertEqual(r["new_releases"], [])
        self.assertEqual(r["candidates"], [])
        self.assertEqual(r["errors"], [])
        self.assertNotIn("head", r)
        with self.assertRaises(ValueError):
            selection_plan({"schema_version": VERSION, "source": "jihe",
                            "candidates": [{"id": "historic"}]}, ["historic"])

    def test_renamed_protected(self):
        r = check("ninebot", self.request)
        r["files"][0]["previous_path"] = ".github/workflows/old.yml"
        self.assertEqual(candidates(r)[0]["state"], "blocked")

if __name__ == "__main__":
    unittest.main()
