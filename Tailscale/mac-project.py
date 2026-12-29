#!/usr/bin/env python3
"""Assemble the Mac package in build output, never in upstream's source tree."""
import json
from pathlib import Path
import re
import shutil
import subprocess
import sys


def stage():
    overlay = Path(__file__).resolve().parent
    root = overlay.parent
    work = root / ".build/ts-mac"
    src = work / "source"
    src.mkdir(parents=True, exist_ok=True)
    for folder in ("Sources", "Packaging"):
        if (src / folder).exists():
            shutil.rmtree(src / folder)
        shutil.copytree(root / folder, src / folder, symlinks=True,
                        ignore=shutil.ignore_patterns("*.provisionprofile", ".DS_Store"))
    for file in ("Scripts/make-app.sh", "design/AppIcon.svg"):
        (src / file).parent.mkdir(exist_ok=True)
        shutil.copy2(root / file, src / file)
    module = src / "Sources/SillTS"
    module.mkdir()
    shutil.copy2(work / "arm64/libSillTS.h", module)
    shutil.copy2(work / "libSillTS.a", module)
    (module / "module.modulemap").write_text('module SillTS { header "libSillTS.h" export * }\n')

    package = (root / "Package.swift").read_text()
    target = r'\.executableTarget\(name: "SillMenuBar", dependencies: \[([^\]\n]+)\]\)'
    hook = r'''.systemLibrary(name: "SillTS", path: "Sources/SillTS"),
        .executableTarget(name: "SillMenuBar", dependencies: [\g<1>, "SillTS"],
                          linkerSettings: [
                              .unsafeFlags(["-L", PATH_TO_ARCHIVE]),
                              .linkedLibrary("SillTS"), .linkedLibrary("resolv"),
                              .linkedFramework("SystemConfiguration"),
                              .linkedFramework("Security"), .linkedFramework("CoreFoundation")
                          ])'''
    package, count = re.subn(target, hook, package)
    if count != 1:
        raise SystemExit("Review the SillMenuBar package after an upstream change")
    (src / "Package.swift").write_text(package.replace("PATH_TO_ARCHIVE", json.dumps(str(module), ensure_ascii=False)))
    for component in ("Mac", "Updates"):
        subprocess.run([sys.executable, overlay / component / "prepare.py", src], check=True)


if __name__ == "__main__":
    stage()
