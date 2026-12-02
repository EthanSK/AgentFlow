import base64
from copy import deepcopy
from dataclasses import replace
import json
from pathlib import Path
import plistlib
import subprocess
import tempfile
import unittest
from unittest.mock import patch

import publish
import release


KEY = base64.b64encode(bytes(range(32))).decode()
SIGNATURE = base64.b64encode(bytes(range(64))).decode()
SOURCE = "a" * 40
FEED_SHA = "b" * 40
UPDATE = release.Update("0.3.0", "17")
POLICY = replace(release.read_policy(), public_key=KEY)
DRAFT_ID = 467002035


def sample_feed(length):
    return f"""<rss xmlns:sparkle="{release.SPARKLE[1:-1]}"><channel><item>
    <sparkle:version>{UPDATE.build}</sparkle:version>
    <sparkle:shortVersionString>{UPDATE.version}</sparkle:shortVersionString>
    <sparkle:minimumSystemVersion>13.0</sparkle:minimumSystemVersion>
    <enclosure url="{UPDATE.download_url(POLICY)}" length="{length}" sparkle:edSignature="{SIGNATURE}"/>
    </item></channel></rss>""".encode()


def sample_draft(directory):
    assets = []
    for id_, name in enumerate(publish.release_assets(POLICY, UPDATE), 1):
        path = directory / name
        path.write_bytes(name.encode())
        assets.append({"id": id_, "name": name, "state": "uploaded", "size": path.stat().st_size,
                       "digest": "sha256:" + release.sha256(path)})
    return {"id": DRAFT_ID, "draft": True, "prerelease": False, "target_commitish": SOURCE,
            "author": {"login": "github-actions[bot]"}, "tag_name": UPDATE.tag, "assets": assets}


class PackageTests(unittest.TestCase):
    def test_missing_production_key_refuses_configuration(self):
        with self.assertRaisesRegex(ValueError, "public key has not been pinned"):
            replace(POLICY, public_key=None).signing_key()

    def test_main_and_bridge_identities_are_independent(self):
        self.assertEqual(UPDATE.tag, "bridge-v0.3.0-build.17")
        self.assertEqual(POLICY.feed_url, "https://raw.githubusercontent.com/EthanSK/AgentFlow/bridge-appcast/bridge-appcast.xml")
        for version, build in [("0.3", "17"), ("0.3.0", "017"), ("0.3.0", "17\n"), ("../0.3.0", "17")]:
            with self.subTest(version=version, build=build), self.assertRaises(ValueError):
                release.Update(version, build)

    def test_signed_feed_and_verification_before_extraction_are_required(self):
        with tempfile.TemporaryDirectory() as scratch:
            app = Path(scratch) / release.BUNDLE
            plist = app / "Contents/Info.plist"
            plist.parent.mkdir(parents=True)
            data = {
                **release.expected_metadata(UPDATE), **release.updater_metadata(POLICY),
                "LSUIElement": True, "NSAppleEventsUsageDescription": "Fixture",
            }
            plist.write_bytes(plistlib.dumps(data))
            release.verify_metadata(app, UPDATE, POLICY)
            for name in ("SURequireSignedFeed", "SUVerifyUpdateBeforeExtraction"):
                with self.subTest(name=name), self.assertRaisesRegex(ValueError, name):
                    plist.write_bytes(plistlib.dumps({**data, name: 1}))
                    release.verify_metadata(app, UPDATE, POLICY)

    def test_feed_binds_version_floor_url_and_binary_length(self):
        good = sample_feed(42)
        self.assertEqual(release.inspect_feed(good, UPDATE, POLICY, 42), SIGNATURE)
        for feed in [
            good.replace(b"bridge-v", b"v", 1),
            good.replace(b">13.0<", b">14.4<"),
            good.replace(b">17<", b">16<"),
            good.replace(b'length="42"', b'length="43"'),
            good.replace(SIGNATURE.encode(), b"A"),
        ]:
            with self.subTest(feed=feed), self.assertRaises(ValueError):
                release.inspect_feed(feed, UPDATE, POLICY, 42)

    def test_changed_archive_receipt_and_notarization_cannot_pass(self):
        with tempfile.TemporaryDirectory() as scratch:
            directory = Path(scratch)
            archive = directory / UPDATE.archive
            body = b"synthetic update"
            archive.write_bytes(body)
            (directory / POLICY.feed_name).write_bytes(sample_feed(len(body)))
            release.write_receipt(directory, UPDATE, POLICY, SOURCE, "c" * 40)
            release.verify_assets(directory, UPDATE, POLICY, SOURCE)
            with self.assertRaisesRegex(ValueError, "sourceCommit"):
                release.verify_assets(directory, UPDATE, POLICY, "b" * 40)
            archive.write_bytes(body.lower() + b"!")
            with self.assertRaisesRegex(ValueError, "checksum mismatch"):
                release.verify_assets(directory, UPDATE, POLICY, SOURCE)
            archive.write_bytes(body)
            receipt = directory / "release.json"
            receipt.write_text(json.dumps({**json.loads(receipt.read_text()), "notarized": False}))
            with self.assertRaisesRegex(ValueError, "notarization"):
                release.verify_assets(directory, UPDATE, POLICY, SOURCE)


