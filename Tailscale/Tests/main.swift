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
