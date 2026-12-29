"""Reuse the upstream make-before-break path for a signed LAN IP."""
from pathlib import Path
import sys

here = Path(__file__).resolve().parent


def hook(text, anchor, replacement):
    if text.count(anchor) != 1:
        raise SystemExit(f"Review Wi-Fi return hook after upstream change: {anchor!r}")
    return text.replace(anchor, replacement)


def stage(app):
    if app.resolve() != (here.parents[1] / ".build/tailscale/source/iOSClient").resolve():
        raise SystemExit("Use the isolated iOS project")
    client = app / "StreamClient.swift"
    remote = app / "StreamClient+Remote.swift"
    c, r = client.read_text(), remote.read_text()
    r = hook(r, "guard let self, signature != self.pathSignature else { return }",
             """guard let self else { return }
                self.sillWiFiChanged(path)
                guard signature != self.pathSignature else { return }""")
    r = hook(r, "localIPv4Networks(lanOnly: Bool = false)",
             "localIPv4Networks(lanOnly: Bool = false, interfaces: Set<String>? = nil)")
    marker = "            if lanOnly && !LANFirst.isLANInterface(String(cString: i.ifa_name)) { continue }"
    r = hook(r, marker, marker + """
            if let interfaces, !interfaces.contains(String(cString: i.ifa_name)) { continue }""")
    r = hook(r, "if first { moveHomeIfListed() }", "if first || sillUsingTailnet { moveHomeIfListed() }")

    c = hook(c, "    private var homeMoveName: String?",
             "    private var sillReturn = WiFiReturn()\n    private var homeMoveName: String?")
    c = hook(c, "    private func resetHomeMove() {",
             "    private func resetHomeMove() {\n        sillReturn = WiFiReturn()")
    c = hook(c, "        session = s\n", """        session = s
        if sillUsingTailnet { sillObserveWiFi(pathMonitor?.currentPath) }
""")
    c = hook(c, "s.route.isRemote, s.why != .connectRemotely, sessionListed",
             "s.route.isRemote, sillMayMoveHome(s), sessionListed")
    marker = "        appInForeground = running"
    c = hook(c, marker, marker + "\n        if running, sillUsingTailnet { moveHomeIfListed() }")
    # A late viability change on the old loopback socket must not mark the
    # new local connection as broken while its handover fence drains.
    marker = """        c.viabilityUpdateHandler = { [weak self] viable in
            guard let self else { return }
            self.unviableSince = viable"""
    c = hook(c, marker, """        c.viabilityUpdateHandler = { [weak self, weak c] viable in
            guard let self, let c, self.connection === c else { return }
            self.unviableSince = viable""")
    pick = "let mac = rows.first(where: { $0.id == pick.id }) else { return }"
    c = hook(c, pick, pick.replace("return }", "sillTryWiFi(saved); return }"))
    # A stale advertisement may still be listed after an unsuccessful dial.
    decision = "        let decision = DiscoveryPolicy.moveHome(listedSince: listing, lastAttempt: lastHomeMove, failures: failures, now: now)"
    c = hook(c, decision, decision + """
        if !decision.move, listing == nil || failures > 0 {
            sillTryWiFi(saved)
            if moving != nil || homeMoveCheck != nil { return }
        }""")
    # Keep Sill's TLS options, launchID, signed MacInfo freshness and fence.
    # Only the address fallback is scoped to the physical Wi-Fi interface.
    c = hook(c, "        let c = NWConnection(to: endpoint, using: moveParameters(kind, refused: refused))", """        let params = moveParameters(kind, refused: refused)
        let wifiAddress = kind == .fromRemote && sillReturn.candidate != nil
        if wifiAddress { params.requiredInterfaceType = .wifi }
        let c = NWConnection(to: endpoint, using: params)""")
    c = hook(c, "        followRoute(of: c)   // from the hand-over on", """        if wifiAddress {
            c.viabilityUpdateHandler = { [weak self, weak c] viable in
                guard let self, let c, self.connection === c else { return }
                self.unviableSince = viable ? nil : (self.unviableSince ?? CACurrentMediaTime())
            }
        } else {
            followRoute(of: c)
        }""")
    marker = "            let why: String?"
    c = hook(c, marker, "            guard sillCheckWiFiMove(c) else { c.cancel(); return }\n" + marker)
    for n in (8, 12):
        marker = "\n" + " " * n + "if let row = homeMoveRow { homeMoveRows.refused.insert(row.id) }"
        c = hook(c, marker, marker + " else { sillReturn.refuse() }")
    marker = "        let reconnected = sessionDead\n"
    c = hook(c, marker, marker + "        let wifiAddress = kind == .fromRemote ? sillReturn.candidate : nil\n")
    start = c.index("    private func finishMove(")
    body, tail = c[:start], c[start:]
    marker = "        if kind == .fromRemote {\n"
    clear_report = "            session?.dial = nil\n" if (app / "DialReport.swift").exists() else ""
    tail = hook(tail, marker, """        if let wifiAddress {
""" + clear_report + """            sillFinishWiFi(wifiAddress, on: c)
        } else if kind == .fromRemote {
            if session?.why == .connectRemotely { session?.why = .automatic }
            sillReturn = WiFiReturn()
""")
    tail = hook(tail, "        session?.route = .network\n",
                "        if wifiAddress == nil { session?.route = .network }\n")
    tail = hook(tail, "        setRoute(from: c.currentPath, fresh: true)   // the new connection's, which carries the session now",
                "        if wifiAddress == nil { setRoute(from: c.currentPath, fresh: true) }")
    tail = hook(tail, "            self.startMeasuring(c, remote: false)\n",
                "            self.startMeasuring(c, remote: wifiAddress != nil)\n")
    marker = "            homeInfo.moveEnded()\n            moveHomeIfListed()"
    tail = hook(tail, marker, "            sillReturn.failed(now: ProcessInfo.processInfo.systemUptime)\n" + marker)
    c = body + tail

    bridge = app / "SillTailscale.swift"
    bridge.write_text(bridge.read_text() + "\n" + (here / "WiFiReturn.swift").read_text())
    client.write_text(c + "\n" + (here / "StreamClient+WiFiReturn.swift").read_text())
    remote.write_text(r)


if __name__ == "__main__":
    stage(Path(sys.argv[1]))
