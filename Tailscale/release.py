#!/usr/bin/env python3
"""Select published Sill releases without using the head of a development branch."""
import hashlib
import json
import os
import re
import subprocess
import sys

UPSTREAM = "Saffsanity/sill"
BRANCHES = {"stable": "ios-stable", "nightly": "main"}


def api(path, *args):
    return subprocess.check_output(["gh", "api", path, *args], text=True).strip()


def version(tag):
    if not re.fullmatch(r"v[0-9]+\.[0-9]+\.[0-9]+", tag):
        raise ValueError(f"Unexpected stable version {tag!r}")
    return tuple(map(int, tag[1:].split(".")))


def select_stable(releases, current, *, latest=False):
    newer = []
    for release in releases:
        if release["draft"] or release["prerelease"]:
            continue
        tag = release["tag_name"]
        if version(tag) > version(current):
            newer.append(tag)
    # Catch up one release per scheduled run if several arrived together.
    return (max if latest else min)(newer, key=version, default=current)


def select_nightly(release):
    if release["draft"] or release["tag_name"] != "nightly":
        raise ValueError("Expected the published nightly release")
    # The tag moves. Its original target_commitish is stale. Use the commit
    # recorded by the publisher and verify it against the actual tag at build.
    match = re.search(r"<!--\s*sill-nightly-sha:\s*([a-f0-9]{40})\s*-->", release["body"])
    if not match:
        raise ValueError("The nightly release has no sill-nightly-sha marker")
    return match[1]


def asset_name(tag):
    return "Sill-Tailscale-nightly-unsigned.ipa" if tag == "nightly" else "Sill-Tailscale-unsigned.ipa"


def channel_for(tag):
    return "nightly" if tag == "nightly" else "stable"


def mac_name(tag):
    return "Sill-Tailscale-macOS-nightly.zip" if tag == "nightly" else "Sill-Tailscale-macOS.zip"


def feed_name(tag):
    return channel_for(tag) + ".json"


def feed_url(repo, tag):
    return f"https://raw.githubusercontent.com/{repo}/feeds/{feed_name(tag)}"


def published(repo, tag):
    result = subprocess.run(["gh", "api", f"repos/{repo}/releases/tags/ios-{tag}"],
                            capture_output=True, text=True)
    if result.returncode and "HTTP 404" in result.stderr:
        return None
    result.check_returncode()
    return json.loads(result.stdout)


def complete(release, revision):
    if not release or release["draft"] or f"<!-- sill-source: {revision} -->" not in release["body"]:
        return False
    names = {asset["name"] for asset in release["assets"] if asset["state"] == "uploaded" and asset["size"]}
    tag = release["tag_name"][4:]
    if release["prerelease"] != (tag == "nightly"):
        return False
    if not re.search(r"<!-- sill-tree: [0-9a-f]{40} -->", release["body"]):
        return False
    marker = re.search(r"<!-- sill-version: (\d+\.\d+\.\d+) -->", release["body"])
    if not marker or (tag != "nightly" and tag != "v" + marker[1]):
        return False
    binaries = {asset_name(tag), mac_name(tag)}
    return binaries | {file + ".sha256" for file in binaries} | {feed_name(tag)} <= names


def mac_catalog_name(tag):
    return "mac-" + feed_name(tag)


def mac_catalog(release, tag):
    # Copy only public release fields consumed by the Mac update checker.
    listing = {key: release[key] for key in ("tag_name", "draft", "prerelease", "body")}
    archive = next(a for a in release["assets"] if a["name"] == mac_name(tag))
    listing["assets"] = [{key: archive[key] for key in ("name", "state", "size", "browser_download_url", "digest")}]
    return (json.dumps(listing, ensure_ascii=False, indent=2) + "\n").encode()


def read_catalog(repo, name):
    result = subprocess.run(["gh", "api", f"repos/{repo}/contents/{name}?ref=feeds",
                             "-H", "Accept: application/vnd.github.raw+json"], capture_output=True)
    if result.returncode and b"HTTP 404" in result.stderr:
        return None
    result.check_returncode()
    return result.stdout


def up_to_date(repo, tag, revision):
    release = published(repo, tag)
    if not complete(release, revision):
        return False
    expected = next(a["digest"] for a in release["assets"] if a["name"] == feed_name(tag))
    subscription = read_catalog(repo, feed_name(tag))
    return (subscription is not None and "sha256:" + hashlib.sha256(subscription).hexdigest() == expected
            and read_catalog(repo, mac_catalog_name(tag)) == mac_catalog(release, tag))


def check(channel):
    branch = BRANCHES[channel]
    repo = os.environ.get("GITHUB_REPOSITORY", "Silverhza/sill")
    event = os.environ.get("GITHUB_EVENT_NAME", "schedule")
    main = api(f"repos/{repo}/git/ref/heads/main", "--jq", ".object.sha")
    if event == "schedule" and main != os.environ.get("GITHUB_SHA", main):
        print("A newer run updated main while this schedule was queued. Skipping the stale run.")
        return
    base = main if branch == "main" else api(f"repos/{repo}/git/ref/heads/{branch}", "--jq", ".object.sha")
    current, old = api(f"repos/{repo}/contents/Tailscale/upstream?ref={base}",
                       "-H", "Accept: application/vnd.github.raw+json").split()
    if channel == "nightly":
        if current != "nightly":
            raise ValueError("Expected nightly pin on main")
        tag = "nightly"
        revision = select_nightly(json.loads(api(f"repos/{UPSTREAM}/releases/tags/nightly")))
    else:
        pages = json.loads(api(f"repos/{UPSTREAM}/releases?per_page=100", "--paginate", "--slurp"))
        tag = select_stable([r for page in pages for r in page], current, latest=event == "workflow_dispatch")
        # Resolve annotated tags to commits as well as lightweight tags.
        revision = api(f"repos/{UPSTREAM}/commits/{tag}", "--jq", ".sha")
    if not all(re.fullmatch("[0-9a-f]{40}", value) for value in (base, old, revision)):
        raise ValueError("Expected full commit IDs")
    build = (event != "schedule" or (tag, revision) != (current, old)
             or not up_to_date(repo, tag, revision))
    print(f"{branch} at {current} {old[:12]}, selected {tag} {revision[:12]}, build={build}")
    if "GITHUB_OUTPUT" in os.environ:
        with open(os.environ["GITHUB_OUTPUT"], "a") as out:
            print(f"tag={tag}\nrevision={revision}\nbranch={branch}\nbase={base}", file=out)
            print(f"label={tag}-{revision[:8]}\nbuild={str(build).lower()}", file=out)
        with open(os.environ["GITHUB_STEP_SUMMARY"], "a") as summary:
            print(f"[Sill {tag}](https://github.com/{UPSTREAM}/releases/tag/{tag})"
                  f" · [{revision[:12]}](https://github.com/{UPSTREAM}/commit/{revision})", file=summary)
            if not build:
                print("\nAlready up to date.", file=summary)


if __name__ == "__main__":
    check(sys.argv[1])
