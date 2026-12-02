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
    COMMIT_PATTERN, HERE, ROOT, SHA_PATTERN, SPARKLE, VERSION_FILE, Update, feed_item,
    read_policy, require, sha256, verify_archive,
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


def verify_release_identity(policy, update, status, *, draft=False):
    require(status["tag_name"] == update.tag and status["draft"] is draft and status["prerelease"] is False,
            "Unexpected Bridge release identity or publication state.")
    names = [asset["name"] for asset in status["assets"]]
    require(len(names) == 4 and set(names) == set(release_assets(policy, update))
            and all(asset["state"] == "uploaded" and type(asset["id"]) is int and asset["id"] > 0
                    and type(asset["size"]) is int and asset["size"] > 0
                    and re.fullmatch("sha256:" + SHA_PATTERN, asset["digest"] or "") for asset in status["assets"])
            and len({asset["id"] for asset in status["assets"]}) == 4,
            "The Bridge release has incomplete or unexpected assets.")


def draft_ids(policy, update):
    # GitHub's tag endpoint only resolves a published release. Drafts have an
    # assigned tag name in the authenticated list even before its Git ref exists.
    pages = json.loads(subprocess.check_output(
        ["gh", "api", "--paginate", "--slurp", f"repos/{policy.repository}/releases?per_page=100"],
        text=True,
    ))
    matches = [entry["id"] for page in pages for entry in page
               if entry["draft"] and entry["tag_name"] == update.tag]
    require(all(type(id_) is int and id_ > 0 for id_ in matches), "Invalid Bridge draft ID.")
    return matches


def read_draft(policy, update, source, draft_id):
    status = api(policy, f"releases/{draft_id}")
    verify_release_identity(policy, update, status, draft=True)
    require(status["id"] == draft_id and status["target_commitish"] == source
            and status["author"]["login"] == "github-actions[bot]",
            "The selected Bridge draft does not belong to the exact hosted source.")
    return status


def asset_fingerprints(status):
    return {asset["name"]: (asset["id"], asset["size"], asset["digest"]) for asset in status["assets"]}


def publish_draft(policy, update, source, status):
    draft_id = status["id"]
    current = read_draft(policy, update, source, draft_id)
    require(asset_fingerprints(current) == asset_fingerprints(status), "The verified Bridge draft changed.")
    require(git_reference(policy, f"refs/tags/{update.tag}") is None, "The Bridge release tag already exists.")
    published = api(policy, f"releases/{draft_id}", method="PATCH",
                    payload={"draft": False, "make_latest": "false"})
    verify_release_identity(policy, update, published)
    require(published["id"] == draft_id and asset_fingerprints(published) == asset_fingerprints(status),
            "Publishing did not preserve the verified Bridge draft assets.")
    latest_main_release(policy)


