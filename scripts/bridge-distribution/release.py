#!/usr/bin/env python3
"""Validate the independent Bridge bundle and its immutable update assets."""

import argparse
import base64
import binascii
from dataclasses import dataclass
import hashlib
import json
from pathlib import Path, PurePosixPath
import plistlib
import re
import shutil
import stat
import subprocess
import tempfile
from typing import Optional
from xml.etree import ElementTree
import zipfile


HERE = Path(__file__).resolve().parent
ROOT = HERE.parents[1]
VERSION_FILE = ROOT / "companions/youtube-bridge/scripts/bridge-app-version.json"
BRIDGE_LICENSE = ROOT / "companions/youtube-bridge/LICENSE"
BUNDLE = "Agent Flow Bridge.app"
BUNDLE_ID = "com.ethan.youtubeSpotifyMediaKey"
HOST = Path("Contents/Helpers/AgentFlowBridgeHost")
MENU = Path("Contents/MacOS/AgentFlowBridge")
FRAMEWORK = Path("Contents/Frameworks/Sparkle.framework")
MINIMUM_MACOS = "13.0"
TEAM = "T34G959ZG8"
ARCHITECTURES = ["arm64", "x86_64"]
SPARKLE = "{http://www.andymatuschak.org/xml-namespaces/sparkle}"
VERSION_PATTERN = r"[0-9]+\.[0-9]+\.[0-9]+"
BUILD_PATTERN = r"[1-9][0-9]*"
COMMIT_PATTERN = r"[0-9a-f]{40}"
SHA_PATTERN = r"[0-9a-f]{64}"


def require(condition, message):
    if not condition:
        raise ValueError(message)


def checked_b64(value, byte_count):
    try:
        raw = base64.b64decode(value, validate=True) if isinstance(value, str) else b""
    except (ValueError, binascii.Error):
        raw = b""
    return len(raw) == byte_count and base64.b64encode(raw).decode("ascii") == value


@dataclass(frozen=True)
class Policy:
    repository: str
    feed_branch: str
    feed_name: str
    sparkle_version: str
    sparkle_archive_sha256: str
    sparkle_license_sha256: str
    public_key: Optional[str]

    @property
    def feed_url(self):
        return f"https://raw.githubusercontent.com/{self.repository}/{self.feed_branch}/{self.feed_name}"

    def signing_key(self):
        require(checked_b64(self.public_key, 32),
                "Bridge updater public key has not been pinned in policy.json.")
        return self.public_key


def read_policy(path=HERE / "policy.json"):
    data = json.loads(path.read_text())
    require(data["repository"] == "EthanSK/AgentFlow", "Unexpected Bridge repository.")
    require(data["feedBranch"] == "bridge-appcast" and data["feedName"] == "bridge-appcast.xml",
            "Unexpected Bridge feed location.")
    require(re.fullmatch(VERSION_PATTERN, data["sparkleVersion"])
            and re.fullmatch(SHA_PATTERN, data["sparkleArchiveSHA256"])
            and re.fullmatch(SHA_PATTERN, data["sparkleLicenseSHA256"]), "Invalid Sparkle pin.")
    return Policy(data["repository"], data["feedBranch"], data["feedName"], data["sparkleVersion"],
                  data["sparkleArchiveSHA256"], data["sparkleLicenseSHA256"], data["sparklePublicKey"])


@dataclass(frozen=True)
class Update:
    version: str
    build: str

    def __post_init__(self):
        require(isinstance(self.version, str) and re.fullmatch(VERSION_PATTERN, self.version),
                "Invalid Bridge version.")
        require(isinstance(self.build, str) and re.fullmatch(BUILD_PATTERN, self.build),
                "Invalid Bridge build.")

    @property
    def tag(self):
        return f"bridge-v{self.version}-build.{self.build}"

    @property
    def archive(self):
        return f"AgentFlowBridge-v{self.version}-build.{self.build}-mac-universal.zip"

    def download_url(self, policy):
        return f"https://github.com/{policy.repository}/releases/download/{self.tag}/{self.archive}"


def read_update():
    data = json.loads(VERSION_FILE.read_text())
    return Update(data["version"], data["build"])


