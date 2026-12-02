#!/usr/bin/env python3
"""Publish a versioned Bridge artifact, then advance its own signed feed."""

import argparse
import base64
import json
import os
from pathlib import Path
import re
import subprocess
import tempfile

from release import (
    COMMIT_PATTERN, HERE, ROOT, SPARKLE, feed_item, read_policy, read_update, require,
    sha256, verify_archive,
)


def verify_public_feed(policy, head, feed):
    # Use a cache key for this exact head while verifying the branch URL that
    # Sparkle will actually request. The request carries no GitHub credentials.
    downloaded = subprocess.check_output([
        "curl", "--fail", "--silent", "--show-error", "--retry", "3", "--max-time", "45",
        "--max-filesize", str(256 * 1024), f"{policy.feed_url}?head={head}",
    ])
    require(downloaded == feed, "The public Bridge update URL returned different feed bytes.")


def api(policy, path, *, method="GET", payload=None):
    args = ["gh", "api", "--method", method, f"repos/{policy.repository}/{path}"]
    if payload is not None:
        args += ["--input", "-"]
    return json.loads(subprocess.check_output(
        args, input=None if payload is None else json.dumps(payload), text=True
    ))


def git_reference(policy, name):
    result = subprocess.run(
        ["git", "ls-remote", "--exit-code", f"https://github.com/{policy.repository}.git", name],
        check=False, text=True, capture_output=True
    )
    if result.returncode == 2 and not result.stdout:
        return None
    result.check_returncode()
    rows = result.stdout.splitlines()
    require(len(rows) == 1, f"GitHub ref is ambiguous: {name}")
    commit, ref = rows[0].split("\t", 1)
    require(ref == name and re.fullmatch(COMMIT_PATTERN, commit), f"Invalid GitHub ref: {name}")
    return commit


def latest_main_release(policy):
    current = api(policy, "releases/latest")
    require(re.fullmatch(r"v[0-9]+\.[0-9]+(?:\.[0-9]+)+", current["tag_name"]),
            "GitHub's latest release must still be the main Agent Flow app.")


def bridge_feed_tip(policy, scratch):
    ref = git_reference(policy, f"refs/heads/{policy.feed_branch}")
    if ref is None:
        return None, None
    existing = api(policy, f"contents/{policy.feed_name}?ref={ref}")
    require(existing["encoding"] == "base64" and existing["size"] <= 256 * 1024,
            "Unexpected existing Bridge feed format.")
    feed = base64.b64decode("".join(existing["content"].splitlines()), validate=True)
    require(len(feed) == existing["size"], "Existing Bridge feed is incomplete.")
    path = scratch / "existing.xml"
    path.write_bytes(feed)
    subprocess.run(["xcrun", "swift", HERE / "verify-signatures.swift", policy.signing_key(), path], check=True)
    update, item = feed_item(feed)
    require(item.find("enclosure") is not None
            and item.find("enclosure").get("url") == update.download_url(policy)
            and item.findtext(SPARKLE + "version") == update.build,
            "Existing Bridge feed points at the wrong release.")
    return ref, update


def advance_feed(policy, update, feed, scratch):
    previous_ref, previous_update = bridge_feed_tip(policy, scratch)
    if previous_update == update:
        require((scratch / "existing.xml").read_bytes() == feed,
                "This Bridge build already has a different appcast. Refusing to overwrite it.")
        verify_public_feed(policy, previous_ref, feed)
        return previous_ref
    require(previous_update is None or int(update.build) > int(previous_update.build),
            "Refusing a Bridge feed downgrade.")

    # The first commit creates an appcast-only tree. Later changes have the exact
    # checked feed head as parent, with no force update if another writer moved it.
    tree = api(policy, "git/trees", method="POST", payload={"tree": [
        {"path": policy.feed_name, "mode": "100644", "type": "blob", "content": feed.decode("utf-8")}
    ]})
    created = api(policy, "git/commits", method="POST", payload={
        "message": f"Publish Agent Flow Bridge {update.version} build {update.build} appcast",
        "tree": tree["sha"], "parents": [previous_ref] if previous_ref else []
    })
    pointer = f"refs/heads/{policy.feed_branch}"
    if previous_ref:
        api(policy, f"git/{pointer}", method="PATCH", payload={"sha": created["sha"], "force": False})
    else:
        api(policy, "git/refs", method="POST", payload={"ref": pointer, "sha": created["sha"]})
    require(git_reference(policy, pointer) == created["sha"], "Bridge feed ref did not advance exactly.")
    updated = api(policy, f"contents/{policy.feed_name}?ref={created['sha']}")
    require(base64.b64decode(updated["content"]) == feed, "Published Bridge feed bytes differ.")
    verify_public_feed(policy, created["sha"], feed)
    return created["sha"]


def release_assets(policy, update):
    return [update.archive, policy.feed_name, "release.json", "SHA256SUMS"]


