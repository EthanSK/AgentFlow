#!/usr/bin/env python3
"""Test first-use filesystem behavior with an inert build worker."""
import json
import os
from pathlib import Path
import subprocess
import tempfile
import time
import unittest


WORKER = """#!/bin/bash
set -euo pipefail
[[ "$1" == "--build-staged-app" ]]
candidate="$2"
mkdir "$candidate"
echo fixture > "$candidate/contents"
printf '%s' "$candidate" > "$FIXTURE_WORKER_OUTPUT"
case "$FIXTURE_ACTION" in
  fail) exit 7 ;;
  foreign) echo foreign > "$(dirname "$(dirname "$candidate")")/foreign" ;;
  symlink) mv "$candidate" "$FIXTURE_WITNESS"; ln -s "$FIXTURE_WITNESS" "$candidate" ;;
  competitor) mkdir "$FIXTURE_DESTINATION"; echo existing > "$FIXTURE_DESTINATION/owned" ;;
  hold) read -r _ < "$FIXTURE_FIFO" ;;
  child-survives) (read -r _ < "$FIXTURE_FIFO") >/dev/null 2>&1 & exit 7 ;;
  kill-after-rename)
    mv "$candidate" "$FIXTURE_DESTINATION"
    kill -KILL "$PPID"
    ;;
esac
"""


