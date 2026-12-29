#!/usr/bin/env python3
"""Publish one verified IPA. Stable versions have separate tags, nightly rolls."""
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

from release import asset_name, UPSTREAM, api, complete, published, version


def publish(commit, directory):
    if not re.fullmatch("[a-f0-9]{40}", commit):
        raise ValueError("Expected a full fork commit ID")
    repo = os.environ.get("GITHUB_REPOSITORY", "Silverhza/sill")
    tag, sha = subprocess.check_output(["git", "show", f"{commit}:Tailscale/upstream"], text=True).split()
    nightly = tag == "nightly"
    if not nightly:
        version(tag)
    if not re.fullmatch("[a-f0-9]{40}", sha):
        raise ValueError("Expected a full upstream commit ID")
    ref = f"ios-{tag}"
    name = asset_name(tag)
    ipa = Path(directory) / f"Sill-{tag}-{sha[:8]}-Tailscale-unsigned.ipa"
    digest = hashlib.sha256(ipa.read_bytes()).hexdigest()
    if Path(str(ipa) + ".sha256").read_text().split() != [digest, ipa.name]:
        raise ValueError("IPA checksum does not match")
    with zipfile.ZipFile(ipa) as archive:
        info = plistlib.loads(archive.read("Payload/Sill.app/Info.plist"))
        if any("_CodeSignature/" in name or name.endswith(".mobileprovision") for name in archive.namelist()):
            raise ValueError("Signed or provisioned payload")
    number = info["CFBundleShortVersionString"]
    build = info["CFBundleVersion"]
    if not re.fullmatch(r"[0-9.]+", number) or not str(build).isdigit() or (not nightly and "v" + number != tag):
        raise ValueError("Unrecognized Sill version")
    title = f"Sill iOS {number} · Tailscale · " + (f"Nightly {sha[:8]}" if nightly else "Stable")
    notes = f"""iPhone / iPad 用户态 Tailscale 版，基于 [Sill {tag}](https://github.com/{UPSTREAM}/commit/{sha})，构建号 {build}。此非官方 IPA 未签名，需自行签名安装。Mac 端继续使用官方版。

打开 Sill 的连接页面，点 **Tailscale** 并登录。在 Mac 上加入同一网络，打开 Sill 的远程访问，然后配对。

[使用与构建说明](https://github.com/{repo}/blob/main/Tailscale/README.md) · [此版本源码](https://github.com/{repo}/tree/{commit})

SHA-256 \x60{digest}\x60

<!-- sill-source: {sha} -->"""
    previous = published(repo, tag)
    with tempfile.TemporaryDirectory() as temp:
        asset = Path(temp) / name
        shutil.copyfile(ipa, asset)
        checksum = Path(temp) / (name + ".sha256")
        checksum.write_text(f"{digest}  {name}\n")
        flags = ["--repo", repo, "--title", title, "--notes", notes]
        flags += ["--prerelease", "--latest=false"] if nightly else ["--latest"]
        if previous:
            # Limit replacement to this fork's two known asset names.
            subprocess.run(["gh", "release", "upload", ref, "--repo", repo, "--clobber", asset, checksum], check=True)
            existing = api(f"repos/{repo}/git/ref/tags/{ref}", "--jq", ".object.sha")
            if existing != commit:
                api(f"repos/{repo}/git/refs/tags/{ref}", "-X", "PATCH", "-f", f"sha={commit}", "-F", "force=true")
            subprocess.run(["gh", "release", "edit", ref, "--draft=false", *flags], check=True)
        else:
            subprocess.run(["gh", "release", "create", ref, "--target", commit, *flags, asset, checksum], check=True)
    result = published(repo, tag)
    if not complete(result, sha) or result["prerelease"] != nightly:
        raise RuntimeError("Release is incomplete")
    uploaded = next(a for a in result["assets"] if a["name"] == name)
    if uploaded.get("digest") != "sha256:" + digest:
        raise RuntimeError("Release digest mismatch")
    print(uploaded["browser_download_url"])
    if "GITHUB_STEP_SUMMARY" in os.environ:
        with open(os.environ["GITHUB_STEP_SUMMARY"], "a") as summary:
            print(f"[{title}]({uploaded['browser_download_url']})", file=summary)


if __name__ == "__main__":
    publish(sys.argv[1], sys.argv[2])
