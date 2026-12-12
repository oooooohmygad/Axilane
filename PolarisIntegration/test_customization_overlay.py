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
        self.base = "Polaris/Core/Original.swift"
        self.local = "Polaris/Customizations/Projection/Local.swift"
        self.module = "Polaris/Customizations/Dashboard/Relay.swift"
        self.prefix = "Polaris/Customizations/"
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
                       "customization_isolation": {"manifest": "PolarisIntegration/CustomizationOverlay.json"}}
        self.project = '    sources:\n      - path: Polaris\n        excludes:\n          - "Info.plist"\n          - "Core/Original.swift"\n    settings:\n'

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

    def test_directory_and_glob_exclusions(self):
        for path in ("Customizations", "Customizations/**", "**/Customizations/**", "Core"):
            with self.subTest(path=path):
                with self.assertRaisesRegex(ValueError, "unexpected app source exclusion"):
                    self.check(project=self.project.replace("    settings:", f'          - "{path}"\n    settings:'))

    def test_unquoted_exclusion(self):
        with self.assertRaisesRegex(ValueError, "unexpected app source exclusion syntax"):
            self.check(project=self.project.replace("    settings:", "          - Customizations\n    settings:"))

    def test_duplicate_source_root(self):
        with self.assertRaisesRegex(ValueError, "unexpected Polaris app source"):
            self.check(project=self.project.replace("    settings:", "      - path: Polaris/Core/Original.swift\n    settings:"))

    def test_removed_or_renamed_original(self):
        (self.root / self.base).rename(self.root / "Polaris/Core/Renamed.swift")
        with self.assertRaisesRegex(ValueError, "original missing"):
            self.check()

    def test_removed_replacement(self):
        (self.root / self.local).unlink()
        with self.assertRaisesRegex(ValueError, "replacement missing"):
            self.check()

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
