import sys
import json
from pathlib import Path
import unittest

sys.path.insert(0, str(Path(__file__).resolve().parents[1]))
import feed
from release import asset_name, mac_name, feed_name, complete, select_nightly, select_stable


class ReleaseTest(unittest.TestCase):
    def test_stable_order(self):
        def record(name, draft=False, pre=False):
            return dict(tag_name=name, prerelease=pre, draft=draft)
        releases = [record("nightly", pre=True), record("v1.0.0", draft=True),
                    record("v0.10.0"), record("v0.8.1"), record("v0.7.0")]
        self.assertEqual(select_stable(releases, "v0.7.0"), "v0.8.1")
        self.assertEqual(select_stable(releases, "v0.7.0", latest=True), "v0.10.0")
        self.assertEqual(select_stable(releases, "v0.10.0"), "v0.10.0")

    def test_nightly(self):
        release = dict(tag_name="nightly", draft=False, target_commitish="a" * 40)
        for sha in ["b" * 40, "c" * 40]:
            release["body"] = f"rolling release\n<!-- sill-nightly-sha: {sha} -->\n"
            self.assertEqual(select_nightly(release), sha)
        release["body"] = "no commit supplied"
        with self.assertRaises(ValueError):
            select_nightly(release)

    def test_incomplete_publish_retries(self):
        for tag in ("v0.7.0", "nightly"):
            filename = asset_name(tag)
            sha = "d" * 40
            release = dict(tag_name="ios-" + tag, draft=False, prerelease=tag == "nightly",
                           body=f"<!-- sill-source: {sha} -->\n<!-- sill-tree: {sha} -->\n<!-- sill-version: 0.7.0 -->",
                           assets=[dict(name=filename, state="uploaded", size=123)])
            self.assertFalse(complete(None, sha))
            self.assertFalse(complete(release, sha))
            release["assets"].append(dict(name=filename + ".sha256", state="uploaded", size=100))
            for name in (mac_name(tag), mac_name(tag) + ".sha256", feed_name(tag)):
                self.assertFalse(complete(release, sha))
                release["assets"].append(dict(name=name, state="uploaded", size=123))
            self.assertTrue(complete(release, sha))
            self.assertFalse(complete(release, "e" * 40))
            release["draft"] = True
            self.assertFalse(complete(release, sha))

    def test_channel_feeds(self):
        identifiers = set()
        for tag, channel in (("v0.7.0", "stable"), ("nightly", "nightly")):
            info = dict(CFBundleVersion="123", CFBundleShortVersionString="0.7.0",
                        MinimumOSVersion="17.0", CFBundleIdentifier="me.saffer.sill")
            payload = feed.render("Silverhza/sill", tag, "d"*40, info, 4096, "a"*64, {})
            source = json.loads(payload)
            self.assertTrue(source["sourceURL"].endswith("/feeds/" + channel + ".json"))
            identifiers.add(source["identifier"])
            app, = source["apps"]
            entry, = app["versions"]
            self.assertEqual(entry["buildNumber"], entry["buildVersion"])
            self.assertEqual(entry["buildVersion"], "123")
            self.assertEqual(entry["downloadURL"], app["downloadURL"])
            self.assertTrue(entry["downloadURL"].endswith("/ios-" + tag + "/" + asset_name(tag)))
            self.assertEqual(entry["size"], 4096)
            self.assertEqual(entry["sha256"], "a" * 64)
        self.assertEqual(len(identifiers), 2)

    def test_mac_mirror_tracks_only_the_matching_mac_asset(self):
        import release
        from unittest.mock import patch
        for tag in ["nightly", "v0.7.0"]:
            sha = "d"*40
            names = [asset_name(tag), mac_name(tag)]
            assets = [dict(name=n, state="uploaded", size=100, browser_download_url="https://github.com/" + n,
                           digest="sha256:" + release.hashlib.sha256(b"{}").hexdigest())
                      for n in names + [n + ".sha256" for n in names] + [feed_name(tag)]]
            body = f"<!-- sill-tree: {sha} -->\n<!-- sill-source: {sha} -->\n<!-- sill-version: 0.7.0 -->"
            listing = dict(tag_name="ios-" + tag, draft=False, prerelease=tag=="nightly", body=body, assets=assets)
            raw = release.mac_catalog(listing, tag)
            self.assertEqual(json.loads(raw)["assets"], [assets[1]])
            with patch.object(release, "published", return_value=listing):
                for mirror in [None, b"old", raw]:
                    with patch.object(release, "read_catalog", side_effect=[b"{}",mirror]):
                        self.assertEqual(release.up_to_date("Silverhza/sill", tag, sha), mirror == raw)
