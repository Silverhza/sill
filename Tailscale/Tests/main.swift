import Foundation
import Network
import SwiftUI

// The actual SillTailscale.swift compiles unchanged with these UI stand-ins.
enum Palette {
    static let accent = Color.blue
    static let muted = Color.gray
}
enum TestTitleMode { case inline }
extension View {
    func navigationBarTitleDisplayMode(_ mode: TestTitleMode) -> Self { self }
}

// The bridge records the exact destination. The smoke test never starts a node.
func SillTSStart(_ path: UnsafeMutablePointer<CChar>) -> Int32 { fatalError() }
func SillTSStop() { fatalError() }
func SillTSStatus() -> UnsafeMutablePointer<CChar>? { fatalError() }
var forwarded: [(String, Int32)] = []
var localPort: Int32 = 51900
func SillTSForward(_ host: UnsafeMutablePointer<CChar>, _ port: Int32) -> Int32 {
    forwarded.append((String(cString: host), port))
    return localPort
}

let tailscale = ["100.64.0.1", "100.127.255.254", "FD7A:115C:A1E0::1",
                 "mac.example.ts.net", "MAC.example.TS.NET."]
let regular = ["100.63.255.255", "100.128.0.0", "fd7a:115c:a1e1::1", "192.168.1.4",
               "127.0.0.1", "mac.local", "mac.ts.net.example", "mac.example.com"]
let remotePort: NWEndpoint.Port = 8134
for enabled in [false, true] {
    // This process only. No writes to the app's stored preferences.
    UserDefaults.standard.setVolatileDomain([TailscaleRoute.preference: enabled],
                                            forName: UserDefaults.argumentDomain)
    for host in tailscale + regular {
        forwarded.removeAll()
        let expected = tailscale.contains(host)
        precondition(RemoteDialPolicy.isVPNAddress(host) == expected, "Upstream classification: \(host)")
        let route = TailscaleRoute.resolve(host, port: remotePort)!
        if enabled && expected {
            precondition(route.embedded && route.host == "127.0.0.1" && route.port == 51900, host)
            precondition(forwarded.count == 1 && forwarded[0] == (host, 8134), host)
        } else {
            precondition(!route.embedded && route.host == NWEndpoint.Host(host) && route.port == remotePort, host)
            precondition(forwarded.isEmpty, host)
        }
    }
}
for invalid: Int32 in [-1, 0, 65536] {
    localPort = invalid
    precondition(TailscaleRoute.resolve(tailscale[0], port: remotePort) == nil, "Unexpected fallback")
}

let login = "https://login.tailscale.com/a/example"
let status = try JSONDecoder().decode(SillTailscale.Status.self, from: Data("""
    {"state":"NeedsLogin","authURL":"\(login)"}
    """.utf8))
precondition(status.login?.absoluteString == login)
precondition(SillTailscale.Status(state: "Running", authURL: login).login == nil)
precondition(SillTailscale.Status(state: "NeedsLogin").login == nil)
for url in ["http://login.tailscale.com/a/example", "https://login.tailscale.com.example.org/a",
            "https://user:pass@login.tailscale.com/a", "https://login.tailscale.com:8443/a",
            "sill://pair", "https://login.tailscale.com@example.org/a"] {
    precondition(SillTailscale.Status(state: "NeedsLogin", authURL: url).login == nil, url)
}
print("Passed Tailscale routing, bridge failure and login URL checks")

// Apply our policy to the real upstream ordering on both release lines.
// VPN last worked. The local address has its own port and must retain it.
let shared: [LANFirst.Network] = [([192, 168, 10, 80], 24)]
let lan = MacAddress(host: "192.168.10.23", port: 9455, kind: MacAddress.lan, via: "Wi-Fi")
let unrelated = MacAddress(host: "192.168.11.45", kind: MacAddress.lan, via: "Wi-Fi")
let ts = MacAddress(host: "mac.tail.ts.net", kind: MacAddress.vpn, via: "Tailscale")
let tsIPv4 = MacAddress(host: "100.77.2.2", kind: MacAddress.vpn, via: "Tailscale")
let original = RemoteDialPolicy.order([ts, unrelated, lan, lan], remembered: [tsIPv4], remotePort: 7455,
                                      lastWorked: "mac.tail.ts.net|7455", localIPv4: shared)