@unittest.skipUnless(os.uname().sysname == "Darwin", "Requires the macOS replacement-directory API")
class FirstInstallStagingTests(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        cls.tool_dir = tempfile.TemporaryDirectory()
        cls.addClassCleanup(cls.tool_dir.cleanup)
        cls.tool = Path(cls.tool_dir.name) / "installer"
        script = Path(__file__).with_name("install-first-use-staging.swift")
        subprocess.run(["swiftc", "-D", "AGENT_FLOW_STAGING_FIXTURE", str(script), "-o", str(cls.tool)],
                       check=True, timeout=25)

    def setUp(self):
        temp = tempfile.TemporaryDirectory(prefix="first install fixture ")
        self.addCleanup(temp.cleanup)
        self.base = Path(temp.name)
        self.home = self.base / "Home"
        self.apps = self.home / "Applications"
        self.apps.mkdir(parents=True)
        self.destination = self.apps / "Fixture.app"
        self.journal = self.home / "Library/Caches/com.ethansk.agentflow.first-install/transaction.json"
        self.worker = self.base / "worker.bash"
        self.worker.write_text(WORKER)
        self.witness = self.base / "worker-output"
        self.fifo = self.base / "finish-worker"
        self.fallback = self.base / "Fallback"
        self.fallback.mkdir()

    def command(self, verb="build"):
        return [str(self.tool), verb, str(self.home), str(self.destination), str(self.worker)]

    def env(self, action="success", **extras):
        return dict(os.environ, TMPDIR=str(self.fallback), FIXTURE_ACTION=action,
                    FIXTURE_WORKER_OUTPUT=str(self.witness), FIXTURE_WITNESS=str(self.base / "foreign-app"),
                    FIXTURE_FIFO=str(self.fifo), FIXTURE_DESTINATION=str(self.destination), **extras)

    def run_install(self, action="success", verb="build", **extras):
        return subprocess.run(self.command(verb), env=self.env(action, **extras), text=True,
                              capture_output=True, timeout=10)

    def wait_for_stage(self):
        deadline = time.monotonic() + 6
        while not self.witness.exists():
            if time.monotonic() > deadline:
                self.fail("Inert worker did not reach the staging step")
            time.sleep(0.02)
        return self.stage

    @property
    def stage(self):
        return Path(self.witness.read_text()).parents[1]

    def test_native_success_is_same_volume_outside_applications(self):
        result = self.run_install()
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertEqual((self.destination / "contents").read_text().strip(), "fixture")
        self.assertFalse(self.stage.is_relative_to(self.apps.resolve()))
        self.assertFalse(self.stage.is_relative_to(Path("/Applications").resolve()))
        self.assertEqual(self.stage.parent.stat().st_dev, self.apps.stat().st_dev)
        self.assertFalse(self.stage.is_relative_to(self.fallback.resolve()))
        self.assertFalse(self.stage.exists())
        self.assertFalse(self.journal.exists())

    def test_native_failure_uses_unique_same_volume_fallback(self):
        old_stages = []
        for _ in range(2):
            result = self.run_install("fail", AGENT_FLOW_FIXTURE_NATIVE_FAILURE="1")
            self.assertIn("The staging worker did not complete.", result.stderr)
            self.assertTrue(self.stage.name.startswith("agent-flow-install."))
            self.assertFalse(self.stage.is_relative_to(self.apps.resolve()))
            self.assertEqual(self.stage.parent.stat().st_dev, self.apps.stat().st_dev)
            old_stages.append(self.stage)
        self.assertNotEqual(*old_stages)
        self.assertTrue(all(not path.exists() for path in old_stages))
        self.assertFalse(self.destination.exists())
        self.assertFalse(self.journal.exists())

    def test_unsuitable_native_directory_inside_applications_is_not_used(self):
        foreign = self.apps / "foreign"
        foreign.mkdir(mode=0o700)
        (foreign / "keep").write_text("outside installer ownership")
        result = self.run_install(AGENT_FLOW_FIXTURE_NATIVE_DIRECTORY=str(foreign))
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertFalse(self.stage.is_relative_to(self.apps.resolve()))
        self.assertEqual((foreign / "keep").read_text(), "outside installer ownership")

    def test_preexisting_destination_is_not_owned_or_replaced(self):
        self.destination.mkdir()
        (self.destination / "owned").write_text("user app")
        result = self.run_install()
        self.assertNotEqual(result.returncode, 0)
        self.assertEqual((self.destination / "owned").read_text(), "user app")
        self.assertFalse(self.witness.exists())

    def test_destination_created_during_build_is_preserved(self):
        result = self.run_install("competitor")
        self.assertIn("Could not publish the first Agent Flow install", result.stderr)
        self.assertEqual((self.destination / "owned").read_text().strip(), "existing")
        self.assertFalse(self.stage.exists())
        self.assertFalse(self.journal.exists())

    def test_last_worker_exit_releases_interrupted_transaction(self):
        os.mkfifo(self.fifo)
        worker = subprocess.Popen(self.command(), env=self.env("hold"),
                                  stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
        self.addCleanup(worker.wait, timeout=3)
        self.addCleanup(lambda: worker.kill() if worker.poll() is None else None)
        stage = self.wait_for_stage()
        worker.kill()
        worker.wait(timeout=3)
        fd = os.open(self.fifo, os.O_RDWR)
        try:
            waiting = self.run_install(verb="reconcile")
            self.assertIn("worker is active", waiting.stderr)
            self.assertTrue(stage.exists())
            self.assertTrue(self.journal.exists())
            os.write(fd, b"finish\n")
            deadline = time.monotonic() + 5
            while True:
                result = self.run_install(verb="reconcile")
                if result.returncode == 0 or time.monotonic() > deadline:
                    break
                time.sleep(0.02)
            self.assertEqual(result.returncode, 0, result.stderr)
            self.assertFalse(stage.exists())
            self.assertFalse(self.journal.exists())
            self.assertFalse(self.destination.exists())
            self.assertEqual(self.run_install().returncode, 0)
        finally:
            # Release even if a lock assertion fails, so a diagnostic never leaves a worker behind.
            os.write(fd, b"finish\n")
            os.close(fd)

    def test_interruption_after_publish_leaves_installed_app_in_place(self):
        result = self.run_install("kill-after-rename")
        stage = self.stage
        self.assertLess(result.returncode, 0)
        self.assertTrue(self.journal.exists())
        self.assertTrue((self.destination / "contents").exists())
        reconciled = self.run_install(verb="reconcile")
        self.assertEqual(reconciled.returncode, 0, reconciled.stderr)
        self.assertFalse(self.journal.exists())
        self.assertFalse(stage.exists())
        self.assertTrue((self.destination / "contents").exists())

    def test_worker_failure_keeps_payload_while_a_build_child_survives(self):
        os.mkfifo(self.fifo)
        fd = os.open(self.fifo, os.O_RDWR)
        try:
            result = self.run_install("child-survives")
            self.assertIn("Staging preserved for recovery", result.stderr)
            self.assertTrue(self.stage.exists())
            self.assertTrue(self.journal.exists())
            self.assertFalse(self.destination.exists())
            os.write(fd, b"finish\n")
            deadline = time.monotonic() + 5
            while True:
                result = self.run_install(verb="reconcile")
                if result.returncode == 0 or time.monotonic() > deadline:
                    break
                time.sleep(0.02)
            self.assertEqual(result.returncode, 0, result.stderr)
            self.assertFalse(self.stage.exists())
            self.assertFalse(self.journal.exists())
        finally:
            os.write(fd, b"finish\n")
            os.close(fd)

    def test_foreign_file_is_preserved_and_blocks_reentry(self):
        result = self.run_install("foreign")
        self.assertIn("Unrecognized files", result.stderr)
        self.assertFalse(self.destination.exists())
        self.assertEqual((self.stage / "foreign").read_text().strip(), "foreign")
        stage = self.stage
        self.addCleanup((stage / "foreign").unlink, missing_ok=True)
        result = self.run_install(verb="reconcile")
        self.assertIn("Unrecognized files", result.stderr)
        self.assertEqual(Path(json.loads(self.journal.read_text())["root"]), stage)
        (stage / "foreign").unlink()
        self.assertEqual(self.run_install(verb="reconcile").returncode, 0)
        self.assertFalse(stage.exists())

    def test_foreign_bundle_symlink_and_its_target_are_preserved(self):
        result = self.run_install("symlink")
        self.assertIn("Unrecognized files", result.stderr)
        candidate = Path(self.witness.read_text())
        self.assertTrue(candidate.is_symlink())
        self.assertTrue((self.base / "foreign-app/contents").is_file())
        candidate.unlink()
        self.assertEqual(self.run_install(verb="reconcile").returncode, 0)
        self.assertTrue((self.base / "foreign-app/contents").is_file())


if __name__ == "__main__":
    unittest.main()
