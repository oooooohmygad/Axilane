"""Offline dual-upstream conflict fixtures using real Git commits and the live overlay manifest."""
import json
import subprocess
import tempfile
import unittest
from pathlib import Path

from protection import verify
from check_upstream import candidates

ROOT = Path(__file__).resolve().parent.parent
POLICY = json.loads((ROOT / "Sync/upstreams.json").read_text())
OVERLAY = json.loads((ROOT / "PolarisIntegration/CustomizationOverlay.json").read_text())


class CustomizationConflictTests(unittest.TestCase):
    def setUp(self):
        temp = tempfile.TemporaryDirectory()
        self.addCleanup(temp.cleanup)
        self.repo = Path(temp.name)
        self.git("init")
        self.git("config", "user.name", "Fixture")
        self.git("config", "user.email", "fixture@example.invalid")
        self.git("config", "core.filemode", "true")
        self.write("Sync/upstreams.json", json.dumps(POLICY))
        self.write("PolarisIntegration/CustomizationOverlay.json", json.dumps(OVERLAY))
        self.paths = sorted({m["base_path"] for m in OVERLAY["replacements"]}
                            | {m["local_path"] for m in OVERLAY["replacements"]}
                            | {m["path"] for m in OVERLAY["local_modules"]})
        for path in self.paths:
            self.write(path, "reviewed source: " + path)
        self.base = self.commit("reviewed product fixture")

    def git(self, *args):
        return subprocess.check_output(["git", "-C", str(self.repo), *args],
                                       stderr=subprocess.DEVNULL).decode().strip()

    def write(self, path, value):
        target = self.repo / path
        target.parent.mkdir(parents=True, exist_ok=True)
        target.write_text(value)

    def commit(self, message):
        self.git("add", "-A")
        self.git("commit", "-m", message)
        return self.git("rev-parse", "HEAD")

    def reset(self):
        self.git("reset", "--hard", self.base)
        self.git("clean", "-fd")

    def test_every_registered_source_protected_for_each_upstream(self):
        for source in ("jihe", "ninebot"):
            with self.subTest(source=source):
                self.reset()
                for path in self.paths:
                    self.write(path, source + " candidate overwrite")
                result = verify(self.repo, self.base, self.commit(source + " overwrite"))
                self.assertEqual(result["status"], "blocked")
                self.assertEqual({x["path"] for x in result["changes"]}, set(self.paths))
                report = {"source": source, "baseline": self.base, "head": result["candidate"],
                          "source_status": "candidate", "files": [
                              {"path": path, "status": "modified", "previous_path": None}
                              for path in self.paths]}
                self.assertTrue(all(x["state"] == "blocked" and not x["auto_merge"]
                                    for x in candidates(report)))

    def test_rename_delete_add_mode_and_policy_tamper(self):
        deleted = OVERLAY["replacements"][0]["base_path"]
        renamed = OVERLAY["local_modules"][0]["path"]
        mode_changed = OVERLAY["local_modules"][1]["path"]
        added = "Polaris/Customizations/Unexpected.swift"
        (self.repo / deleted).unlink()
        destination = self.repo / "Sources/Moved.swift"
        destination.parent.mkdir(parents=True)
        (self.repo / renamed).rename(destination)
        self.write(added, "unreviewed")
        (self.repo / mode_changed).chmod(0o755)
        self.write("Sync/upstreams.json", json.dumps({"protected_paths": ["Sources/"]}))
        result = verify(self.repo, self.base, self.commit("mixed conflict"))
        self.assertEqual(result["status"], "blocked")
        changes = {x["path"]: x for x in result["changes"]}
        self.assertEqual(set(changes), {deleted, renamed, mode_changed, added, "Sync/upstreams.json"})
        self.assertEqual(changes[deleted]["status"], "deleted")
        self.assertEqual(changes[renamed]["status"], "deleted")
        self.assertEqual(changes[added]["status"], "added")
        self.assertNotEqual(changes[mode_changed]["before"]["mode"], changes[mode_changed]["after"]["mode"])

    def test_independent_upstream_feature_not_blocked_by_path_gate(self):
        self.write("Sources/Themes/NewFeature.swift", "new feature fixture")
        result = verify(self.repo, self.base, self.commit("independent feature"))
        self.assertEqual(result["status"], "pass")
        self.assertEqual(result["changes"], [])
        # Path gate success is not approval or runtime validation.


if __name__ == "__main__":
    unittest.main()
