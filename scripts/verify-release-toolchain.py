#!/usr/bin/env python3
"""Reject a different local/hosted compiler before the release test action."""
from pathlib import Path
import re
import subprocess
import sys


def verify(workflow):
    # The workflow owns the pin. Mini's unversioned Xcode.app is fine only
    # when its real version AND build match; its filename proves neither.
    text = Path(workflow).read_text()
    versions = re.findall(r"(?m)^\s+DEVELOPER_DIR:\s*/Applications/Xcode_([\d.]+)\.app/Contents/Developer\s*$", text)
    builds = re.findall(r"(?m)^\s+AGENTFLOW_XCODE_BUILD:\s*['\"]?([A-Za-z0-9]+)['\"]?\s*$", text)
    if len(versions) != 1 or len(builds) != 1:
        raise ValueError("Release workflow needs one explicit Xcode version and build pin")
    result = subprocess.run(["xcodebuild", "-version"], check=True, capture_output=True, text=True)
    actual = re.fullmatch(r"Xcode ([\d.]+)\s+Build version ([A-Za-z0-9]+)\s*", result.stdout)
    if actual is None or actual.groups() != (versions[0], builds[0]):
        raise ValueError(f"Release requires Xcode {versions[0]} ({builds[0]}); selected toolchain: {result.stdout.strip()!r}")
    print(f"Release toolchain verified: Xcode {versions[0]} ({builds[0]})")


if __name__ == "__main__":
    try:
        verify(Path(__file__).resolve().parent.parent / ".github/workflows/release.yml")
    except (ValueError, OSError, subprocess.CalledProcessError) as error:
        print(str(error), file=sys.stderr)
        sys.exit(1)
