#!/usr/bin/env python3
"""Install the published signed Bridge on a Mac with no existing Bridge setup."""
import argparse
import importlib.util
import json
import os
from pathlib import Path
import plistlib
import re
import subprocess
import tempfile
import time
import urllib.request

import release


def setup_paths(home, system_applications=Path("/Applications")):
    return [*(root / name for root in (home / "Applications", system_applications)
              for name in (release.BUNDLE, "YouTube Spotify Media Key.app")),
            home / "Library/LaunchAgents/com.ethan.youtubeSpotifyMediaKey.plist",
            home / "Library/Application Support/Google/Chrome/NativeMessagingHosts/com.ethan.youtube_spotify_media_key.json",
            home / "Library/Application Support/Agent Flow Bridge/app-install/transaction.json",
            home / "Library/Application Support/Agent Flow Bridge/app-install/first-host-migration.json"]


def require_fresh(home, system_applications=Path("/Applications")):
    paths = setup_paths(home, system_applications)
    if any(os.path.lexists(path) for path in paths):
        raise RuntimeError("Bridge is already configured. Use its signed update or repair procedure.")
    for path in paths:
        if home not in path.parents:
            continue
        for parent in path.parents:
            if parent == home:
                break
            if os.path.lexists(parent) and (parent.is_symlink() or not parent.is_dir() or parent.stat().st_uid != os.getuid()):
                raise RuntimeError("A Bridge setup directory is linked or belongs to another owner.")
    for name in ("AgentFlowBridge", "youtube-spotify-media-key-app"):
        result = subprocess.run(["pgrep", "-x", name], capture_output=True)
        if result.returncode != 1:
            raise RuntimeError("A Bridge process is running or could not be checked.")


def download(url, target, maximum):
    with urllib.request.urlopen(url, timeout=60) as response, target.open("xb") as output:
        total = 0
        while data := response.read(65536):
            total += len(data)
            if total > maximum:
                raise RuntimeError("Bridge download exceeds its size limit.")
            output.write(data)


def fetch_published(directory, policy):
    latest_feed = directory / "published-feed.xml"
    download(policy.feed_url, latest_feed, 4 * 1024 * 1024)
    # Authenticate the selection itself before trusting its version or asset URLs.
    subprocess.run(["xcrun", "swift", release.HERE / "verify-signatures.swift",
                    policy.signing_key(), latest_feed], check=True)
    update, _ = release.feed_item(latest_feed.read_bytes())
    if int(update.build) <= 16:
        raise RuntimeError("The feed does not contain an updater-enabled Bridge.")
    base = f"https://github.com/{policy.repository}/releases/download/{update.tag}/"
    for name in (update.archive, policy.feed_name, "release.json", "SHA256SUMS"):
        download(base + name, directory / name, 64 * 1024 * 1024)
    if latest_feed.read_bytes() != (directory / policy.feed_name).read_bytes():
        raise RuntimeError("The published feed and selected release disagree.")
    source = json.loads((directory / "release.json").read_bytes()).get("sourceCommit")
    if not isinstance(source, str) or not re.fullmatch(release.COMMIT_PATTERN, source):
        raise RuntimeError("The Bridge source receipt is invalid.")
    # Reuse the release lane's pinned key, archive checks and native signature checks.
    release.verify_archive(directory, update, policy, source)
    destination = directory / "extracted"
    subprocess.run(["ditto", "-xk", str(directory / update.archive), str(destination)], check=True)
    return destination / release.BUNDLE


def install(home, candidate):
    require_fresh(home)
    scripts = release.ROOT / "companions/youtube-bridge/scripts"
    spec = importlib.util.spec_from_file_location("bridge_first_use_app_install", scripts / "install-menu-app.py")
    module = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(module)

    class FirstUseInstall(module.MenuAppInstall):
        def replace(self, source):
            require_fresh(home)
            super().replace(source)

    app = home / "Applications" / release.BUNDLE
    app.parent.mkdir(exist_ok=True)
    FirstUseInstall(app, home / "Library/Application Support/Agent Flow Bridge/app-install",
                    (Path("/Applications"), home / "Applications")).run(candidate)
    host = app / release.HOST
    manifest = home / "Library/Application Support/Google/Chrome/NativeMessagingHosts/com.ethan.youtube_spotify_media_key.json"
    deadline = time.monotonic() + 5
    while True:
        try:
            registration = json.loads(manifest.read_bytes())
            if (registration.get("name") == "com.ethan.youtube_spotify_media_key"
                    and registration.get("type") == "stdio" and registration.get("path") == str(host)
                    and "chrome-extension://kjcofljkanbdomkahdicnibojcoagmjl/" in registration.get("allowed_origins", [])):
                break
        except (OSError, ValueError):
            pass
        if time.monotonic() >= deadline:
            raise RuntimeError("Bridge was installed, but its native registration is not ready.")
        time.sleep(0.1)
    agent = home / "Library/LaunchAgents/com.ethan.youtubeSpotifyMediaKey.plist"
    agent.parent.mkdir(parents=True, exist_ok=True)
    fd = os.open(agent, os.O_WRONLY | os.O_CREAT | os.O_EXCL | os.O_NOFOLLOW, 0o600)
    with os.fdopen(fd, "wb") as output:
        plistlib.dump({"Label": "com.ethan.youtubeSpotifyMediaKey",
                      "ProgramArguments": ["/usr/bin/open", "-g", str(app)], "RunAtLoad": True}, output)
    subprocess.run(["launchctl", "bootstrap", f"gui/{os.getuid()}", str(agent)], check=True)
    print(f"Installed signed Bridge at {app}")
    print("Open Chrome Video Setup in Bridge to copy and load its Chrome extension.")


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--check", action="store_true")
    args = parser.parse_args()
    home = Path.home()
    require_fresh(home)
    policy = release.read_policy()
    policy.signing_key()
    if args.check:
        print("Signed Bridge first-use checks passed.")
        return
    with tempfile.TemporaryDirectory(prefix="bridge-first-use-") as folder:
        candidate = fetch_published(Path(folder), policy)
        install(home, candidate)


if __name__ == "__main__":
    try:
        main()
    except (OSError, ValueError, RuntimeError, subprocess.CalledProcessError) as error:
        raise SystemExit(f"Bridge installation stopped: {error}") from None
