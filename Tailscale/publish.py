#!/usr/bin/env python3
"""Publish matching iOS and Mac builds, then advance this channel's subscription."""
import hashlib
import os
from pathlib import Path
import plistlib
import re
import shutil
import subprocess
import sys
import tempfile
import zipfile

import feed
from release import (asset_name, mac_name, channel_for, feed_name, feed_url, UPSTREAM,
                     api, complete, published, version)


def git(*args):
    return subprocess.check_output(["git", *args], text=True).strip()


def sha256(path):
    return hashlib.sha256(path.read_bytes()).hexdigest()


def stage(source, dest):
    digest = sha256(source)
    if Path(str(source) + ".sha256").read_text().split() != [digest, source.name]:
        raise ValueError(f"Invalid SHA-256 for {source.name}")
    shutil.copyfile(source, dest)
    dest.with_name(dest.name + ".sha256").write_text(f"{digest}  {dest.name}\n")
    return digest


def verify(ipa, mac, tag, revision, tree):
    privacy = {}
    with zipfile.ZipFile(ipa) as archive:
        info = plistlib.loads(archive.read("Payload/Sill.app/Info.plist"))
        for name in archive.namelist():
            if "_CodeSignature/" in name or name.endswith(".mobileprovision"):
                raise ValueError("Signed or provisioned payload")
            if name.endswith((".app/Info.plist", ".appex/Info.plist")):
                for key, value in plistlib.loads(archive.read(name)).items():
                    if key.startswith("NS") and key.endswith("UsageDescription"):
                        privacy[key] = value
    number, build = info["CFBundleShortVersionString"], info["CFBundleVersion"]
    if (info["CFBundleIdentifier"] != "me.saffer.sill" or not re.fullmatch(r"[0-9]+\.[0-9]+\.[0-9]+", number)
            or not build.isdigit() or (tag != "nightly" and "v" + number != tag)):
        raise ValueError("Unrecognized Sill version")
    with zipfile.ZipFile(mac) as archive:
        host = plistlib.loads(archive.read("Sill.app/Contents/Info.plist"))
        archive.getinfo("Sill.app/Contents/MacOS/Sill")
        archive.getinfo("Sill.app/Contents/_CodeSignature/CodeResources")
    expected = dict(SillReleaseChannel=channel_for(tag), SillForkRevision=tree, SillCommit=revision,
                    CFBundleIdentifier="me.saffer.sill.mac", CFBundleShortVersionString=number,
                    CFBundleVersion=build)
    for key, value in expected.items():
        if host.get(key) != value:
            raise ValueError(f"Unexpected Mac {key}, expected {value}, got {host.get(key)}")
    return info, privacy


def publish(commit, directory):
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
    with tempfile.TemporaryDirectory() as temp:
        root = Path(temp)
        ipa, mac = root / asset_name(tag), root / mac_name(tag)
        mobile_hash = stage(Path(directory) / (base + "-unsigned.ipa"), ipa)
        mac_hash = stage(Path(directory) / (base + "-macOS.zip"), mac)
        info, privacy = verify(ipa, mac, tag, sha, tree)
        number, build = info["CFBundleShortVersionString"], info["CFBundleVersion"]
        subscription = feed.render(repo, tag, sha, info, ipa.stat().st_size, mobile_hash, privacy)
        (root / feed_name(tag)).write_bytes(subscription)
        title = f"Sill {number} · Tailscale · " + (f"Nightly {sha[:8]}" if nightly else "Stable")
        notes = f"""基于 [Sill {tag}](https://github.com/{UPSTREAM}/commit/{sha})，构建号 {build}。iOS 和 macOS 都内置可选的用户态 Tailscale，可加入同一网络，无需系统 VPN 或独立的 Tailscale 应用。

- **iPhone / iPad**　未签名 IPA。可在 LiveContainer 的来源管理中添加 [{channel} 订阅源]({feed_url(repo, tag)})，也可自行签名安装。
- **Mac**　通用 ZIP，支持 Apple 芯片和 Intel。仅临时签名，未经 Apple 公证。解压后手动安装，在设置 → 通用中切换更新渠道。
- **Mac 中继**　优先使用设备间 UDP 直连。内置 Tailscale 的 DERP 中继默认通过 Clash（`127.0.0.1:7897`），支持在设置 → 远程访问 → Tailscale 修改 HTTP 代理地址和端口。代理不可用时自动尝试直接连接 DERP。
- **连接**　在 Mac 设置 → 远程访问中开启远程访问和 Tailscale，在 iOS 连接页开启 Tailscale。分别登录后按 Sill 流程配对。

[安装与使用](https://github.com/{repo}#readme) · [本次源码](https://github.com/{repo}/tree/{commit})

| 文件 | SHA-256 |
| --- | --- |
| IPA | `{mobile_hash}` |
| ZIP | `{mac_hash}` |

<!-- sill-source: {sha} -->
<!-- sill-version: {number} -->
<!-- sill-tree: {tree} -->"""
        flags = ["--repo", repo, "--title", title, "--notes", notes]
        flags += ["--prerelease", "--latest=false"] if nightly else ["--latest"]
        previous = published(repo, tag)
        hashes = {file.name: "sha256:" + sha256(file) for file in root.iterdir()}
        if previous:
            existing = {a["name"]: a.get("digest") for a in previous["assets"] if a["state"] == "uploaded"}
            changed = [root / name for name, digest in hashes.items() if existing.get(name) != digest]
            if changed:
                subprocess.run(["gh", "release", "upload", ref, "--repo", repo, "--clobber", *changed], check=True)
            head = api(f"repos/{repo}/git/ref/tags/{ref}", "--jq", ".object.sha")
            if head != commit:
                api(f"repos/{repo}/git/refs/tags/{ref}", "-X", "PATCH", "-f", f"sha={commit}", "-F", "force=true")
            subprocess.run(["gh", "release", "edit", ref, "--draft=false", *flags], check=True)
        else:
            subprocess.run(["gh", "release", "create", ref, "--target", commit, *flags, *root.iterdir()], check=True)
    result = published(repo, tag)
    if not complete(result, sha) or f"<!-- sill-tree: {tree} -->" not in result["body"]:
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
    publish(sys.argv[1], sys.argv[2])
