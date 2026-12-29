import Foundation
#if canImport(StreamProtocol)
import StreamProtocol
#endif

/// Policy for an enabled embedded node. Never synthesize a destination from
/// the subnet. Only the original signed, typed or remembered candidates dial.
enum LANFirst {
    typealias Candidate = RemoteDialPolicy.Candidate
    typealias Network = (address: [UInt8], prefix: Int)
    enum Intent { case automatic, remote, failover }

    static func isLANInterface(_ name: String) -> Bool {
        // Wi-Fi and wired Ethernet on iOS. Avoid cellular, point-to-point
        // VPNs, loopback and peer-to-peer interfaces such as awdl0.
        name.hasPrefix("en") && name.count > 2 && name.dropFirst(2).utf8.allSatisfy { (48...57).contains($0) }
    }

    static func order(_ original: [Candidate], networks: [Network], enabled: Bool,
                      intent: Intent, localDenied: Bool) -> [Candidate] {
        guard enabled else { return original }
        let tailnet = original.filter { RemoteDialPolicy.isVPNAddress($0.host) }
        guard !tailnet.isEmpty else { return original }
        // Failover has its own bounded attempt. Regular dials still retain
        // every fallback and the upstream last-success order within a group.
        if intent == .failover { return tailnet }
        var local = [Candidate](), other = [Candidate]()
        for c in original where !RemoteDialPolicy.isVPNAddress(c.host) {
            if c.host == "::1" || c.host.hasPrefix("127.") {
                local.append(c)
            } else if intent == .automatic, !localDenied, c.kind == MacAddress.lan,
                      let ip = RemoteDialPolicy.IPv4.parse(c.host),
                      networks.contains(where: {
                          RemoteDialPolicy.IPv4.sameNetwork(ip, $0.address, prefix: $0.prefix)
                      }) {
                local.append(c)
            } else {
                other.append(c)
            }
        }
        return local + tailnet + other
    }

    enum Action: Equatable { case normal, waitForDial, recheck(Double), dialTailnet }

    /// A Bonjour record can outlive its Wi-Fi connection. Give a usable row
    /// its normal attempt, then allow a pinned remote dial past a stale row.
    /// A transient failure keeps the same retry clock across listing changes.
    static func recovery(lostLAN: Bool, eligible: Bool, inFlight: Bool, listed: Bool,
                         cellularOnly: Bool, failedLocal: Bool, now: Double, nextRemote: Double,
                         cutoff: Double, nextLocal: Double?) -> Action {
        guard lostLAN, eligible else { return .normal }
        if inFlight { return .waitForDial }
        guard now < cutoff else { return .normal }
        if listed && !cellularOnly && !failedLocal { return .normal }
        if now >= nextRemote { return .dialTailnet }
        // During backoff a usable LAN can reconnect at its own due time.
        // Cellular-only paths have no use for the cached Bonjour row.
        let wake = min(nextRemote, cutoff)
        if listed && !cellularOnly, let nextLocal {
            return nextLocal <= now ? .normal : .recheck(min(wake, nextLocal))
        }
        return .recheck(wake)
    }
}
