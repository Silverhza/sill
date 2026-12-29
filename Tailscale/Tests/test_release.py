import sys
from pathlib import Path
import unittest

sys.path.insert(0, str(Path(__file__).resolve().parents[1]))
from release import asset_name, complete, select_nightly, select_stable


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
            release = dict(tag_name="ios-" + tag, draft=False, body=f"<!-- sill-source: {sha} -->",
                           assets=[dict(name=filename, state="uploaded", size=123)])
            self.assertFalse(complete(None, sha))
            self.assertFalse(complete(release, sha))
            release["assets"].append(dict(name=filename + ".sha256", state="uploaded", size=100))
            self.assertTrue(complete(release, sha))
            self.assertFalse(complete(release, "e" * 40))
            release["draft"] = True
            self.assertFalse(complete(release, sha))
