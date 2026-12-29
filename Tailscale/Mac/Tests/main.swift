import Foundation

func SillTSStart(_ path: UnsafeMutablePointer<CChar>) -> Int32 { fatalError() }
func SillTSGate(_ port: Int32) { fatalError() }
func SillTSListen(_ port: Int32) -> Int32 { fatalError() }
func SillTSStatus() -> UnsafeMutablePointer<CChar>? { fatalError() }
func SillTSUnlisten() { fatalError() }
func SillTSStop() { fatalError() }

package final class RemoteAccess {
    enum Listener { case off, listening(Int) }
    var listenerState = Listener.off { didSet { tailnetPortChanged() } }
    var identity: Int? = 1
    var remoteAccess = false { didSet { tailnetPortChanged() } }
    var remotePort = 7455 { didSet { tailnetPortChanged() } }
    var broadcasts = 0
    func publish() {}
    func broadcastIfChanged() { broadcasts += 1 }
    // HOOK
    func addresses(_ input: AddressList.Input) -> [MacAddress] {
        // ADDRESSES
    }
}

let login = "https://login.tailscale.com/a/example"
precondition(MacTailscale.Status(state: "NeedsLogin", authURL: login).login?.absoluteString == login)
for value in ["http://login.tailscale.com", "https://login.tailscale.com.example.org",
              "https://login.tailscale.com@other.example", "https://user@login.tailscale.com"] {
    precondition(MacTailscale.Status(state: "NeedsLogin", authURL: value).login == nil)
}
let status = try JSONDecoder().decode(MacTailscale.Status.self, from: Data("""
    {"state":"Running","listenPort":7455,"ip":"100.64.0.1","ipv6":"fd7a:115c:a1e0::1","dnsName":"sill-mac.test.ts.net"}
    """.utf8))
precondition(status.advertised(on: nil).isEmpty && status.advertised(on: 7456).isEmpty)
let hosts = status.advertised(on: 7455)
precondition(hosts.map(\.host) == ["sill-mac.test.ts.net", "100.64.0.1", "fd7a:115c:a1e0::1"])
precondition(hosts.allSatisfy { $0.kind == MacAddress.vpn })
let mac = RemoteAccess()
var port: Int?
mac.onTailnetPort = { port = $0 }
var lan = AddressList.Input()
lan.services = [.init(id: "a", name: "Wi-Fi", interface: "en0", ipv4: ["192.168.1.2"], ipv6: [])]
mac.listenerState = .listening(7455)
precondition(port == nil)   // Pairing can open a listener while Remote Access is off.
mac.remoteAccess = true
precondition(port == 7455)
mac.announceTailnet(hosts, on: port)
mac.announceTailnet(hosts, on: port)
precondition(mac.broadcasts == 1)
precondition(mac.addresses(lan) == hosts + AddressList.build(lan))
mac.remotePort = 7456
mac.announceTailnet(hosts, on: 7455) // A delayed poll cannot restore the old route.
precondition(port == nil && mac.addresses(lan) == AddressList.build(lan))
mac.listenerState = .listening(7456)
precondition(port == 7456)
mac.remoteAccess = false
precondition(port == nil)

let origin = OriginPolicy.atRemoteDoor(.loopback, remote: "127.0.0.1", interfaces: .init())
precondition(origin == .relay && AwayPolicy.isAway(remoteDoor: true, origin: origin))
precondition(DoorPolicy.admitsBeforeStart(.remote, origin: origin, internetAccess: false))
precondition(!DoorPolicy.admitsBeforeStart(.remote, origin: .internet, internetAccess: false))
var trust = DoorPolicy.Trust(remoteAccess: true)
precondition(!DoorPolicy.trusts(.remote, alpn: RemoteTLS.sessionALPN, trust))
precondition(!DoorPolicy.trusts(.remote, alpn: RemoteTLS.pairingALPN, trust))
trust.paired = true
precondition(DoorPolicy.trusts(.remote, alpn: RemoteTLS.sessionALPN, trust))
trust.hasKey = false
precondition(!DoorPolicy.trusts(.remote, alpn: RemoteTLS.sessionALPN, trust))
print("Passed Mac Tailscale port, address, sign-in and Sill admission checks")

var bridgeProxy: (String, Int32)?
var bridgeAccepts = true
func SillTSSetDERPProxy(_ address: UnsafeMutablePointer<CChar>, _ port: Int32) -> Int32 {
    bridgeProxy = (String(cString: address), port)
    return bridgeAccepts ? 1 : 0
}
var bridgeAttempt: String?
func SillTSDERPStatus() -> UnsafeMutablePointer<CChar>? {
    bridgeAttempt.flatMap { strdup($0) }
}

func testDERPProxy() {
    let domain = "SillProxyTest-\(UUID().uuidString)"
    let prefs = UserDefaults(suiteName: domain)!
    defer { prefs.removePersistentDomain(forName: domain) }
    let initial = MacDERPProxy.load(from: prefs, domain: domain)
    precondition(initial.enabled && initial.host == "127.0.0.1" && initial.port == 7897)
    precondition(initial.configureBridge() && bridgeProxy! == ("127.0.0.1", 7897))

    for host in ["", "http://proxy.test", "https://proxy.test", "clash:7897", "u:p@proxy", "[::1]:80",
                 "1.2.3", "bad..host", "proxy/path", "proxy?query", "one two", "a\u{0}b", "10.0.0.256"] {
        precondition(MacDERPProxy(enabled: true, host: host, port: "7897") == nil, host)
    }
    for port in ["", "0", "-1", "+80", "65536", "1 2", "abc", "７８９７"] {
        precondition(MacDERPProxy(enabled: true, host: "localhost", port: port) == nil, port)
    }
    for host in ["proxy.lan", "localhost", "192.168.1.1", "2001:db8::1", "[::1]"] {
        let proxy = MacDERPProxy(enabled: true, host: host, port: "65535")!
        precondition(proxy.configureBridge())
        precondition(bridgeProxy! == (host == "[::1]" ? "::1" : host, 65535))
        proxy.save(to: prefs)
        precondition(MacDERPProxy.load(from: prefs, domain: domain) == proxy)
    }
    let disabled = MacDERPProxy(enabled: false, host: "proxy.example", port: "1")!
    disabled.save(to: prefs)
    precondition(MacDERPProxy.load(from: prefs, domain: domain) == disabled)
    precondition(disabled.configureBridge() && bridgeProxy! == ("proxy.example", 0))
    prefs.set(["host": "invalid://host", "enabled": true, "port": 0], forKey: MacDERPProxy.preference)
    precondition(!MacDERPProxy.load(from: prefs, domain: domain).enabled)
    bridgeAccepts = false
    precondition(!initial.configureBridge())
    precondition(MacDERPProxy.Attempt.read() == .unknown)
    for attempt in ["disabled", "waiting", "proxy", "fallback"] {
        bridgeAttempt = attempt
        precondition(MacDERPProxy.Attempt.read().rawValue == attempt)
    }
    bridgeAttempt = "unexpected"
    precondition(MacDERPProxy.Attempt.read() == .unknown)
}
testDERPProxy()
print("Passed Mac DERP proxy validation, storage and bridge checks")
