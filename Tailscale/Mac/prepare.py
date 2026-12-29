#!/usr/bin/env python3
"""Attach the private tsnet node to a staged SillMenuBar build."""
from pathlib import Path
import shutil
import sys


def replace(text, needle, replacement):
    if text.count(needle) != 1:
        raise SystemExit(f"Review the Mac Tailscale hook after an upstream change: {needle!r}")
    return text.replace(needle, replacement)


# The remote door, never a pairing-only window or the home door, owns this port.
# Sill already admits a remote-door loopback connection as a relay and applies
# away policy to it. Only add reachability data, never touch Sill's trust list.
HOOK = """
    private var tailnetAddresses: [MacAddress] = []
    private var tailnetPort: Int? {
        guard identity != nil, remoteAccess, case .listening(let port) = listenerState,
              port == remotePort, (1024...65535).contains(port) else { return nil }
        return port
    }

    package var onTailnetPort: ((Int?) -> Void)? {
        didSet { tailnetPortChanged() }
    }

    private func tailnetPortChanged() {
        let port = tailnetPort
        if port == nil { tailnetAddresses = [] }
        onTailnetPort?(port)
    }

    package func announceTailnet(_ list: [MacAddress], on port: Int?) {
        guard port == tailnetPort, list != tailnetAddresses else { return }
        tailnetAddresses = list
        publish()
        broadcastIfChanged()
    }
"""

ADDRESSES = """        let usual = AddressList.build(input)
        guard tailnetPort != nil, !tailnetAddresses.isEmpty else { return usual }
        // The first few also go into the QR link. Preserve the regular list
        // and its port overrides, deduplicating only identical destinations.
        let rest = usual.filter { address in
            !tailnetAddresses.contains {
                $0.host.lowercased() == address.host.lowercased() && ($0.port ?? remotePort) == (address.port ?? remotePort)
            }
        }
        return Array((tailnetAddresses + rest).prefix(AddressList.maxCount))"""


def prepare(root):
    here = Path(__file__).resolve().parent
    if root == here.parent.parent:
        raise SystemExit("Use a disposable build directory")
    host = root / "Sources/SillHost"
    app = root / "Sources/SillMenuBar"
    changes = {}
    for name, marker, addition in [
        ("AppModel", "                coordinator = c",
         "\n                if !synthetic { MacTailscale.shared.attach(remote) }"),
        ("AppDelegate", "    private func quit() -> NSApplication.TerminateReply {",
         "\n        MacTailscale.shared.shutdown()"),
        ("RemoteAccessPane", "            if on { addresses }",
         "\n            MacTailscaleSection(remoteAccess: on)"),
    ]:
        file = app / f"{name}.swift"
        changes[file] = replace(file.read_text(), marker, marker + addition)
    remote = host / "RemoteAccess.swift"
    text = remote.read_text()
    marker = "    private var listenerState = RemoteStatus.Listener.off"
    text = replace(text, marker, marker + "\n" + HOOK)
    # Revoke the old port before the server asynchronously releases its socket.
    # A new port is eligible only once the host reports that it owns the socket.
    for marker in ("        remotePort = config.remotePort", "        listenerState = state"):
        text = replace(text, marker, marker + "\n        tailnetPortChanged()")
    changes[remote] = replace(text, "        return AddressList.build(input)", ADDRESSES)
    targets = [app / "MacTailscale.swift", app / "MacDERPProxy.swift"]
    for target in targets:
        if target.exists():
            raise SystemExit(f"Refusing to replace {target}")
    for file, text in changes.items():
        file.write_text(text)
    for target in targets:
        shutil.copy2(here / target.name, target)


if __name__ == "__main__":
    prepare(Path(sys.argv[1]).resolve())
