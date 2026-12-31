#!/usr/bin/env python3
"""Publish matching iOS and Mac builds, then advance this channel's subscription."""
import argparse
import hashlib
import json
import os
from pathlib import Path
import plistlib
import re
import shutil
import subprocess
import tempfile
import zipfile

import feed
from release import (asset_name, mac_name, channel_for, feed_name, feed_url, BRANCHES, UPSTREAM,
                     api, complete, published, read_catalog, version)


def git(*args):
    return subprocess.check_output(["git", *args], text=True).rstrip("\n")


def sha256(path):
    return hashlib.sha256(path.read_bytes()).hexdigest()


def require_current(repo, channel, commit):
    # A scheduled build may finish after an iOS-only hotfix has already shipped.
    branch = BRANCHES[channel]
    current = api(f"repos/{repo}/git/ref/heads/{branch}", "--jq", ".object.sha")
    if current != commit:
        raise RuntimeError(f"Stale {channel} build. {branch} moved to {current}, refusing to publish {commit}")


def stage(source, dest):
    digest = sha256(source)
    if Path(str(source) + ".sha256").read_text().split() != [digest, source.name]:
        raise ValueError(f"Invalid SHA-256 for {source.name}")
    shutil.copyfile(source, dest)
    dest.with_name(dest.name + ".sha256").write_text(f"{digest}  {dest.name}\n")
    return digest


def build_numbers(commit, revision):
    offset = git("show", f"{commit}:Tailscale/ios-build-offset")
    if not re.fullmatch(r"0|[1-9][0-9]{0,7}", offset):
        raise ValueError("Invalid iOS build offset")
    mac_build = git("rev-list", "--count", revision)
    return str(int(mac_build) + int(offset)), mac_build


def ios_only(path):
    return (path in {
        ".github/README.md", "Tailscale/README.md", "Tailscale/SillTailscale.swift",
        "Tailscale/build.sh", "Tailscale/package.sh", "Tailscale/ios-build-offset",
        "Tailscale/prepare.py", "Tailscale/feed.py", "Tailscale/publish.py", "Tailscale/release.py",
    } or path.startswith(("Tailscale/Tests/", "Tailscale/iOS/"))
        or (path.startswith("Tailscale/docs/") and path.endswith(".md")))


def previous_mac(previous, tag, revision, head, commit):
    """Pin the Mac source even across several consecutive iOS-only releases."""
    if not complete(previous, revision) or previous["tag_name"] != f"ios-{tag}":
        raise ValueError("Mac reuse requires a complete release of the same upstream commit")
    if not re.fullmatch("[a-f0-9]{40}", head or ""):
        raise ValueError("Invalid old release tag")

    def marker(key, default=None):
        prefix = f"<!-- sill-{key}: "
        lines = [line for line in previous["body"].splitlines() if line.startswith(prefix)]
        if not lines and default is not None:
            return default
        if len(lines) != 1 or not re.fullmatch(prefix + "[a-f0-9]{40} -->", lines[0]):
            raise ValueError(f"Expected a single valid {key} marker")
        return lines[0][len(prefix):-4]

    tree = marker("tree")
    mac_commit = marker("mac-source", head)
    if (marker("source") != revision
            or git("rev-parse", head + "^{tree}") != marker("ios-tree", tree)
            or git("rev-parse", mac_commit + "^{tree}") != tree
            or git("show", f"{mac_commit}:Tailscale/upstream").split() != [tag, revision]):
        raise ValueError("Previous Mac source does not match the release")
    # Check both legs. A rename must not hide a removed Mac input.
    for old, new in ((mac_commit, head), (head, commit)):
        if old == new:
            continue
        git("merge-base", "--is-ancestor", old, new)
        for path in git("diff", "--no-renames", "--name-only", "-z", old, new, "--").split("\0"):
            if path and not ios_only(path):
                raise ValueError(f"Cannot reuse the Mac archive after changing {path!r}")
    return mac_commit, tree


