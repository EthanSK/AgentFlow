#!/usr/bin/env python3
"""Reproduce the approved bridge snapshot without exporting its private repository."""
import argparse
import hashlib
import json
from pathlib import Path
import shutil
import subprocess

ROOT = Path(__file__).resolve().parents[1]
DESTINATION = ROOT / "companions/youtube-bridge"
MANIFEST = DESTINATION / "SOURCE_SNAPSHOT.json"
COMPONENTS = {"extension": {".js", ".json", ".html", ".css", ".png"},
              "shared": {".swift"}, "menu-bar": {".swift"},
              "native-host": {".swift"}, "tests": {".mjs"}}
EXTRA = "scripts/package-extension.sh"
# These packaging and artwork files are owned by the public companion, even when a local build
# uses their generated PNG or ICNS. Never replace them from the private checkout. — GPT-6.2 Sol
PUBLIC_PACKAGE_FILES = (
    "artwork/AppIcon.svg",
    "artwork/MenuBarIcon.svg",
    "assets/AppIcon.icns",
    "assets/MenuBarIcon.png",
    "scripts/build.sh",
    "scripts/build-release-bundle.py",
    "scripts/bridge-app-version.json",
    "scripts/generate-icon.sh",
    "setup/ChromeVideoSetupModel.swift",
    "setup/ChromeVideoSetupWizard.swift",
)
# Only the named inert envelope/relay fixtures are public; arbitrary Swift tests remain private. — GPT-6.1 Sol
APPROVED_TEST_FIXTURES = {"tests/AgenticMousePlaybackToggleContractTests.swift", "tests/HelloChatYouTubeVolumeContractTests.swift", "tests/HelloChatReplyVideoHoldContractTests.swift", "tests/VideoMusicResumeContractTests.swift", "tests/BridgeHostRegistrationTests.swift", "tests/HelloChatTabZoomContractTests.swift", "tests/HelloChatVideoPlaybackContractTests.swift"}


def digest(path):
    return hashlib.sha256(path.read_bytes()).hexdigest()


def source_files(source):
    files = {}
    for folder, extensions in COMPONENTS.items():
        base = source / folder
        if not base.is_dir() or base.is_symlink():
            raise ValueError(f"Missing or linked source folder: {folder}")
        for path in sorted(base.rglob("*")):
            if path.is_symlink():
                raise ValueError(f"Symlinks are not exported: {path.relative_to(source)}")
            if not path.is_file():
                continue
            relative = path.relative_to(source)
            if any(part.startswith(".") for part in relative.parts) or (
                    path.suffix not in extensions and relative.as_posix() not in APPROVED_TEST_FIXTURES):
                raise ValueError(f"Unapproved source file: {relative}")
            files[relative.as_posix()] = path
    extra = source / EXTRA
    if extra.is_symlink() or not extra.is_file():
        raise ValueError(f"Missing or linked source file: {EXTRA}")
    files[EXTRA] = extra
    return files


def public_package_files(destination):
    files = {}
    for name in PUBLIC_PACKAGE_FILES:
        path = destination / name
        if path.parent.is_symlink() or path.is_symlink() or not path.is_file():
            raise ValueError(f"Missing or linked public package file: {name}")
        files[name] = path
    return files


def snapshot_digests(files):
    return {name: digest(path) for name, path in files.items()}


def verify_snapshot(destination, expected):
    imported = snapshot_digests(source_files(destination))
    actual = imported | snapshot_digests(public_package_files(destination))
    if actual != expected:
        differences = sorted(name for name in actual.keys() | expected.keys()
                             if actual.get(name) != expected.get(name))
        raise ValueError(f"Public snapshot differs: {', '.join(differences)}")
    return imported


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--source-dir", type=Path, help="Approved local source checkout; never published")
    parser.add_argument("--check", action="store_true", help="Verify the public snapshot without changing files")
    args = parser.parse_args()
    if args.check:
        manifest = json.loads(MANIFEST.read_text())
        imported = verify_snapshot(DESTINATION, manifest["files"])
        if args.source_dir and snapshot_digests(source_files(args.source_dir.resolve())) != imported:
            raise ValueError("Approved source differs from the public snapshot")
        print(f"Verified {len(manifest['files'])} bridge source files")
        return
    if not args.source_dir:
        parser.error("--source-dir is required for an approved export")
    source = args.source_dir.resolve()
    if source == DESTINATION or DESTINATION in source.parents:
        raise ValueError("Source must be independent of the public snapshot")
    files = source_files(source)
    package_files = public_package_files(DESTINATION)
    previous = json.loads(MANIFEST.read_text()) if MANIFEST.is_file() else {}
    # Only these component files are exported. No Git history, settings, credentials,
    # logs, Rollbacks, local build scripts, or installed artifacts enter this snapshot.
    revision = subprocess.check_output(["git", "-C", str(source), "rev-parse", "HEAD"], text=True).strip()
    manifest = {"schema": 1, "component": "Agent Flow video bridge",
                "sourceBaseCommit": revision,
                "sourceIncludesUncommittedChanges": bool(subprocess.check_output(
                    ["git", "-C", str(source), "status", "--porcelain"], text=True).strip()),
                "files": snapshot_digests(files | package_files)}
    if "approvedDeltas" in previous:
        manifest["approvedDeltas"] = previous["approvedDeltas"]
    for name, path in files.items():
        target = DESTINATION / name
        if target.is_symlink():
            raise ValueError(f"Refusing linked destination: {name}")
        target.parent.mkdir(parents=True, exist_ok=True)
        shutil.copy2(path, target)
    MANIFEST.write_text(json.dumps(manifest, indent=2, sort_keys=True) + "\n")
    print(f"Exported {len(files)} approved bridge source files; private repository unchanged")


if __name__ == "__main__":
    main()