def sha256(path):
    # The signed first-use installer also runs on macOS's Python 3.9.
    digest = hashlib.sha256()
    with path.open("rb") as file:
        while chunk := file.read(1024 * 1024):
            digest.update(chunk)
    return digest.hexdigest()


def capture(*args):
    return subprocess.check_output(args, text=True, stderr=subprocess.STDOUT).strip()


def code_info(path):
    return dict(row.split("=", 1) for row in capture("codesign", "-dv", "--verbose=4", path).splitlines()
                if "=" in row and not row.startswith("Authority="))


def verify_code(path):
    subprocess.run(["codesign", "--verify", "--strict", str(path)], check=True)
    result = capture("codesign", "-dv", "--verbose=4", path)
    require(f"TeamIdentifier={TEAM}" in result.splitlines()
            and any(row.startswith("Authority=Developer ID Application: ") for row in result.splitlines())
            and re.search(r"^CodeDirectory.*flags=.*runtime", result, re.MULTILINE)
            and re.search(r"^Timestamp=", result, re.MULTILINE), f"Invalid public signature: {path.name}")


def metadata(app):
    return plistlib.loads((app / "Contents/Info.plist").read_bytes())


def expected_metadata(update):
    return {"CFBundleIdentifier": BUNDLE_ID, "CFBundleExecutable": MENU.name,
            "CFBundleName": "Agent Flow Bridge", "CFBundleShortVersionString": update.version,
            "CFBundleVersion": update.build, "LSMinimumSystemVersion": MINIMUM_MACOS}


def updater_metadata(policy):
    return {"SUFeedURL": policy.feed_url, "SUPublicEDKey": policy.signing_key(),
            "SURequireSignedFeed": True, "SUVerifyUpdateBeforeExtraction": True,
            "SUEnableAutomaticChecks": True, "SUAllowsAutomaticUpdates": True,
            "SUAutomaticallyUpdate": False}


def verify_metadata(app, update, policy=None):
    data = metadata(app)
    expected = expected_metadata(update)
    if policy is not None:
        expected.update(updater_metadata(policy))
    for name, value in expected.items():
        observed = data.get(name)
        require(type(observed) is type(value) and observed == value, f"Wrong Bridge plist value: {name}")
    require(data.get("LSUIElement") is True, "Bridge must remain a menu-bar application.")
    require(isinstance(data.get("NSAppleEventsUsageDescription"), str)
            and data["NSAppleEventsUsageDescription"].strip(), "Bridge Spotify permission description is missing.")


def verify_layout(app):
    require(app.name == BUNDLE and app.is_dir() and not app.is_symlink(), "Expected a Bridge app bundle.")
    require(not any(path.name.endswith(".xctest") or "XCTest" in path.name
                    for path in app.joinpath("Contents").rglob("*")), "Test code cannot ship in Bridge.")
    binaries = [app / MENU, app / HOST, app / FRAMEWORK / "Versions/Current/Sparkle"]
    require(not (app / HOST).is_symlink() and (app / HOST).resolve() == app.resolve() / HOST,
            "The Chrome native host must be a real bundled executable.")
    for binary in binaries:
        require(binary.is_file() and set(capture("lipo", "-archs", binary).split()) == set(ARCHITECTURES),
                f"Bridge binary is missing or not universal: {binary.name}")
    require("@rpath/Sparkle.framework/" in capture("otool", "-L", app / MENU)
            and "@executable_path/../Frameworks" in capture("otool", "-l", app / MENU),
            "Bridge must load Sparkle from its own bundle.")
    # Chrome installs from a stable user directory. The bundle supplies the
    # source for the setup wizard, never the browser's mutable profile path.
    extension = app / "Contents/Resources/ChromeExtension"
    manifest = json.loads((extension / "manifest.json").read_text())
    require(manifest["manifest_version"] == 3 and isinstance(manifest["version"], str)
            and re.fullmatch(VERSION_PATTERN, manifest["version"])
            and (extension / "background.js").is_file()
            and (extension / "content-script.js").is_file(),
            "Bridge must include the unpacked extension source for opt-in setup.")


