#!/usr/bin/env python3
"""Unit tests for base-10 carry-over version bumping."""
import unittest

from bump_version import next_version, parse_version


class BumpVersionTests(unittest.TestCase):
    def test_patch_increments_and_carries_at_10(self):
        self.assertEqual(next_version("1.0.0"), "1.0.1")
        self.assertEqual(next_version("1.0.8"), "1.0.9")
        self.assertEqual(next_version("1.0.9"), "1.1.0")
        self.assertEqual(next_version("1.1.9"), "1.2.0")

    def test_minor_carries_into_major_at_10(self):
        self.assertEqual(next_version("1.9.8"), "1.9.9")
        self.assertEqual(next_version("1.9.9"), "2.0.0")
        self.assertEqual(next_version("9.9.9"), "10.0.0")

    def test_rejects_non_base10_minor_or_patch(self):
        for bad in ("1.0.10", "1.10.0", "1.0", "v1.0.0", "1.0.-1"):
            with self.assertRaises(ValueError, msg=f"Should reject {bad}"):
                parse_version(bad)


if __name__ == "__main__":
    unittest.main()
