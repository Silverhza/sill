#!/usr/bin/env python3
"""Assemble a disposable iOS project. No changes to the upstream checkout."""
from pathlib import Path
import plistlib
import shutil
import subprocess

overlay = Path(__file__).resolve().parent
root = overlay.parent
work = root / ".build" / "tailscale" / "source"
app = work / "iOSClient"


def replace(text, anchor, new, count=1):
    if text.count(anchor) != count:
        raise SystemExit(f"Upstream changed the Xcode project. Check the hook for {anchor!r}")
    return text.replace(anchor, new)


def configure():
    project = app / "Sill.xcodeproj" / "project.pbxproj"
    text = project.read_text()
    # Register a sibling of RemoteConnector in the main app only, never SillWidgets.
    lines = [line for line in text.splitlines(True) if "/* RemoteConnector.swift" in line]
    if len(lines) != 4:
        raise SystemExit("Expected four RemoteConnector.swift entries in the Xcode project")
    for line in lines:
        sibling = line.replace("RemoteConnector.swift", "SillTailscale.swift")
        sibling = sibling.replace("A1000001000000000000A018", "B0B31000000000000000A018")
        sibling = sibling.replace("A1000001000000000000F018", "B0B31000000000000000F018")
        if "B0B31000" not in sibling:
            raise SystemExit("Check RemoteConnector.swift project IDs")
        text = replace(text, line, line + sibling)
    text = replace(text, "CODE_SIGN_ENTITLEMENTS = Sill.entitlements;",
                   'CODE_SIGN_ENTITLEMENTS = Sill.entitlements;\n'
                   '\t\t\t\tSWIFT_OBJC_BRIDGING_HEADER = "libSillTS.h";', 2)
    text = replace(text, '"-Wl,-stack_size,0x1000000",',
                   '"-Wl,-stack_size,0x1000000",\n'
                   '\t\t\t\t\t"$(SRCROOT)/libSillTS.a",\n'
                   '\t\t\t\t\t"-lresolv", "-framework", "SystemConfiguration",', 2)
    project.write_text(text)
    # The upstream declaration describes the original Apple-only crypto stack.
    for name in ["Info.plist", "Info-Debug.plist"]:
        path = app / name
        info = plistlib.loads(path.read_bytes())
        info.pop("ITSAppUsesNonExemptEncryption", None)
        path.write_bytes(plistlib.dumps(info, sort_keys=False))


if __name__ == "__main__":
    if work.exists():
        shutil.rmtree(work)
    work.mkdir(parents=True)
    shutil.copy2(root / "Package.swift", work)
    for folder in ["Sources", "Packaging", "iOSClient"]:
        shutil.copytree(root / folder, work / folder, symlinks=True,
                        ignore=shutil.ignore_patterns("xcuserdata", "DerivedData", ".build"))
    # git apply, inside a repository, would otherwise scope the patch to the
    # checkout. Supply the generated directory relative to the repository root.
    subprocess.run(["git", "apply", "--directory=" + str(work.relative_to(root)),
                    str(overlay / "Integration.patch")], cwd=root, check=True)
    shutil.copy2(overlay / "SillTailscale.swift", app)
    configure()
    print(f"Prepared {app}")