def prepare(app, update, policy, sparkle_license):
    verify_metadata(app, update)
    verify_layout(app)
    data = metadata(app)
    data.update(updater_metadata(policy))
    require(sha256(sparkle_license) == policy.sparkle_license_sha256, "Unexpected Sparkle license text.")
    shutil.copyfile(BRIDGE_LICENSE, app / "Contents/Resources/COPYING")
    shutil.copyfile(sparkle_license, app / "Contents/Resources/Sparkle-LICENSE")
    (app / "Contents/Info.plist").write_bytes(plistlib.dumps(data))


def verify_signed_bundle(app, update, policy):
    verify_metadata(app, update, policy)
    verify_layout(app)
    require(sha256(app / "Contents/Resources/COPYING") == sha256(BRIDGE_LICENSE)
            and sha256(app / "Contents/Resources/Sparkle-LICENSE") == policy.sparkle_license_sha256,
            "The public bundle is missing its original license texts.")
    subprocess.run(["codesign", "--verify", "--deep", "--strict", str(app)], check=True)
    for rel in (MENU, HOST, FRAMEWORK, FRAMEWORK / "Versions/Current/Autoupdate"):
        verify_code(app / rel)
    verify_code(app)
    entitlements = subprocess.check_output(
        ["codesign", "-d", "--entitlements", ":-", str(app)], stderr=subprocess.DEVNULL
    )
    require(plistlib.loads(entitlements) == {"com.apple.security.automation.apple-events": True},
            "Bridge must keep its Spotify Apple Events entitlement without unrelated grants.")
    subprocess.run(["xcrun", "stapler", "validate", str(app)], check=True)
    subprocess.run(["spctl", "--assess", "--type", "execute", "--verbose", str(app)], check=True)
    return code_info(app)["CDHash"]


def feed_item(feed):
    require(len(feed) <= 256 * 1024 and b"<!DOCTYPE" not in feed, "Invalid or oversized Bridge appcast.")
    root = ElementTree.fromstring(feed)
    items = root.findall("./channel/item")
    require(root.tag == "rss" and len(items) == 1, "Bridge feed must describe one update.")
    item = items[0]
    update = Update(item.findtext(SPARKLE + "shortVersionString"), item.findtext(SPARKLE + "version"))
    return update, item


def inspect_feed(feed, update, policy, size):
    observed, item = feed_item(feed)
    require(observed == update, "Appcast version does not match the packaged Bridge.")
    minimum = item.findtext(SPARKLE + "minimumSystemVersion")
    require(minimum in (MINIMUM_MACOS, MINIMUM_MACOS + ".0"), "Wrong Bridge appcast macOS floor.")
    enclosures = item.findall("enclosure")
    require(len(enclosures) == 1, "Expected one downloadable Bridge archive.")
    enclosure = enclosures[0]
    signature = enclosure.get(SPARKLE + "edSignature")
    require(enclosure.get("url") == update.download_url(policy)
            and enclosure.get("length") == str(size) and checked_b64(signature, 64),
            "Bridge appcast does not bind the exact, signed archive.")
    return signature


def write_receipt(directory, update, policy, commit, cdhash):
    require(re.fullmatch(COMMIT_PATTERN, commit), "Invalid Bridge source commit.")
    require(re.fullmatch(COMMIT_PATTERN, cdhash), "Invalid Bridge CDHash.")
    archive = directory / update.archive
    feed = directory / policy.feed_name
    inspect_feed(feed.read_bytes(), update, policy, archive.stat().st_size)
    receipt = {"version": update.version, "build": update.build, "sourceCommit": commit,
               "tag": update.tag, "archive": archive.name, "sha256": sha256(archive),
               "cdhash": cdhash, "developerIdTeam": TEAM, "architectures": ARCHITECTURES,
               "notarized": True, "sparklePublicKey": policy.signing_key()}
    manifest = directory / "release.json"
    manifest.write_text(json.dumps(receipt, indent=2) + "\n")
    (directory / "SHA256SUMS").write_text(
        "".join(f"{sha256(path)}  {path.name}\n" for path in (archive, feed, manifest))
    )