func routes(_ intent: LANFirst.Intent = .automatic, on networks: [LANFirst.Network] = shared,
            enabled: Bool = true, denied: Bool = false) -> [LANFirst.Candidate] {
    LANFirst.order(original, networks: networks, enabled: enabled, intent: intent, localDenied: denied)
}

let preferred = routes()
precondition(preferred.map(\.host) == [lan.host, ts.host, tsIPv4.host, unrelated.host])
precondition(preferred.first?.port == 9455 && preferred[2].remembered)
precondition(Set(preferred) == Set(original) && preferred.count == original.count)
precondition(routes(.remote).first?.host == ts.host)
precondition(routes(.failover).map(\.host) == [ts.host, tsIPv4.host])
precondition(routes(enabled: false) == original)
precondition(routes(denied: true).first?.host == ts.host)
precondition(routes(on: []).first?.host == ts.host)
precondition(routes(on: [([192, 168, 10, 80], 0)]).first?.host == ts.host)
precondition(routes(on: [([192, 168, 10, 192], 25)]).first?.host == ts.host)
precondition(routes(on: [([192, 168, 11, 24], 24)]).first?.host == unrelated.host)
precondition(routes(on: [([100, 77, 2, 90], 24)]).first?.host == ts.host)
let onlyLAN = original.filter { $0.kind == MacAddress.lan }
precondition(LANFirst.order(onlyLAN, networks: shared, enabled: true, intent: .automatic, localDenied: false) == onlyLAN)
for name in ["awdl0", "llw0", "lo0", "utun3", "pdp_ip0", "ipsec0", "en", "en5a"] {
    precondition(!LANFirst.isLANInterface(name))
}
precondition(LANFirst.isLANInterface("en0") && LANFirst.isLANInterface("en12"))

func recovery(lost: Bool = true, allowed: Bool = true, active: Bool = false,
              listed: Bool = true, cellular: Bool = false, failed: Bool = false,
              now: Double = 0, nextRemote: Double = 0, nextLocal: Double? = nil) -> LANFirst.Action {
    LANFirst.recovery(lostLAN: lost, eligible: allowed, inFlight: active, listed: listed,
                      cellularOnly: cellular, failedLocal: failed, now: now, nextRemote: nextRemote,
                      cutoff: 120, nextLocal: nextLocal)
}
precondition(recovery() == .normal)
precondition(recovery(lost: false, cellular: true) == .normal)
precondition(recovery(allowed: false, cellular: true) == .normal)
precondition(recovery(listed: false) == .dialTailnet)
precondition(recovery(cellular: true) == .dialTailnet)
precondition(recovery(failed: true) == .dialTailnet)
precondition(recovery(active: true, failed: true) == .waitForDial)
// A stale row survives a temporary loss of both Wi-Fi and Tailscale. The
// retry clock belongs to Sill, even if the same row continues to be listed.
for retry: Double in [2, 4, 8, 10] {
    precondition(recovery(cellular: true, nextRemote: retry, nextLocal: 0) == .recheck(retry))
    precondition(recovery(failed: true, nextRemote: retry) == .recheck(retry))
    precondition(recovery(failed: true, now: retry, nextRemote: retry) == .dialTailnet)
    precondition(recovery(active: true, failed: true, now: retry, nextRemote: retry) == .waitForDial)
}
// A renewed listing or a Wi-Fi path back during remote backoff gets its
// local attempt. A new remote attempt cannot cross the original cutoff.
precondition(recovery(now: 3, nextRemote: 9) == .normal)
precondition(recovery(failed: true, now: 3, nextRemote: 9, nextLocal: 5) == .recheck(5))
precondition(recovery(failed: true, now: 5, nextRemote: 9, nextLocal: 5) == .normal)
precondition(recovery(listed: false, now: 119, nextRemote: 125) == .recheck(120))
precondition(recovery(cellular: true, now: 120) == .normal)
precondition(recovery(failed: true, now: 121) == .normal)
precondition(recovery(active: true, failed: true, now: 121) == .waitForDial)
print("Passed LAN preference, explicit remote choice and automatic Tailscale recovery")

