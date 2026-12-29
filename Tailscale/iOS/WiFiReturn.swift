// Pure policy. The current route is only changed by Sill's authenticated
// handover. Network changes and timers merely permit another attempt.
struct WiFiReturn {
    private var started = false
    private var manual = false
    private(set) var network: String?
    private(set) var due: Double = 0
    private(set) var failures = 0
    private(set) var candidate: RemoteDialPolicy.Candidate?
    private var attemptNetwork: String?
    private(set) var refused = Set<String>()

    mutating func observe(_ key: String?, explicit: Bool, now: Double) {
        guard !started || network != key else { return }
        // A deliberate remote test on this Wi-Fi lasts until leaving it.
        manual = explicit && key != nil && (!started || (manual && network != nil))
        started = true
        network = key
        due = now + 2
        failures = 0
        refused.removeAll()
    }

    var canReturn: Bool { network != nil && !manual }

    mutating func attempting(_ address: RemoteDialPolicy.Candidate) {
        candidate = address
        attemptNetwork = network
    }

    mutating func refuse() {
        if attemptNetwork == network, let candidate { refused.insert(candidate.key) }
    }

    mutating func failed(now: Double) {
        guard candidate != nil else { return }
        candidate = nil
        guard attemptNetwork == network else { return }
        let delays = [5.0, 10, 20, 40, 60]
        due = now + delays[min(failures, delays.count - 1)]
        failures += 1
    }

    // Only addresses from this session's signed MacInfo may trigger a
    // background connection. Never probe typed, remembered or guessed hosts.
    static func target(_ addresses: [MacAddress], port: Int, networks: [LANFirst.Network],
                       attempt: Int, excluding refused: Set<String> = []) -> RemoteDialPolicy.Candidate? {
        let valid = addresses.compactMap { a -> RemoteDialPolicy.Candidate? in
            guard a.kind == MacAddress.lan, !RemoteDialPolicy.isVPNAddress(a.host),
                  let ip = RemoteDialPolicy.IPv4.parse(a.host), ip[0] != 127, ip[0] > 0, ip[0] < 224,
                  !networks.contains(where: { $0.address == ip }),
                  networks.contains(where: { RemoteDialPolicy.IPv4.sameNetwork(ip, $0.address, prefix: $0.prefix) }),
                  (1...65535).contains(a.port ?? port) else { return nil }
            let result = RemoteDialPolicy.Candidate(host: a.host, port: a.port ?? port, kind: a.kind, via: a.via)
            return refused.contains(result.key) ? nil : result
        }
        return valid.isEmpty ? nil : valid[attempt % valid.count]
    }
}