def verify_assets(directory, update, policy, source):
    manifest = directory / "release.json"
    info = json.loads(manifest.read_text())
    for key, value in {"sourceCommit": source, "tag": update.tag, "version": update.version,
                       "build": update.build, "archive": update.archive, "developerIdTeam": TEAM,
                       "architectures": ARCHITECTURES, "sparklePublicKey": policy.signing_key()}.items():
        require(info[key] == value, f"Bridge receipt disagrees on {key}.")
    require(info["notarized"] is True and re.fullmatch(COMMIT_PATTERN, info["cdhash"]),
            "Missing Bridge notarization receipt.")
    archive = directory / update.archive
    feed = directory / policy.feed_name
    require(info["sha256"] == sha256(archive), "Bridge archive checksum mismatch.")
    checksums = "".join(f"{sha256(path)}  {path.name}\n" for path in (archive, feed, manifest))
    require((directory / "SHA256SUMS").read_text() == checksums, "Bridge asset checksums differ.")
    signature = inspect_feed(feed.read_bytes(), update, policy, archive.stat().st_size)
    return info, signature


def verify_archive_paths(archive):
    with zipfile.ZipFile(archive) as package:
        seen = set()
        for entry in package.infolist():
            raw = entry.filename.rstrip("/")
            path = PurePosixPath(raw)
            require(raw and path.parts[0] == BUNDLE and ".." not in path.parts
                    and raw == path.as_posix() and raw not in seen, "Unsafe Bridge archive path.")
            seen.add(raw)
            if stat.S_ISLNK(entry.external_attr >> 16):
                destination = package.read(entry).decode("utf-8")
                resolved = PurePosixPath(path.parent, destination)
                require(not resolved.is_absolute() and resolved.parts[0] == BUNDLE
                        and ".." not in resolved.parts, "Unsafe Bridge framework link.")


def verify_archive(directory, update, policy, source):
    info, signature = verify_assets(directory, update, policy, source)
    archive = directory / update.archive
    # Validate archive and signed feed before giving an archive to ditto.
    subprocess.run(["xcrun", "swift", HERE / "verify-signatures.swift",
                    policy.signing_key(), signature, archive, directory / policy.feed_name], check=True)
    verify_archive_paths(archive)
    with tempfile.TemporaryDirectory(prefix="bridge-verify-", dir=directory) as path:
        subprocess.run(["ditto", "-xk", str(archive), path], check=True)
        cdhash = verify_signed_bundle(Path(path) / BUNDLE, update, policy)
    require(cdhash == info["cdhash"], "Downloaded Bridge CDHash differs from its receipt.")


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("action", choices=["plan", "prepare", "verify-bundle", "receipt", "verify-archive"])
    parser.add_argument("--expected-build", required=True)
    parser.add_argument("--path", type=Path)
    parser.add_argument("--source")
    parser.add_argument("--cdhash")
    parser.add_argument("--sparkle-license", type=Path)
    args = parser.parse_args()
    update, policy = read_update(), read_policy()
    require(update.build == args.expected_build and int(update.build) > 16,
            "Use the exact new Bridge build from the selected source.")
    if args.action == "plan":
        values = {"BRIDGE_TAG": update.tag, "BRIDGE_ARCHIVE": update.archive, "BRIDGE_BUILD": update.build,
                  "BRIDGE_SPARKLE_VERSION": policy.sparkle_version,
                  "BRIDGE_SPARKLE_SHA256": policy.sparkle_archive_sha256,
                  "BRIDGE_SPARKLE_PUBLIC_KEY": policy.signing_key()}
        for key, value in values.items():
            print(f"{key}={value}")
    elif args.action == "prepare":
        require(args.sparkle_license is not None, "Provide the pinned Sparkle SDK license.")
        prepare(args.path, update, policy, args.sparkle_license)
    elif args.action == "verify-bundle":
        print(verify_signed_bundle(args.path, update, policy))
    elif args.action == "receipt":
        write_receipt(args.path, update, policy, args.source, args.cdhash)
    else:
        verify_archive(args.path, update, policy, args.source)


if __name__ == "__main__":
    main()
