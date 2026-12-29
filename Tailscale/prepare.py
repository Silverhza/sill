#!/usr/bin/env python3
"""Assemble a disposable iOS project. No changes to the upstream checkout."""
from pathlib import Path
import plistlib
import shutil
import subprocess
import sys

overlay = Path(__file__).resolve().parent
root = overlay.parent
work = root / ".build" / "tailscale" / "source"
app = work / "iOSClient"


def replace(text, anchor, new, count=1):
    if text.count(anchor) != count:
        raise SystemExit(f"Upstream changed. Check the iOS hook for {anchor!r}")
    return text.replace(anchor, new)


def integrate():
    view = app / "ContentView.swift"
    text = replace(view.read_text(), "            client.startRemote()",
                   "            _ = SillTailscale.shared\n            client.startRemote()")
    text = replace(text, "        Button(action: unfold) {",
                   "        TailscaleSettingsRow()\n        Button(action: unfold) {")
    view.write_text(text)

    # Both pairing and sessions use this one dial site. Preserve the upstream
    # TLS parameter builder, including any diagnostic wrappers around it.
    connector = app / "RemoteConnector.swift"
    text = replace(connector.read_text(), "    private final class Attempt {", """    private final class Attempt {
        var embedded = false
        var usedTunnel: Bool? {
            embedded ? true : connection.currentPath.map { $0.usesInterfaceType(.other) }
        }""")
    text = replace(text, "        let connection = NWConnection(host: NWEndpoint.Host(candidate.host), port: port,", """        guard let route = TailscaleRoute.resolve(candidate.host, port: port) else {
            results.append((.noAnswer, candidate))
            startNext()
            return
        }
        let connection = NWConnection(host: route.host, port: route.port,""")
    text = replace(text, "        attempts.append(attempt)",
                   "        attempt.embedded = route.embedded\n        attempts.append(attempt)")
    text = replace(text, "            onWinner?(Winner(connection: c, candidate: attempt.candidate,", """            var winner = attempt.candidate
            if attempt.embedded {
                winner.kind = MacAddress.vpn
                winner.via = "Tailscale"
            }
            onWinner?(Winner(connection: c, candidate: winner,""")
    text = replace(text, "usedTunnel: c.currentPath?.usesInterfaceType(.other)", "usedTunnel: attempt.usedTunnel")
    for obj in ("attempt", "a"):
        text = replace(text, obj + ".connection.currentPath.map { $0.usesInterfaceType(.other) }",
                       obj + ".usedTunnel")

    # Dial reports were added after 0.7.0. The OS sees only our loopback leg.
    report = app / "DialReport.swift"
    if report.exists():
        text = replace(text, "way: attempt.connection.currentPath.map(Self.way)",
                       'way: attempt.embedded ? DialReport.Way(tunnel: true, names: ["tsnet"]) : attempt.connection.currentPath.map(Self.way)')
        report.write_text(replace(report.read_text(), 'if way.tunnel { return "through your VPN" }',
                                  'if way.names == ["tsnet"] { return "through in-app Tailscale" }\n'
                                  '        if way.tunnel { return "through your VPN" }'))
    connector.write_text(text)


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
    bundle = "PRODUCT_BUNDLE_IDENTIFIER = me.saffer.sill;"
    bridge = 'SWIFT_OBJC_BRIDGING_HEADER = "libSillTS.h";'
    flags = '"$(SRCROOT)/libSillTS.a", "-lresolv", "-framework", "SystemConfiguration",'
    # Newer Sill versions already set additional stack size flags.
    if "OTHER_LDFLAGS =" in text:
        text = replace(text, "OTHER_LDFLAGS = (", "OTHER_LDFLAGS = (\n\t\t\t\t\t" + flags, 2)
    else:
        bridge += '\n\t\t\t\tOTHER_LDFLAGS = ("$(inherited)", ' + flags + ');'
    text = replace(text, bundle, bundle + "\n\t\t\t\t" + bridge, 2)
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
    shutil.copy2(overlay / "SillTailscale.swift", app)
    integrate()
    for script in ("prepare.py", "wifi_return.py", "route_display.py"):
        subprocess.run([sys.executable, overlay / "iOS" / script, app], check=True)
    configure()
    print(f"Prepared {app}")
