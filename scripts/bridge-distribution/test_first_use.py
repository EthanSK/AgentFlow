import importlib.util
import json
import subprocess
from pathlib import Path
from types import SimpleNamespace
import tempfile
import unittest
from unittest.mock import patch

import release

spec = importlib.util.spec_from_file_location("bridge_first_use", Path(__file__).with_name("install-first-use.py"))
first_use = importlib.util.module_from_spec(spec)
spec.loader.exec_module(first_use)


class FirstUseTests(unittest.TestCase):
    def test_fresh_target_and_every_existing_component(self):
        with tempfile.TemporaryDirectory() as directory, patch.object(first_use.subprocess, "run", return_value=SimpleNamespace(returncode=1)):
            root = Path(directory)
            home, system = root / "home", root / "system"
            home.mkdir(); system.mkdir()
            first_use.require_fresh(home, system)
            for path in first_use.setup_paths(home, system):
                with self.subTest(component=path.name):
                    path.parent.mkdir(parents=True, exist_ok=True)
                    path.write_text("existing")
                    with self.assertRaisesRegex(RuntimeError, "already configured"):
                        first_use.require_fresh(home, system)
                    self.assertEqual(path.read_text(), "existing")
                    path.unlink()

    def test_linked_parent_is_preserved(self):
        with tempfile.TemporaryDirectory() as directory, patch.object(first_use.subprocess, "run", return_value=SimpleNamespace(returncode=1)):
            root = Path(directory); home = root / "home"; home.mkdir()
            outside = root / "outside"; outside.mkdir()
            (home / "Library").symlink_to(outside)
            with self.assertRaisesRegex(RuntimeError, "linked"):
                first_use.require_fresh(home, root / "system")
            self.assertEqual(list(outside.iterdir()), [])

    def test_running_or_unknown_process_refuses_installation(self):
        with tempfile.TemporaryDirectory() as directory:
            root = Path(directory)
            for status in (0, 2):
                with self.subTest(status=status), patch.object(first_use.subprocess, "run", return_value=SimpleNamespace(returncode=status)):
                    with self.assertRaisesRegex(RuntimeError, "process"):
                        first_use.require_fresh(root / "home", root / "system")

    def test_download_uses_published_feed_instead_of_unreleased_source_version(self):
        update = release.Update("0.3.0", "17")
        policy = release.read_policy()
        with tempfile.TemporaryDirectory() as directory:
            root = Path(directory)
            def download(url, target, maximum):
                target.write_text(json.dumps({"sourceCommit": "a" * 40}) if target.name == "release.json" else "same signed feed")
            with patch.object(first_use, "download", side_effect=download), \
                 patch.object(release, "feed_item", return_value=(update, None)), \
                 patch.object(release, "read_update", side_effect=AssertionError("must not use an unreleased local version")), \
                 patch.object(release, "verify_archive") as verify, \
                 patch.object(first_use.subprocess, "run"):
                app = first_use.fetch_published(root, policy)
            self.assertEqual(app, root / "extracted" / release.BUNDLE)
            verify.assert_called_once_with(root, update, policy, "a" * 40)

    def test_feed_mismatch_stops_before_archive_execution(self):
        update = release.Update("0.3.0", "17")
        with tempfile.TemporaryDirectory() as directory:
            root = Path(directory)
            def download(url, target, maximum):
                target.write_text(target.name)
            with patch.object(first_use, "download", side_effect=download), \
                 patch.object(release, "feed_item", return_value=(update, None)), \
                 patch.object(release, "verify_archive") as verify, \
                 patch.object(first_use.subprocess, "run"):
                with self.assertRaisesRegex(RuntimeError, "disagree"):
                    first_use.fetch_published(root, release.read_policy())
            verify.assert_not_called()

    def test_unsigned_feed_stops_before_parsing_or_asset_download(self):
        with tempfile.TemporaryDirectory() as directory:
            policy = release.read_policy()
            with patch.object(first_use, "download") as download, \
                 patch.object(first_use.subprocess, "run", side_effect=subprocess.CalledProcessError(1, "verify-signatures")), \
                 patch.object(release, "feed_item") as parse, \
                 patch.object(release, "verify_archive") as verify:
                with self.assertRaises(subprocess.CalledProcessError):
                    first_use.fetch_published(Path(directory), policy)
            download.assert_called_once_with(policy.feed_url, Path(directory) / "published-feed.xml", 4 * 1024 * 1024)
            parse.assert_not_called()
            verify.assert_not_called()


if __name__ == "__main__":
    unittest.main()