def verify(ipa, mac, tag, revision, tree, ios_build, mac_build):
    privacy = {}
    with zipfile.ZipFile(ipa) as archive:
        info = plistlib.loads(archive.read("Payload/Sill.app/Info.plist"))
        for name in archive.namelist():
            if "_CodeSignature/" in name or name.endswith(".mobileprovision"):
                raise ValueError("Signed or provisioned payload")
            if name.endswith((".app/Info.plist", ".appex/Info.plist")):
                bundle = plistlib.loads(archive.read(name))
                if bundle.get("CFBundleVersion") != ios_build:
                    raise ValueError(f"Expected iOS build {ios_build} in {name}")
                for key, value in bundle.items():
                    if key.startswith("NS") and key.endswith("UsageDescription"):
                        privacy[key] = value
    number, build = info["CFBundleShortVersionString"], info["CFBundleVersion"]
    if (info["CFBundleIdentifier"] != "me.saffer.sill" or not re.fullmatch(r"[0-9]+\.[0-9]+\.[0-9]+", number)
            or build != ios_build or (tag != "nightly" and "v" + number != tag)):
        raise ValueError("Unrecognized Sill version")
    with zipfile.ZipFile(mac) as archive:
        host = plistlib.loads(archive.read("Sill.app/Contents/Info.plist"))
        archive.getinfo("Sill.app/Contents/MacOS/Sill")
        archive.getinfo("Sill.app/Contents/_CodeSignature/CodeResources")
    expected = dict(SillReleaseChannel=channel_for(tag), SillForkRevision=tree, SillCommit=revision,
                    CFBundleIdentifier="me.saffer.sill.mac", CFBundleShortVersionString=number,
                    CFBundleVersion=mac_build)
    for key, value in expected.items():
        if host.get(key) != value:
            raise ValueError(f"Unexpected Mac {key}, expected {value}, got {host.get(key)}")
    return info, privacy


def unchanged_subscription(previous, repo, tag, revision, mobile_hash, rendered):
    """A Mac-only hotfix must not generate a new iOS subscription date."""
    if not complete(previous, revision) or previous["tag_name"] != "ios-" + tag:
        raise ValueError("Expected a complete matching public release")
    existing = {a["name"]: a.get("digest") for a in previous["assets"] if a["state"] == "uploaded"}
    if existing.get(asset_name(tag)) != "sha256:" + mobile_hash:
        raise ValueError("The IPA is different from the current release")
    old = read_catalog(repo, feed_name(tag))
    if not old or existing.get(feed_name(tag)) != "sha256:" + hashlib.sha256(old).hexdigest():
        raise ValueError("The public iOS subscription does not match the release")
    expected = json.loads(rendered)
    before = json.loads(old)["apps"][0]
    app = expected["apps"][0]
    app["versionDate"] = before["versionDate"]
    app["versions"][0]["date"] = before["versions"][0]["date"]
    if expected != json.loads(old):
        raise ValueError("The subscription changed beyond the publication date")
    return old


