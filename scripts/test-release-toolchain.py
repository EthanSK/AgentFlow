#!/usr/bin/env python3
"""Exercise the real release guard against mismatched compiler replies."""
from pathlib import Path
import runpy
import subprocess
import tempfile
import unittest
from unittest.mock import patch

verify = runpy.run_path(str(Path(__file__).with_name("verify-release-toolchain.py")))["verify"]
PIN = "env:\n  DEVELOPER_DIR: /Applications/Xcode_26.4.1.app/Contents/Developer\n  AGENTFLOW_XCODE_BUILD: 17E202\n"


class ReleaseToolchainTests(unittest.TestCase):
    def invoke(self, reply, pin=PIN):
        with tempfile.TemporaryDirectory() as directory:
            workflow = Path(directory) / "release.yml"
            workflow.write_text(pin)
            with patch("subprocess.run", return_value=subprocess.CompletedProcess([], 0, reply, "")):
                verify(workflow)

    def test_real_version_and_build_match_despite_unversioned_local_app_path(self):
        self.invoke("Xcode 26.4.1\nBuild version 17E202\n")

    def test_newer_local_compiler_cannot_qualify_older_hosted_pin(self):
        with self.assertRaises(ValueError):
            self.invoke("Xcode 26.4.1\nBuild version 17E202\n", PIN.replace("26.4.1", "26.3").replace("17E202", "17C529"))

    def test_same_version_with_other_build_is_rejected(self):
        with self.assertRaises(ValueError):
            self.invoke("Xcode 26.4.1\nBuild version 17E999\n")

    def test_missing_or_ambiguous_pin_is_rejected(self):
        for pin in ["env:\n", PIN + "  AGENTFLOW_XCODE_BUILD: 17E203\n"]:
            with self.subTest(pin=pin), self.assertRaises(ValueError):
                self.invoke("Xcode 26.4.1\nBuild version 17E202\n", pin)

    def test_unreadable_compiler_is_rejected(self):
        with self.assertRaises(ValueError):
            self.invoke("not a compiler version")


if __name__ == "__main__":
    unittest.main()
