"""Offline checks for a local iOS-only publish and the regular CI publish."""
import hashlib
import os
from pathlib import Path
import plistlib
import sys
import tempfile
import unittest
from unittest.mock import patch
import zipfile

sys.path.insert(0, str(Path(__file__).resolve().parents[1]))
import publish

OLD, NEW, MAC_TREE, NEW_TREE, UPSTREAM = (c * 40 for c in "abcde")
TAG = "v0.7.0"


class PublishTest(unittest.TestCase):
    def setUp(self):
        tmp = tempfile.TemporaryDirectory()
        self.addCleanup(tmp.cleanup)
        self.root = Path(tmp.name)
        base = f"Sill-{TAG}-{UPSTREAM[:8]}-Tailscale"
        self.ipa = self.root / (base + "-unsigned.ipa")
        self.mac = self.root / (base + "-macOS.zip")
        info = dict(CFBundleIdentifier="me.saffer.sill", CFBundleShortVersionString="0.7.0",
                    CFBundleVersion="2303", MinimumOSVersion="17.0")
        with zipfile.ZipFile(self.ipa, "w") as archive:
            archive.writestr("Payload/Sill.app/Info.plist", plistlib.dumps(info))
        info.update(CFBundleIdentifier="me.saffer.sill.mac", CFBundleVersion="2302",
                    SillReleaseChannel="stable", SillCommit=UPSTREAM, SillForkRevision=MAC_TREE)
        with zipfile.ZipFile(self.mac, "w") as archive:
            archive.writestr("Sill.app/Contents/Info.plist", plistlib.dumps(info))
            archive.writestr("Sill.app/Contents/MacOS/Sill", b"binary")
            archive.writestr("Sill.app/Contents/_CodeSignature/CodeResources", b"signature")
        for path in [self.ipa, self.mac]:
            Path(str(path) + ".sha256").write_text(f"{publish.sha256(path)}  {path.name}\n")
        name = publish.mac_name(TAG)
        checksum = f"{publish.sha256(self.mac)}  {name}\n".encode()
        names = [name, name + ".sha256", publish.asset_name(TAG), publish.asset_name(TAG) + ".sha256", "stable.json"]
        self.previous = dict(tag_name="ios-" + TAG, draft=False, prerelease=False,
                             body=f"<!-- sill-source: {UPSTREAM} -->\n<!-- sill-version: 0.7.0 -->\n<!-- sill-tree: {MAC_TREE} -->",
                             assets=[dict(name=n, state="uploaded", size=123) for n in names])
        self.previous["assets"][0]["digest"] = "sha256:" + publish.sha256(self.mac)
        self.previous["assets"][1]["digest"] = "sha256:" + hashlib.sha256(checksum).hexdigest()
        self.changed = "Tailscale/iOS/Route.swift\0Tailscale/build.sh\0.github/README.md\0"

    def git(self, command, *args):
        if command == "show":
            if args[0].endswith(":Tailscale/upstream"):
                return f"{TAG} {UPSTREAM}"
            self.assertEqual(args[0], NEW + ":Tailscale/ios-build-offset")
            return "1"
        if command == "rev-parse":
            return NEW_TREE if args[0].startswith(NEW) else MAC_TREE
        if command == "rev-list":
            return "2302"
        if command == "merge-base":
            return ""
        if command == "diff":
            return self.changed
        self.fail(command)

    def test_builds(self):
        with patch.object(publish, "git", self.git):
            self.assertEqual(publish.build_numbers(NEW, UPSTREAM), ("2303", "2302"))
        args = (self.ipa, self.mac, TAG, UPSTREAM, MAC_TREE)
        publish.verify(*args, "2303", "2302")
        for builds in [("2302", "2302"), ("2303", "2303")]:
            with self.assertRaises(ValueError):
                publish.verify(*args, *builds)

    def test_guard(self):
        with patch.object(publish, "git", self.git):
            def reuse():
                return publish.previous_mac(self.previous, TAG, UPSTREAM, OLD, NEW)
            self.assertEqual(reuse(), (OLD, MAC_TREE))
            self.changed = "Tailscale/Bridge/node.go\0"
            with self.assertRaisesRegex(ValueError, "Cannot reuse"):
                reuse()
            self.changed = ""
            self.previous["body"] = self.previous["body"].replace(MAC_TREE, NEW_TREE)
            with self.assertRaisesRegex(ValueError, "does not match"):
                reuse()
            self.previous["assets"].pop()
            with self.assertRaisesRegex(ValueError, "complete release"):
                reuse()

    def test_stale_publish(self):
        for channel, branch in [("stable", "ios-stable"), ("nightly", "main")]:
            with patch.object(publish, "api", return_value=NEW) as read:
                with self.assertRaisesRegex(RuntimeError, "Stale"):
                    publish.require_current("fork/sill", channel, OLD)
                read.assert_called_once_with("repos/fork/sill/git/ref/heads/" + branch, "--jq", ".object.sha")
                publish.require_current("fork/sill", channel, NEW)

    def test_reuse_only_uploads_mobile_assets(self):
        # Stop immediately before any upload and inspect exactly what was selected.
        with patch.dict(os.environ, GITHUB_ACTIONS="false"), patch.object(publish, "git", self.git), \
                patch.object(publish, "published", return_value=self.previous), \
                patch.object(publish, "api", side_effect=lambda path, *a: NEW if "/heads/" in path else OLD), \
                patch.object(publish.subprocess, "run", side_effect=RuntimeError("upload")) as run:
            with self.assertRaisesRegex(RuntimeError, "upload"):
                publish.publish(NEW, self.root, reuse_mac=True)
            command = run.call_args.args[0]
            self.assertEqual(command[:3], ["gh", "release", "upload"])
            ipa = publish.asset_name(TAG)
            self.assertEqual({p.name for p in command if isinstance(p, Path)}, {ipa, ipa + ".sha256", "stable.json"})
            self.previous["assets"][0]["digest"] = "sha256:" + "f"*64
            with self.assertRaisesRegex(ValueError, "digest"):
                publish.publish(NEW, self.root, reuse_mac=True)
            run.assert_called_once()

    def test_reuse_subscription(self):
        old = b'{"apps":[{"versionDate":"1","versions":[{"date":"1","build":"123"}]}]}'
        fresh = old.replace(b'"1"', b'"2"')
        self.previous["assets"][2]["digest"] = "sha256:" + "a"*64
        self.previous["assets"][4]["digest"] = "sha256:" + hashlib.sha256(old).hexdigest()
        with patch.object(publish, "read_catalog", return_value=old):
            def reuse(feed, digest="a"*64):
                return publish.unchanged_subscription(self.previous, "fork/sill", TAG, UPSTREAM, digest, feed)
            self.assertEqual(reuse(fresh), old)
            with self.assertRaisesRegex(ValueError, "different"):
                reuse(fresh, "b"*64)
            with self.assertRaisesRegex(ValueError, "subscription changed"):
                reuse(fresh.replace(b'123', b'124'))
            self.previous["assets"][4]["digest"] = "sha256:" + "c"*64
            with self.assertRaisesRegex(ValueError, "does not match"):
                reuse(fresh)