class PublishTests(unittest.TestCase):
    def test_draft_and_published_release_both_preserve_latest(self):
        with tempfile.TemporaryDirectory() as scratch:
            directory = Path(scratch)
            draft = sample_draft(directory)
            published = {**draft, "draft": False}
            with (patch.object(publish, "git_reference", return_value=None),
                  patch.object(publish, "verify_archive") as verify,
                  patch.object(publish, "draft_ids", side_effect=[[], [DRAFT_ID]]),
                  patch.object(publish, "api", side_effect=[draft, draft, published]) as api,
                  patch.object(publish, "latest_main_release") as latest,
                  patch.object(publish.subprocess, "run") as command):
                publish.create_release(POLICY, UPDATE, SOURCE, directory)
                verify.assert_called_once_with(directory, UPDATE, POLICY, SOURCE)
                latest.assert_called_once_with(POLICY)
                command.assert_called_once()
                create = command.call_args.args[0]
                self.assertIn("--draft", create)
                self.assertIn("--latest=false", create)
                self.assertEqual([call.args[1] for call in api.call_args_list], [f"releases/{DRAFT_ID}"] * 3)
                self.assertEqual(api.call_args.kwargs, {"method": "PATCH",
                                                       "payload": {"draft": False, "make_latest": "false"}})
                draft["assets"][0]["digest"] = "sha256:" + ("0" * 64)
            with (patch.object(publish, "git_reference", return_value=None),
                  patch.object(publish, "draft_ids", side_effect=[[], [DRAFT_ID]]),
                  patch.object(publish, "verify_archive"),
                  patch.object(publish, "api", return_value=draft) as api,
                  patch.object(publish.subprocess, "run")):
                with self.assertRaisesRegex(ValueError, "Draft Bridge files"):
                    publish.create_release(POLICY, UPDATE, SOURCE, directory)
                api.assert_called_once_with(POLICY, f"releases/{DRAFT_ID}")
            with patch.object(publish, "git_reference", return_value=SOURCE):
                with self.assertRaisesRegex(ValueError, "already exists"):
                    publish.create_release(POLICY, UPDATE, SOURCE, directory)
            with (patch.object(publish, "git_reference", return_value=None),
                  patch.object(publish, "draft_ids", return_value=[DRAFT_ID]),
                  patch.object(publish.subprocess, "run") as command):
                with self.assertRaisesRegex(ValueError, "draft already exists"):
                    publish.create_release(POLICY, UPDATE, SOURCE, directory)
                command.assert_not_called()

    def test_draft_discovery_searches_authenticated_pages(self):
        pages = [[{"id": 1, "draft": False, "tag_name": UPDATE.tag}],
                 [{"id": DRAFT_ID, "draft": True, "tag_name": UPDATE.tag}]]
        with patch.object(publish.subprocess, "check_output", return_value=json.dumps(pages)) as command:
            self.assertEqual(publish.draft_ids(POLICY, UPDATE), [DRAFT_ID])
        args = command.call_args.args[0]
        self.assertIn("--paginate", args)
        self.assertIn("--slurp", args)
        self.assertFalse(any("/releases/tags/" in arg for arg in args))

    def test_draft_recovery_verifies_original_bytes_before_publishing(self):
        with tempfile.TemporaryDirectory() as scratch:
            directory = Path(scratch)
            status = sample_draft(directory)
            bytes_by_id = {a["id"]: (directory / a["name"]).read_bytes() for a in status["assets"]}

            def download(command, *, stdout, check):
                self.assertIn("Accept: application/octet-stream", command)
                stdout.write(bytes_by_id[int(command[-1].rsplit("/", 1)[1])])

            with (patch.object(publish, "draft_ids", return_value=[DRAFT_ID]),
                  patch.object(publish, "api", return_value=status),
                  patch.object(publish.subprocess, "run", side_effect=download),
                  patch.object(publish, "verify_archive") as verify,
                  patch.object(publish, "publish_draft") as promote):
                output = directory / "recovered"
                publish.recover_draft(POLICY, UPDATE, SOURCE, DRAFT_ID, output)
                verify.assert_called_once_with(output, UPDATE, POLICY, SOURCE)
                promote.assert_called_once_with(POLICY, UPDATE, SOURCE, status)
                bytes_by_id[1] = b"wrong"
                verify.reset_mock()
                promote.reset_mock()
                with self.assertRaisesRegex(ValueError, "draft asset differs"):
                    publish.recover_draft(POLICY, UPDATE, SOURCE, DRAFT_ID, directory / "wrong")
                verify.assert_not_called()
                promote.assert_not_called()

    def test_concurrent_draft_change_refuses_publication(self):
        with tempfile.TemporaryDirectory() as scratch:
            draft = sample_draft(Path(scratch))
            changed = deepcopy(draft)
            changed["assets"][0]["digest"] = "sha256:" + ("0" * 64)
            with patch.object(publish, "api", return_value=changed) as api:
                with self.assertRaisesRegex(ValueError, "verified Bridge draft changed"):
                    publish.publish_draft(POLICY, UPDATE, SOURCE, draft)
                api.assert_called_once_with(POLICY, f"releases/{DRAFT_ID}")

    def test_first_feed_contains_only_the_signed_appcast(self):
        body = sample_feed(42)
        with (patch.object(publish, "bridge_feed_tip", return_value=(None, None)),
              patch.object(publish, "api", side_effect=[
                  {"sha": "c" * 40}, {"sha": FEED_SHA}, {},
                  {"content": base64.b64encode(body).decode()},
              ]) as api, patch.object(publish, "git_reference", return_value=FEED_SHA),
              patch.object(publish, "verify_public_feed") as public_feed):
            result = publish.advance_feed(POLICY, UPDATE, body, Path("."))
        self.assertEqual(result, FEED_SHA)
        requests = api.call_args_list
        self.assertEqual(requests[0].kwargs["payload"]["tree"], [{
            "path": POLICY.feed_name, "mode": "100644", "type": "blob", "content": body.decode(),
        }])
        self.assertEqual(requests[1].kwargs["payload"]["parents"], [])
        self.assertEqual(requests[2].kwargs["payload"]["ref"], "refs/heads/bridge-appcast")
        public_feed.assert_called_once_with(POLICY, FEED_SHA, body)

    def test_upgrade_only_fast_forwards_the_checked_feed_head(self):
        body = sample_feed(42)
        previous = "c" * 40
        with (patch.object(publish, "bridge_feed_tip", return_value=(previous, release.Update("0.2.22", "16"))),
              patch.object(publish, "api", side_effect=[
                  {"sha": "d" * 40}, {"sha": FEED_SHA}, {},
                  {"content": base64.b64encode(body).decode()},
              ]) as api, patch.object(publish, "git_reference", return_value=FEED_SHA),
              patch.object(publish, "verify_public_feed")):
            publish.advance_feed(POLICY, UPDATE, body, Path("."))
        self.assertEqual(api.call_args_list[1].kwargs["payload"]["parents"], [previous])
        self.assertEqual(api.call_args_list[2].args[1], "git/refs/heads/bridge-appcast")
        self.assertFalse(api.call_args_list[2].kwargs["payload"]["force"])

    def test_feed_resume_requires_current_bytes_and_refuses_downgrade(self):
        body = sample_feed(42)
        with tempfile.TemporaryDirectory() as directory:
            scratch = Path(directory)
            (scratch / "existing.xml").write_bytes(body)
            with (patch.object(publish, "bridge_feed_tip", return_value=(FEED_SHA, UPDATE)) as tip,
                  patch.object(publish, "api") as api,
                  patch.object(publish, "verify_public_feed")):
                self.assertEqual(publish.advance_feed(POLICY, UPDATE, body, scratch), FEED_SHA)
                with self.assertRaisesRegex(ValueError, "different appcast"):
                    publish.advance_feed(POLICY, UPDATE, body + b"changed", scratch)
                tip.return_value = FEED_SHA, release.Update("0.3.1", "18")
                with self.assertRaisesRegex(ValueError, "downgrade"):
                    publish.advance_feed(POLICY, UPDATE, body, scratch)
                api.assert_not_called()

    def test_main_latest_guard_rejects_a_bridge_tag(self):
        with patch.object(publish, "api", return_value={"tag_name": "v2.0.586"}):
            publish.latest_main_release(POLICY)
        with patch.object(publish, "api", return_value={"tag_name": UPDATE.tag}):
            with self.assertRaisesRegex(ValueError, "main Agent Flow app"):
                publish.latest_main_release(POLICY)

    def test_public_download_size_mismatch_blocks_feed(self):
        assets = [{
            "id": id_, "name": name, "state": "uploaded", "size": 10, "digest": "sha256:" + ("0" * 64),
            "browser_download_url": f"https://github.com/{POLICY.repository}/releases/download/{UPDATE.tag}/{name}",
        } for id_, name in enumerate(publish.release_assets(POLICY, UPDATE), 1)]
        public = {"draft": False, "prerelease": False, "tag_name": UPDATE.tag, "assets": assets}

        def short_download(command, *, check):
            command[command.index("--output") + 1].write_bytes(b"short")
            return subprocess.CompletedProcess(command, 0)

        with tempfile.TemporaryDirectory() as scratch, (
            patch.object(publish, "api", return_value=public)
        ), patch.object(publish, "git_reference", return_value=SOURCE), (
            patch.object(publish.subprocess, "run", side_effect=short_download)
        ), patch.object(publish, "verify_archive") as verifier:
            with self.assertRaisesRegex(ValueError, "size differs"):
                publish.fetch_release(POLICY, UPDATE, SOURCE, Path(scratch) / "download")
            verifier.assert_not_called()


if __name__ == "__main__":
    unittest.main()
