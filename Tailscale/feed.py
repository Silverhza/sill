"""Publish a standalone AltStore / LiveContainer feed per release channel."""
from datetime import datetime, timezone
import json
import subprocess

from release import asset_name, channel_for, feed_name, feed_url, mac_catalog, mac_catalog_name


def render(repo, tag, sha, info, size, digest, privacy):
    channel = channel_for(tag)
    label = "Nightly" if channel == "nightly" else "Stable"
    url = f"https://github.com/{repo}/releases/download/ios-{tag}/{asset_name(tag)}"
    icon = f"https://raw.githubusercontent.com/{repo}/{sha}/iOSClient/Assets.xcassets/AppIconPreview.imageset/AppIconPreview.png"
    # LC reads buildNumber, AltStore reads buildVersion. Both are strings.
    version = info["CFBundleShortVersionString"]
    build = info["CFBundleVersion"]
    date = datetime.now(timezone.utc).strftime("%Y-%m-%dT%H:%M:%SZ")
    title = f"Sill · Tailscale {label}"
    notes = f"Sill {version} ({build}) · {label} · {sha[:8]} · 未签名 IPA"
    description = "从 iPhone 或 iPad 连接 Mac。可在 Sill 内登录 Tailscale，无需占用系统 VPN。"
    release = dict(version=version, buildNumber=build, buildVersion=build, date=date, size=size,
                   localizedDescription=notes, minOSVersion=info["MinimumOSVersion"],
                   downloadURL=url, sha256=digest)
    app = dict(name=title, bundleIdentifier=info["CFBundleIdentifier"],
               developerName="Silverhza · Sill fork", subtitle=notes, localizedDescription=description,
               iconURL=icon, versions=[release], version=version, versionDate=date, versionDescription=notes,
               downloadURL=url, size=size, appPermissions=dict(entitlements=[], privacy=privacy))
    feed = dict(name=title, identifier=f"com.github.silverhza.sill.{channel}", sourceURL=feed_url(repo, tag),
                iconURL=icon, subtitle=title, description=description, apps=[app], news=[])
    return (json.dumps(feed, ensure_ascii=False, indent=2) + "\n").encode()


def mirror(tag, data, release):
    # Orphan history, no commits on the source branches. If the other channel
    # publishes concurrently, replay our two-file change on its new head.
    payloads = {feed_name(tag): data, mac_catalog_name(tag): mac_catalog(release, tag)}
    def git(*args, stdin=None):
        return subprocess.check_output(["git", *args], input=stdin).decode().strip()
    objects = {name: git("hash-object", "-w", "--stdin", stdin=blob) for name, blob in payloads.items()}
    for attempt in range(4):
        parent = git("ls-remote", "origin", "refs/heads/feeds").split()
        entries = []
        parents = []
        if parent:
            git("fetch", "--quiet", "--no-tags", "origin", "refs/heads/feeds")
            head = git("rev-parse", "FETCH_HEAD")
            parents = ["-p", head]
            entries = [line for line in git("ls-tree", head).splitlines()
                       if line.split("\t")[1] not in objects]
        entries.extend(f"100644 blob {oid}\t{name}" for name, oid in objects.items())
        tree = git("mktree", stdin=("\n".join(entries) + "\n").encode())
        if parent and git("rev-parse", head + "^{tree}") == tree:
            return
        commit = git("commit-tree", tree, *parents, "-m", f"Publish IPA and Mac catalogs for {tag}")
        if subprocess.run(["git", "push", "origin", f"{commit}:refs/heads/feeds"]).returncode == 0:
            return
    raise RuntimeError("Could not update the subscription branch")
