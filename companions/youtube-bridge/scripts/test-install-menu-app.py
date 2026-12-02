"""Exercise the real macOS filesystem transaction using disposable directories."""

import fcntl
import json
import importlib.util
import os
from pathlib import Path
import shutil
import subprocess
import tempfile
import unittest
from unittest.mock import patch


spec = importlib.util.spec_from_file_location("bridge_app_install", Path(__file__).with_name("install-menu-app.py"))
installer = importlib.util.module_from_spec(spec)
spec.loader.exec_module(installer)


class FakeRuntime(installer.MenuAppInstall):
    def __init__(self, destination, state, applications):
        super().__init__(destination, state, applications)
        self.fail_start = False
        self.crash = False
        self.force_fallback = False
        self.native_path = None
        self.staged_at = None

    def verify_app(self, app, trusted=None):
        return (app / "payload").read_text()

    def start(self, app, executable):
        if self.crash:
            os._exit(85)
        if self.fail_start and executable == "incoming":
            raise RuntimeError("fixture failed to start")

    def stop(self, app, executables):
        pass

    def allocate(self):
        self.staged_at = super().allocate()
        return self.staged_at

    def command(self, *command, check=True):
        if self.force_fallback and command[0] == "/usr/bin/swift":
            raise subprocess.CalledProcessError(1, command)
        result = super().command(*command, check=check)
        if command[0] == "/usr/bin/swift":
            self.native_path = Path(result.stdout.strip())
        return result


class BridgeInstallTests(unittest.TestCase):
    def setUp(self):
        self.temporary = tempfile.TemporaryDirectory()
        self.addCleanup(self.temporary.cleanup)
        self.root = Path(self.temporary.name).resolve()
        system = self.root / "system/Applications"
        personal = self.root / "home/Applications"
        system.mkdir(parents=True)
        personal.mkdir(parents=True)
        self.target = personal / "Agent Flow Bridge.app"
        self.source = self.root / "source.app"
        self.fixture_app(self.source, "incoming")
        self.app = FakeRuntime(self.target, self.root / "state", (system, personal))
        # Fixture executables have no real processes. Only filesystem calls run natively.
        patcher = patch.object(installer, "process_ids", return_value=[])
        patcher.start()
        self.addCleanup(patcher.stop)

    def test_first_install_uses_foundation_and_cleans_up(self):
        self.app.run(self.source)
        self.assertEqual(self.app.staged_at, self.app.native_path)
        self.assert_install("incoming")

    def test_replacement_keeps_bundle_path(self):
        self.fixture_app(self.target, "previous")
        self.app.run(self.source)
        self.assertEqual(self.app.staged_at, self.app.native_path)
        self.assert_install("incoming")

    def test_launch_failure_restores_previous_copy(self):
        self.fixture_app(self.target, "previous")
        self.app.fail_start = True
        with self.assertRaisesRegex(RuntimeError, "fixture failed to start"):
            self.app.run(self.source)
        self.assert_install("previous")

    def test_failed_first_install_leaves_destination_empty(self):
        self.app.fail_start = True
        with self.assertRaisesRegex(RuntimeError, "fixture failed to start"):
            self.app.run(self.source)
        self.assertFalse(self.target.exists())
        self.assertFalse(self.app.staged_at.exists())
        self.assertFalse(self.app.receipt.exists())

    def test_interrupted_swap_reconciles_before_next_install(self):
        self.fixture_app(self.target, "previous")
        self.crash_after_swap()
        self.assertEqual((self.target / "payload").read_text(), "incoming")
        self.app.fail_start = True
        with self.assertRaisesRegex(RuntimeError, "fixture failed to start"):
            self.app.run(self.source)
        self.assert_install("previous")

    def test_foreign_payload_is_preserved_after_interruption(self):
        self.fixture_app(self.target, "previous")
        self.crash_after_swap()
        record = json.loads(self.app.receipt.read_text())
        root = Path(record["root"])
        self.addCleanup(shutil.rmtree, root, True)
        sentinel = root / "foreign.txt"
        sentinel.write_text("keep")
        with self.assertRaisesRegex(RuntimeError, "Unrecognized files"):
            self.app.run(self.source)
        self.assertEqual(sentinel.read_text(), "keep")
        self.assertEqual((self.app.candidate(root) / "payload").read_text(), "previous")
        self.assertEqual((self.target / "payload").read_text(), "incoming")

    def test_active_installer_lock_prevents_another_swap(self):
        self.fixture_app(self.target, "previous")
        self.app.state.mkdir(mode=0o700)
        with (self.app.state / "lock").open("wb") as lock:
            fcntl.flock(lock, fcntl.LOCK_EX | fcntl.LOCK_NB)
            with self.assertRaises(BlockingIOError):
                self.app.run(self.source)
        self.assertEqual((self.target / "payload").read_text(), "previous")

    def test_native_failure_uses_unique_same_volume_fallback(self):
        self.fixture_app(self.target, "previous")
        self.app.force_fallback = True
        self.app.run(self.source)
        first = self.app.staged_at
        self.app.run(self.source)
        self.assertNotEqual(first, self.app.staged_at)
        self.assertIsNone(self.app.native_path)
        self.assert_install("incoming")

    def test_inside_applications_is_rejected(self):
        root = self.target.parent / "foreign"
        root.mkdir(mode=0o700)
        with self.assertRaisesRegex(RuntimeError, "intersects Applications"):
            self.app.verify_root(root)
        self.assertTrue(root.exists())

    def test_wrong_volume_is_rejected(self):
        root = self.root / "foreign"
        root.mkdir(mode=0o700)
        identity = installer.directory_id
        with patch.object(installer, "directory_id",
                          side_effect=lambda p: [-1, 1] if p == root else identity(p)):
            with self.assertRaisesRegex(RuntimeError, "different filesystem"):
                self.app.verify_root(root)
        self.assertTrue(root.exists())

    def fixture_app(self, root, payload):
        root.mkdir()
        (root / "payload").write_text(payload)

    def crash_after_swap(self):
        child = os.fork()
        if child == 0:
            self.app.crash = True
            self.app.run(self.source)
            os._exit(2)
        _, result = os.waitpid(child, 0)
        self.assertEqual(os.waitstatus_to_exitcode(result), 85, self.app.receipt)

    def assert_install(self, payload):
        self.assertEqual((self.target / "payload").read_text(), payload)
        self.assertTrue(self.app.outside_applications(self.app.staged_at))
        self.assertEqual(self.app.staged_at.parent.stat().st_dev, self.target.parent.stat().st_dev)
        self.assertFalse(self.app.staged_at.exists())
        self.assertFalse(self.app.receipt.exists())


if __name__ == "__main__":
    unittest.main()
