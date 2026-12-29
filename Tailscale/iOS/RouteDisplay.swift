// Staged after LANFirst in SillTailscale.swift.
// A saved row predicts dial order. Only an admitted session has a route.
struct SillLANDisplay {
    var networks: [LANFirst.Network] = []
    var wifi = false
    var wired = false

    init() {}

    init(path: NWPath) {
        networks = StreamClient.localIPv4Networks(lanOnly: true)
        wifi = path.usesInterfaceType(.wifi)
        wired = path.usesInterfaceType(.wiredEthernet)
    }
}

extension StreamClient {
    func sillPreference(_ row: FoundMac) -> String? {
        guard row.route == .remote, let id = row.macID, let mac = savedMac(id),
              mac.fingerprintData != nil, mac.newKey != true, mac.revoked != true else { return nil }
        guard hasTailnetAddress(mac) else { return nil }
        let networks = sillLANDisplay.networks
        let candidates = RemoteDialPolicy.order(mac.allAddresses, remembered: SavedMacs.remembered(mac, now: Date().timeIntervalSince1970), remotePort: mac.remotePort,
                                                lastWorked: mac.lastWorked, localIPv4: networks)
        guard let first = LANFirst.order(candidates, networks: networks, enabled: true,
                                        intent: .automatic, localDenied: localNetworkDenied).first else { return nil }
        if RemoteDialPolicy.isVPNAddress(first.host) { return words("Tailscale first", "优先 Tailscale") }
        guard !first.host.hasPrefix("127."), first.host != "::1" else { return nil }
        if sillLANDisplay.wifi && !sillLANDisplay.wired { return words("Wi-Fi first", "优先 Wi-Fi") }
        if sillLANDisplay.wired && !sillLANDisplay.wifi { return words("Wired first", "优先有线") }
        return words("LAN first", "优先局域网")
    }

    // Never infer the overlay from the system path. For embedded Tailscale
    // the NWConnection's peer is just the loopback end of our relay.
    var sillActivePath: String? {
        guard connected else { return nil }
        guard let remoteRoute else { return route?.word }
        switch remoteRoute {
        case .vpn(let name):
            return name ?? "VPN"
        case .internet:
            return words("Internet", "互联网")
        case .address:
            if let path = connection?.currentPath {
                if path.usesInterfaceType(.wiredEthernet) { return words("Wired", "有线") }
                if path.usesInterfaceType(.wifi) { return "Wi-Fi" }
            }
            return words("By IP", "IP 直连")
        }
    }
}

extension ConnectScreen {
    func sillRowWord(_ mac: FoundMac) -> String? {
        if sillDisplayEnabled, let preference = client.sillPreference(mac) { return preference }
        return mac.word
    }
}

extension StreamClient {
    func sillPathPhrase(_ remote: RemoteRoute) -> String {
        guard remote == .address, let name = sillActivePath else { return remote.phrase }
        return words("via " + name, "通过" + name)
    }
}
