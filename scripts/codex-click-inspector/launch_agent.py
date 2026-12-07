"""Render the per-user LaunchAgent; installation remains an explicit operation."""
from pathlib import Path
import argparse
import plistlib
import sys

LABEL = "com.ethansk.agentflow.codex-focus-helper"


def configuration(python, source, home, *, codex_focus_enabled=True):
    source, home = Path(source).resolve(), Path(home).resolve()
    logs = home / "Library/Logs/AgentFlow"
    return {
        "Label": LABEL,
        # Keep the configured stable Python symlink, not a Homebrew version that
        # may be removed at the next runtime upgrade.
        "ProgramArguments": [str(Path(python).absolute()), str(source / "inspector.py"), "--background"]
            + ([] if codex_focus_enabled else ["--no-codex-focus"]),
        "WorkingDirectory": str(source),
        "RunAtLoad": True,
        # A deliberate Quit stays stopped. Only abnormal exits are restarted.
        "KeepAlive": {"SuccessfulExit": False},
        "ThrottleInterval": 10,
        "LimitLoadToSessionType": "Aqua",
        "ProcessType": "Interactive",
        "StandardOutPath": str(logs / "codex-focus-helper.log"),
        "StandardErrorPath": str(logs / "codex-focus-helper.err.log"),
    }


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("python", nargs="?", default=sys.executable)
    parser.add_argument("--no-codex-focus", action="store_true")
    options = parser.parse_args()
    sys.stdout.buffer.write(plistlib.dumps(configuration(
        options.python, Path(__file__).parent, Path.home(),
        codex_focus_enabled=not options.no_codex_focus)))