// A cellular session may come home, even if it was started explicitly.
// A deliberate remote test on Wi-Fi lasts for that network only.
var returning = WiFiReturn()
returning.observe(nil, explicit: true, now: 5)
precondition(!returning.canReturn)
returning.observe("en0-A", explicit: true, now: 7)
returning.observe("en0-A", explicit: true, now: 8)
precondition(returning.canReturn && returning.due == 9)
var manual = WiFiReturn()
manual.observe("en0-A", explicit: true, now: 5)
manual.observe("en0-A", explicit: true, now: 11)
precondition(!manual.canReturn)
manual.observe(nil, explicit: true, now: 12)
manual.observe("en0-A", explicit: true, now: 14)
precondition(manual.canReturn && manual.due == 16)

func wifiTarget(_ addresses: [MacAddress], port: Int = 7455, attempt: Int = 0) -> RemoteDialPolicy.Candidate? {
    WiFiReturn.target(addresses, port: port, networks: shared, attempt: attempt)
}
let alternate = MacAddress(host: "192.168.10.29", kind: MacAddress.lan, via: "Ethernet")
let invalid = [unrelated, ts, tsIPv4, MacAddress(host: "192.168.10.80", kind: MacAddress.lan, via: "test"),
               MacAddress(host: "192.168.10.22", port: 65536, kind: MacAddress.lan, via: "test"),
               MacAddress(host: "192.168.10.24", kind: MacAddress.vpn, via: "test"),
               MacAddress(host: "localhost", kind: MacAddress.lan, via: "test")]
precondition(wifiTarget(invalid) == nil && wifiTarget([alternate], port: 0) == nil)
precondition(wifiTarget(invalid + [lan, alternate])?.port == 9455)
precondition(wifiTarget([lan, alternate], attempt: 1)?.port == 7455)
precondition(wifiTarget([lan, alternate], attempt: 2)?.host == lan.host)
precondition(WiFiReturn.target([lan], port: 7455, networks: [], attempt: 0) == nil)
for delay in [5, 10, 20, 40, 60, 60] {
    let start = returning.due
    returning.attempting(wifiTarget([lan, alternate], attempt: returning.failures)!)
    returning.failed(now: start)
    precondition(returning.candidate == nil && returning.due == start + Double(delay))
}
returning.observe("en0-B", explicit: false, now: 300)
precondition(returning.failures == 0 && returning.due == 302 && returning.canReturn)
print("Passed Wi-Fi return, manual override, address filtering, rotation and retry timing")

// A wrong identity suppresses only that address on that network. A late
// failure from the previous Wi-Fi cannot delay a new network's first attempt.
let firstWiFi = wifiTarget([lan])!
returning.attempting(firstWiFi)
returning.refuse()
precondition(WiFiReturn.target([lan], port: 7455, networks: shared, attempt: 0,
                               excluding: returning.refused) == nil)
precondition(WiFiReturn.target([lan, alternate], port: 7455, networks: shared, attempt: 0,
                               excluding: returning.refused)?.host == alternate.host)
returning.observe(nil, explicit: false, now: 302)
returning.observe("en0-C", explicit: false, now: 303)
returning.refuse()
returning.failed(now: 305)
precondition(returning.due == 305 && returning.failures == 0 && returning.refused.isEmpty)
for round in 0..<3 {
    let now = Double(round * 100)
    manual.observe(nil, explicit: false, now: now + 20)
    precondition(!manual.canReturn)
    manual.observe("en0-A", explicit: false, now: now + 40)
    precondition(manual.canReturn && manual.due == now + 42)
}
print("Passed refusal isolation and repeated cellular / Wi-Fi transitions")