def verify_release_identity(policy, update, status):
    require(status["tag_name"] == update.tag and not status["draft"] and not status["prerelease"],
            "The expected Bridge release is not public.")
    names = [asset["name"] for asset in status["assets"]]
    require(len(names) == 4 and set(names) == set(release_assets(policy, update))
            and all(asset["state"] == "uploaded" for asset in status["assets"]),
            "The public Bridge release has incomplete or unexpected assets.")


def fetch_release(policy, update, source, output, packaged=None):
    status = api(policy, f"releases/tags/{update.tag}")
    verify_release_identity(policy, update, status)
    require(git_reference(policy, f"refs/tags/{update.tag}") == source,
            "The public Bridge tag does not identify the selected commit.")
    output.mkdir()
    for asset in status["assets"]:
        path = output / asset["name"]
        url = f"https://github.com/{policy.repository}/releases/download/{update.tag}/{path.name}"
        require(asset["browser_download_url"] == url and type(asset["size"]) is int and asset["size"] > 0,
                f"GitHub reports unexpected download metadata for {path.name}.")
        subprocess.run(["curl", "--fail", "--silent", "--show-error", "--location", "--max-time", "120",
                        "--max-filesize", str(asset["size"]), "--output", path, url], check=True)
        require(path.stat().st_size == asset["size"], f"Downloaded Bridge asset size differs: {path.name}.")
        expected = "sha256:" + sha256(path)
        require(asset["digest"] == expected, f"GitHub reports different bytes for {path.name}.")
        if packaged is not None:
            require(sha256(packaged / path.name) == expected.removeprefix("sha256:"),
                    f"Downloaded Bridge asset differs from its packaged bytes: {path.name}.")
    verify_archive(output, update, policy, source)


def create_release(policy, update, source, packaged):
    require(git_reference(policy, f"refs/tags/{update.tag}") is None,
            "This Bridge release tag already exists. Refusing to overwrite it.")
    verify_archive(packaged, update, policy, source)
    assets = [packaged / name for name in release_assets(policy, update)]
    args = ["gh", "release", "create", update.tag, "--repo", policy.repository, "--target", source,
            "--title", f"Agent Flow Bridge {update.version} (build {update.build})",
            "--draft", "--latest=false", "--notes",
            f"Signed and notarized Agent Flow Bridge for Apple silicon and Intel.\n\n"
            f"Chrome extension setup and the first native host migration are separate from app updates.\n\n"
            f"Corresponding source: https://github.com/{policy.repository}/tree/{source}"]
    subprocess.run([*args, *assets], check=True)
    metadata = api(policy, f"releases/tags/{update.tag}")
    require(metadata["draft"] is True and metadata["tag_name"] == update.tag
            and metadata["target_commitish"] == source,
            "Expected our exact unpublished Bridge draft.")
    expected = {path.name: "sha256:" + sha256(path) for path in assets}
    actual = {asset["name"]: asset["digest"] for asset in metadata["assets"] if asset["state"] == "uploaded"}
    require(len(metadata["assets"]) == len(expected) and actual == expected,
            "Draft Bridge files do not match the verified local assets.")
    subprocess.run(["gh", "release", "edit", update.tag, "--repo", policy.repository,
                    "--draft=false", "--latest=false"], check=True)
    latest_main_release(policy)


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("operation", choices=["publish", "resume-feed"])
    parser.add_argument("--source", required=True)
    parser.add_argument("--expected-build", required=True)
    parser.add_argument("--package", type=Path)
    args = parser.parse_args()
    policy, update = read_policy(), read_update()
    require(os.environ.get("GITHUB_ACTIONS") == "true" and os.environ.get("RUNNER_ENVIRONMENT") == "github-hosted"
            and os.environ.get("GITHUB_REPOSITORY") == policy.repository
            and os.environ.get("GITHUB_REF") == "refs/heads/main", "Run Bridge publishing on hosted main.")
    require(update.build == args.expected_build and int(update.build) > 16, "Unexpected Bridge release build.")
    source = subprocess.check_output(["git", "-C", ROOT, "rev-parse", "HEAD"], text=True).strip()
    require(re.fullmatch(COMMIT_PATTERN, args.source) and source == args.source, "Bridge source changed.")
    policy.signing_key()
    latest_main_release(policy)
    with tempfile.TemporaryDirectory(prefix="bridge-publish-", dir=os.environ["RUNNER_TEMP"]) as temporary:
        scratch = Path(temporary)
        _, previous = bridge_feed_tip(policy, scratch)
        require(previous is None or int(update.build) > int(previous.build)
                or (args.operation == "resume-feed" and update == previous),
                "The Bridge feed already points to this build or a newer one.")
        if args.operation == "publish":
            require(args.package is not None, "Provide the verified Bridge package.")
            create_release(policy, update, source, args.package)
        downloaded = scratch / "download"
        fetch_release(policy, update, source, downloaded, packaged=args.package)
        feed = (downloaded / policy.feed_name).read_bytes()
        published = advance_feed(policy, update, feed, scratch)
        print(f"Verified Bridge {update.tag} and its independent feed commit {published}.")


if __name__ == "__main__":
    main()