def publish(commit, directory, *, reuse_mac=False, reuse_ios=False):
    if (reuse_mac or reuse_ios) and os.environ.get("GITHUB_ACTIONS") == "true":
        raise ValueError("Artifact reuse is limited to local publishing")
    if reuse_mac and reuse_ios:
        raise ValueError("Select only one platform to reuse")
    if not re.fullmatch("[a-f0-9]{40}", commit):
        raise ValueError("Expected a full fork commit ID")
    repo = os.environ.get("GITHUB_REPOSITORY", "Silverhza/sill")
    tag, sha = git("show", f"{commit}:Tailscale/upstream").split()
    tree = git("rev-parse", commit + "^{tree}")
    nightly = tag == "nightly"
    if not nightly:
        version(tag)
    if not re.fullmatch("[a-f0-9]{40}", sha):
        raise ValueError("Expected a full upstream commit ID")
    ref = f"ios-{tag}"
    channel = channel_for(tag)
    base = f"Sill-{tag}-{sha[:8]}-Tailscale"
    ios_build, mac_build = build_numbers(commit, sha)
    previous = published(repo, tag)
    head = api(f"repos/{repo}/git/ref/tags/{ref}", "--jq", ".object.sha") if previous else None
    mac_commit, mac_tree = previous_mac(previous, tag, sha, head, commit) if reuse_mac else (commit, tree)
    with tempfile.TemporaryDirectory() as temp:
        root = Path(temp)
        ipa, mac = root / asset_name(tag), root / mac_name(tag)
        mobile_hash = stage(Path(directory) / (base + "-unsigned.ipa"), ipa)
        mac_hash = stage(Path(directory) / (base + "-macOS.zip"), mac)
        info, privacy = verify(ipa, mac, tag, sha, mac_tree, ios_build, mac_build)
        number, build = info["CFBundleShortVersionString"], info["CFBundleVersion"]
        subscription = feed.render(repo, tag, sha, info, ipa.stat().st_size, mobile_hash, privacy)
        if reuse_ios:
            subscription = unchanged_subscription(previous, repo, tag, sha, mobile_hash, subscription)
        (root / feed_name(tag)).write_bytes(subscription)
        title = f"Sill {number} · Tailscale · " + (f"Nightly {sha[:8]}" if nightly else "Stable")
        notes = f"""基于 [Sill {tag}](https://github.com/{UPSTREAM}/commit/{sha})，iOS 构建号 {build}，Mac 构建号 {mac_build}。iOS 和 macOS 都内置可选的用户态 Tailscale，可加入同一网络，无需系统 VPN 或独立的 Tailscale 应用。

- **iPhone / iPad**　未签名 IPA。可在 LiveContainer 的来源管理中添加 [{channel} 订阅源]({feed_url(repo, tag)})，也可自行签名安装。
- **串流路径**　手机的窗口选择栏会显示实际使用的 Wi-Fi 或 Tailscale。已配对的 Mac 在局域网断开后可通过 Tailscale 重连。回到 Wi-Fi 后，手机会先验证局域网连接，成功再切回。
- **Mac**　通用 ZIP，支持 Apple 芯片和 Intel。公开包为临时签名，未经 Apple 公证。首次安装请将 Sill.app 放到“应用程序”。在设置 → 通用切换渠道。在[本机签名](https://github.com/{repo}/blob/main/.github/README.md#mac-signing)中可查看证书和有效期，用 Apple Development 证书为当前版本签名。后续点“更新并重启”即可沿用签名并保留数据。个人重签无法启用缺少的 Sill Camera 扩展或虚拟手柄授权。
- **Mac 中继**　优先使用设备间 UDP 直连。内置 Tailscale 的 DERP 中继默认通过 Clash（`127.0.0.1:7897`），支持在设置 → 远程访问 → Tailscale 修改 HTTP 代理地址和端口。代理不可用时自动尝试直接连接 DERP。
- **连接**　在 Mac 设置 → 远程访问中开启远程访问和 Tailscale，在 iOS 连接页开启 Tailscale。分别登录后按 Sill 流程配对。启用内置 Tailscale 后，iOS 常规连接优先尝试局域网，局域网连接失败时会自动尝试可用的 Tailscale 地址。

[安装与使用](https://github.com/{repo}#readme) · [iOS 源码](https://github.com/{repo}/tree/{commit}) · [Mac 源码](https://github.com/{repo}/tree/{mac_commit})

| 文件 | SHA-256 |
| --- | --- |
| IPA | `{mobile_hash}` |
| ZIP | `{mac_hash}` |

<!-- sill-source: {sha} -->
<!-- sill-version: {number} -->
<!-- sill-tree: {mac_tree} -->
<!-- sill-mac-source: {mac_commit} -->
<!-- sill-ios-tree: {tree} -->"""
        flags = ["--repo", repo, "--title", title, "--notes", notes]
        flags += ["--prerelease", "--latest=false"] if nightly else ["--latest"]
        hashes = {file.name: "sha256:" + sha256(file) for file in root.iterdir()}
        require_current(repo, channel, commit)
        if previous:
            existing = {a["name"]: a.get("digest") for a in previous["assets"] if a["state"] == "uploaded"}
            changed = [root / name for name, digest in hashes.items() if existing.get(name) != digest]
            if reuse_ios and any(file.name not in (mac.name, mac.name + ".sha256") for file in changed):
                raise ValueError("Refusing to change any mobile files in a Mac-only update")
            if reuse_mac:
                if any(file.name in (mac.name, mac.name + ".sha256") for file in changed):
                    raise ValueError("Mac ZIP or checksum differs from the published digest")
                if f"<!-- sill-version: {number} -->" not in previous["body"]:
                    raise ValueError("Mac version differs from the published version")
            if changed:
                subprocess.run(["gh", "release", "upload", ref, "--repo", repo, "--clobber", *changed], check=True)
            if head != commit:
                api(f"repos/{repo}/git/refs/tags/{ref}", "-X", "PATCH", "-f", f"sha={commit}", "-F", "force=true")
            subprocess.run(["gh", "release", "edit", ref, "--draft=false", *flags], check=True)
        else:
            subprocess.run(["gh", "release", "create", ref, "--target", commit, *flags, *root.iterdir()], check=True)
    result = published(repo, tag)
    if (not complete(result, sha) or f"<!-- sill-tree: {mac_tree} -->" not in result["body"]
            or f"<!-- sill-ios-tree: {tree} -->" not in result["body"]):
        raise RuntimeError("Release is incomplete")
    uploaded = {asset["name"]: asset for asset in result["assets"]}
    for name, digest in hashes.items():
        if uploaded[name].get("digest") != digest:
            raise RuntimeError(f"GitHub digest mismatch for {name}")
        print(uploaded[name]["browser_download_url"])
    feed.mirror(tag, subscription, result)
    if "GITHUB_STEP_SUMMARY" in os.environ:
        with open(os.environ["GITHUB_STEP_SUMMARY"], "a") as summary:
            print(f"[{title}]({result['html_url']}) · [IPA feed]({feed_url(repo, tag)})", file=summary)


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("commit")
    parser.add_argument("directory")
    parser.add_argument("--reuse-mac", action="store_true",
                        help="Keep the verified Mac release for a local iOS-only update")
    parser.add_argument("--reuse-ios", action="store_true",
                        help="Keep the verified IPA and its subscription for a local Mac-only update")
    publish(**vars(parser.parse_args()))
