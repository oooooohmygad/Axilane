"""Regression tests for the manifest gate (no upstream access required)."""
import copy
import tempfile
import unittest
from pathlib import Path
from customization_overlay import git_blob, validate_overlay


class OverlayTests(unittest.TestCase):
    def setUp(self):
        self.temp = tempfile.TemporaryDirectory()
        self.addCleanup(self.temp.cleanup)
        self.root = Path(self.temp.name)
        self.base = "Axilane/Core/Original.swift"
        self.local = "Axilane/Customizations/Projection/Local.swift"
        self.module = "Axilane/Customizations/Dashboard/Relay.swift"
        self.prefix = "Axilane/Customizations/"
        for name in (self.base, self.local, self.module):
            file = self.root / name
            file.parent.mkdir(parents=True, exist_ok=True)
            file.write_text(name)
        self.manifest = {
            "local_root": self.prefix, "local_owned_roots": [self.prefix],
            "replacements": [{
                "base_path": self.base, "local_path": self.local,
                "reviewed_base_blob": git_blob((self.root / self.base).read_bytes()),
                "upstream_family": "jihe", "strategy": "explicit_build_replacement"
            }],
            "local_modules": [{"path": self.module, "owner": "local"}]
        }
        self.config = {"protected_paths": [self.prefix, self.base],
                       "customization_isolation": {"manifest": "AxilaneIntegration/CustomizationOverlay.json"}}
        self.project = '      - path: Axilane\n        excludes:\n          - "Info.plist"\n          - "Core/Original.swift"\n    settings:\n'

    def check(self, manifest=None, project=None):
        validate_overlay(self.root, manifest or self.manifest, self.config, project or self.project)

    def test_valid(self):
        self.check()

    def test_drift(self):
        (self.root / self.base).write_text("upstream update")
        with self.assertRaisesRegex(ValueError, "base drift"):
            self.check()

    def test_duplicate_mapping(self):
        data = copy.deepcopy(self.manifest)
        data["replacements"].append(data["replacements"][0])
        with self.assertRaisesRegex(ValueError, "duplicate"):
            self.check(data)

    def test_missing_exclusion(self):
        with self.assertRaisesRegex(ValueError, "original not excluded"):
            self.check(project=self.project.replace('          - "Core/Original.swift"\n', ""))

    def test_unmapped_exclusion(self):
        with self.assertRaisesRegex(ValueError, "unmapped"):
            self.check(project=self.project.replace("    settings:", '          - "Core/Other.swift"\n    settings:'))

    def test_unregistered_source(self):
        (self.root / self.prefix / "Extra.swift").write_text("extra")
        with self.assertRaisesRegex(ValueError, "unregistered"):
            self.check()

    def test_missing_module(self):
        (self.root / self.module).unlink()
        with self.assertRaisesRegex(ValueError, "missing"):
            self.check()

    def test_base_not_protected(self):
        self.config["protected_paths"].remove(self.base)
        with self.assertRaisesRegex(ValueError, "unprotected"):
            self.check()


if __name__ == "__main__":
    unittest.main()
