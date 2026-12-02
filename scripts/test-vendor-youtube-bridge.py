#!/usr/bin/env python3
"""Keep private checkout state outside the public runtime snapshot."""
import importlib.util
from pathlib import Path
import tempfile
import unittest

spec = importlib.util.spec_from_file_location("vendor", Path(__file__).with_name("vendor-youtube-bridge.py"))
vendor = importlib.util.module_from_spec(spec)
spec.loader.exec_module(vendor)


class BridgeSnapshotTests(unittest.TestCase):
    def fixture(self, root):
        for folder in vendor.COMPONENTS:
            (root / folder).mkdir()
        (root / "scripts").mkdir()
        (root / vendor.EXTRA).write_text("#!/bin/bash\n")
        (root / "extension/background.js").write_text("// public runtime\n")

    def test_only_approved_runtime_roots_are_selected(self):
        with tempfile.TemporaryDirectory() as temp:
            root = Path(temp)
            self.fixture(root)
            for name in (".env", "README.md", "scripts/install.sh", "scripts/build.sh"):
                (root / name).write_text("private local data")
            (root / "Rollbacks").mkdir()
            (root / "Rollbacks/private.json").write_text("private local data")
            self.assertEqual(set(vendor.source_files(root)),
                             {vendor.EXTRA, "extension/background.js"})

    def test_links_and_unapproved_files_are_rejected(self):
        for mode in ("link", "extra"):
            with self.subTest(mode=mode), tempfile.TemporaryDirectory() as temp:
                root = Path(temp)
                self.fixture(root)
                path = root / "extension/unapproved.env"
                if mode == "link":
                    path.symlink_to(root / "scripts/package-extension.sh")
                else:
                    path.write_text("private")
                with self.assertRaises(ValueError):
                    vendor.source_files(root)

    def test_checked_in_snapshot_matches_every_imported_and_public_package_file(self):
        import json
        manifest = json.loads(vendor.MANIFEST.read_text())
        public_names = set(vendor.PUBLIC_PACKAGE_FILES)
        imported = vendor.verify_snapshot(vendor.DESTINATION, manifest["files"])
        self.assertEqual(set(imported), set(manifest["files"]) - public_names)
        self.assertTrue(manifest["sourceIncludesUncommittedChanges"])

    def test_public_package_files_are_verified_and_never_imported(self):
        with tempfile.TemporaryDirectory() as temp:
            root = Path(temp)
            self.fixture(root)
            for name in vendor.PUBLIC_PACKAGE_FILES:
                public_file = root / name
                public_file.parent.mkdir(exist_ok=True)
                public_file.write_text("public package data")
            imported = vendor.snapshot_digests(vendor.source_files(root))
            owned = vendor.snapshot_digests(vendor.public_package_files(root))
            self.assertFalse(set(imported) & set(owned))
            self.assertEqual(vendor.verify_snapshot(root, imported | owned), imported)
            (root / "assets/MenuBarIcon.png").write_text("stale menu data")
            with self.assertRaisesRegex(ValueError, "assets/MenuBarIcon.png"):
                vendor.verify_snapshot(root, imported | owned)

    def test_named_native_envelope_fixtures_are_exported(self):
        with tempfile.TemporaryDirectory() as temp:
            root = Path(temp)
            self.fixture(root)
            for name in sorted(vendor.APPROVED_TEST_FIXTURES):
                with self.subTest(name=name):
                    (root / name).write_text("// Inert public notification decoder fixture\n")
                    self.assertIn(name, vendor.source_files(root))

    def test_arbitrary_swift_tests_still_fail_closed(self):
        with tempfile.TemporaryDirectory() as temp:
            root = Path(temp)
            self.fixture(root)
            (root / "tests/PrivateLocalTests.swift").write_text("// Private fixture\n")
            with self.assertRaises(ValueError):
                vendor.source_files(root)


if __name__ == "__main__":
    unittest.main(verbosity=2)