def recover_draft(policy, update, source, draft_id, output):
    require(draft_ids(policy, update) == [draft_id], "The requested Bridge draft is missing or ambiguous.")
    status = read_draft(policy, update, source, draft_id)
    output.mkdir()
    for asset in status["assets"]:
        path = output / asset["name"]
        # These bytes are still private. Use the authenticated asset-by-ID
        # endpoint and reject JSON fallback, a partial response or any mismatch.
        with path.open("wb") as file:
            subprocess.run(["gh", "api", "-H", "Accept: application/octet-stream",
                            f"repos/{policy.repository}/releases/assets/{asset['id']}"],
                           stdout=file, check=True)
        require(path.stat().st_size == asset["size"] and "sha256:" + sha256(path) == asset["digest"],
                f"Downloaded Bridge draft asset differs: {path.name}.")
    verify_archive(output, update, policy, source)
    publish_draft(policy, update, source, status)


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
    require(git_reference(policy, f"refs/tags/{update.tag}") is None and not draft_ids(policy, update),
            "This Bridge release or draft already exists. Refusing to overwrite it.")
    verify_archive(packaged, update, policy, source)
    assets = [packaged / name for name in release_assets(policy, update)]
    args = ["gh", "release", "create", update.tag, "--repo", policy.repository, "--target", source,
            "--title", f"Agent Flow Bridge {update.version} (build {update.build})",
            "--draft", "--latest=false", "--notes",
            f"Signed and notarized Agent Flow Bridge for Apple silicon and Intel.\n\n"
            f"Chrome extension setup and the first native host migration are separate from app updates.\n\n"
            f"Corresponding source: https://github.com/{policy.repository}/tree/{source}"]
    subprocess.run([*args, *assets], check=True)
    matches = draft_ids(policy, update)
    require(len(matches) == 1, "Expected one exact unpublished Bridge draft.")
    metadata = read_draft(policy, update, source, matches[0])
    expected = {path.name: (path.stat().st_size, "sha256:" + sha256(path)) for path in assets}
    actual = {asset["name"]: (asset["size"], asset["digest"]) for asset in metadata["assets"]}
    require(actual == expected, "Draft Bridge files do not match the verified local assets.")
    publish_draft(policy, update, source, metadata)


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("operation", choices=["publish", "resume-draft", "resume-feed"])
    parser.add_argument("--source", required=True)
    parser.add_argument("--expected-build", required=True)
    parser.add_argument("--package", type=Path)
    parser.add_argument("--draft-id", type=int)
    args = parser.parse_args()
    policy = read_policy()
    require(os.environ.get("GITHUB_ACTIONS") == "true" and os.environ.get("RUNNER_ENVIRONMENT") == "github-hosted"
            and os.environ.get("GITHUB_REPOSITORY") == policy.repository
            and os.environ.get("GITHUB_REF") == "refs/heads/main", "Run Bridge publishing on hosted main.")
    source = args.source
    manager = subprocess.check_output(["git", "-C", ROOT, "rev-parse", "HEAD"], text=True).strip()
    require(re.fullmatch(COMMIT_PATTERN, source) and manager == os.environ.get("GITHUB_SHA"),
            "The exact Bridge workflow source was not checked out.")
    subprocess.run(["git", "-C", ROOT, "merge-base", "--is-ancestor", source, manager], check=True)
    version_path = VERSION_FILE.relative_to(ROOT).as_posix()
    version = json.loads(subprocess.check_output(["git", "-C", ROOT, "show", f"{source}:{version_path}"]))
    update = Update(version["version"], version["build"])
    require(update.build == args.expected_build and int(update.build) > 16, "Unexpected Bridge release build.")
    policy_path = (HERE / "policy.json").relative_to(ROOT).as_posix()
    release_policy = json.loads(subprocess.check_output(["git", "-C", ROOT, "show", f"{source}:{policy_path}"]))
    require(release_policy["sparklePublicKey"] == policy.signing_key(),
            "The selected artifact source and release workflow use different Bridge updater keys.")
    require((args.operation == "resume-draft") == (args.draft_id is not None)
            and (args.draft_id is None or args.draft_id > 0), "Pass an exact draft ID only to resume-draft.")
    latest_main_release(policy)
    with tempfile.TemporaryDirectory(prefix="bridge-publish-", dir=os.environ["RUNNER_TEMP"]) as temporary:
        scratch = Path(temporary)
        _, previous = bridge_feed_tip(policy, scratch)
        require(previous is None or int(update.build) > int(previous.build)
                or (args.operation == "resume-feed" and update == previous),
                "The Bridge feed already points to this build or a newer one.")
        if args.operation == "publish":
            require(source == manager and args.package is not None, "Provide the exact verified Bridge package.")
            create_release(policy, update, source, args.package)
        elif args.operation == "resume-draft":
            draft = scratch / "draft"
            recover_draft(policy, update, source, args.draft_id, draft)
            args.package = draft
        downloaded = scratch / "download"
        fetch_release(policy, update, source, downloaded, packaged=args.package)
        feed = (downloaded / policy.feed_name).read_bytes()
        published = advance_feed(policy, update, feed, scratch)
        print(f"Verified Bridge {update.tag} and its independent feed commit {published}.")


if __name__ == "__main__":
    main()
