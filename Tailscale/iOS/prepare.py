"""Attach the iOS LAN preference and handoff only in the disposable project."""
from pathlib import Path
import sys

here = Path(__file__).resolve().parent


def hook(text, anchor, replacement):
    if text.count(anchor) != 1:
        raise SystemExit(f"Review iOS LAN selection after an upstream change: {anchor!r}")
    return text.replace(anchor, replacement)


def stage(app):
    if app.resolve() != (here.parents[1] / ".build/tailscale/source/iOSClient").resolve():
        raise SystemExit("LAN routing must be staged in the isolated iOS project")
    client = app / "StreamClient.swift"
    remote = app / "StreamClient+Remote.swift"
    c = client.read_text()
    r = remote.read_text()
    # Upstream nightly remembers the active window already. The stable build
    # has the same resumeSource mechanism but no reconnect-time snapshot.
    needs_resume = "var watchedAtLoss: StreamSource?" not in c
    fields = "        var lostLAN = false\n"
    if needs_resume:
        fields += "        var lanSource: StreamSource?\n"
        method = "    func sessionConnected(reconnected: Bool) {"
        c = hook(c, method, method + "\n        if reconnected, let source = reconnect?.lanSource { resumeSource = source }")
    c = hook(c, "    struct Reconnect {\n", "    struct Reconnect {\n" + fields)

    c = hook(c, "    struct Session {\n", "    struct Session {\n        var lanTapListing: Double? = nil\n")
    tapped = "session = Session(route: peerToPeer ? .direct : .network, macID: macID, bonjourName: bonjourName, home: trust, row: row,\n                          endpoint: endpoint)"
    c = hook(c, tapped, tapped + "\n        session?.lanTapListing = bonjourName.flatMap { sightings.since[$0] }")
    timeout = "                self.tearDown(status: DiscoveryPolicy.HomeCopy.noAnswer(mac: name))"
    c = hook(c, timeout, "                if self.recoverTimedOutLAN() { return }\n" + timeout)

    # Retain all the original address validation, typed/remembered flags,
    # port overrides and deduplication before partitioning by transport.
    r = hook(r, "static func localIPv4Networks()", "static func localIPv4Networks(lanOnly: Bool = false)")
    guard = "            let i = entry.pointee\n            guard let addr = i.ifa_addr,"
    r = hook(r, guard, """            let i = entry.pointee
            if lanOnly && !LANFirst.isLANInterface(String(cString: i.ifa_name)) { continue }
            guard let addr = i.ifa_addr,""")
    r = hook(r, "func dialSaved(_ macID: String, why: DialReason)",
             "func dialSaved(_ macID: String, why: DialReason, failover: Bool = false)")
    r = hook(r, "let candidates = RemoteDialPolicy.order(mac.", "let ordered = RemoteDialPolicy.order(mac.")
    end = "lastWorked: mac.lastWorked,\n                                                localIPv4: Self.localIPv4Networks())"
    r = hook(r, end, end + """
        let intent: LANFirst.Intent = failover ? .failover : (why == .connectRemotely ? .remote : .automatic)
        let candidates = lanCandidates(ordered, intent: intent)""")
    # QR pairing stays serialized and pinned. Typed single addresses are untouched.
    pair = "        startPairing(candidates: candidates, pin: link.fingerprint,"
    r = hook(r, pair, "        startPairing(candidates: lanCandidates(candidates, intent: .automatic), pin: link.fingerprint,")

    loss = "        tearDown(status: outcome.text)\n        reconnect = outcome.reconnect ? lostReconnect(session: s, saved: saved, name: name, remoteAllowed: outcome.remoteAllowed,"
    before = "        let lostLAN = goodbye == nil && (end == nil || end == .noWindowList) && lossOfPairedLAN(s, saved: saved, error: error)\n        let failedLANTap = lostLAN && !connected\n"
    if needs_resume:
        before += "        let lanSource: StreamSource? = lostLAN && active != .none ? active : nil\n"
    r = hook(r, loss, before + loss)
    created = "afterQuit: goodbye?.reason == Goodbye.quit) : nil"
    after = "\n        reconnect?.lostLAN = lostLAN\n        if failedLANTap { self.recordFailedLANTap(s) }"
    if needs_resume:
        after += "\n        reconnect?.lanSource = lanSource"
    r = hook(r, created, created + after)

    # This point is after Sill's trust checks and the per-listing dial reset.
    # Keep the original cable/Direct Wireless logic and skip stale Bonjour
    # records only during eligible reconnects, never a user-initiated dial.
    row = "                let line = DiscoveryPolicy.reconnectLine(mac: r.name, failed: r.rowDials, direct: mac.direct)"
    r = hook(r, row, """                if !mac.direct, mac.wired == nil,
                   let result = tryLANFallback(r, now: now, inFlight: dialingAutomatically, listed: true) {
                    return result
                }
""" + row)
    wake = "        var wake = choice.recheckAt"
    r = hook(r, wake, """        if network == nil, direct == nil,
           let result = tryLANFallback(r, now: now, inFlight: dialingAutomatically, listed: false) {
            return result
        }
""" + wake)
    bridge = app / "SillTailscale.swift"
    bridge.write_text(bridge.read_text() + "\n" + (here / "LANFirst.swift").read_text())
    remote.write_text(r + "\n" + (here / "StreamClient+LAN.swift").read_text())
    client.write_text(c)


if __name__ == "__main__":
    stage(Path(sys.argv[1]))
