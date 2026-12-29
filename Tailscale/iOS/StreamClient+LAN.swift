
// Staged in StreamClient+Remote.swift. Keep timing, pairing, pin validation,
// user disconnects and normal retry limits in Sill's own connection lifecycle.
extension StreamClient {
    private func lanCandidates(_ candidates: [RemoteDialPolicy.Candidate],
                               intent: LANFirst.Intent) -> [RemoteDialPolicy.Candidate] {
        let enabled = UserDefaults.standard.bool(forKey: TailscaleRoute.preference)
        guard enabled else { return candidates }
        return LANFirst.order(candidates, networks: Self.localIPv4Networks(lanOnly: true),
                              enabled: enabled, intent: intent, localDenied: localNetworkDenied)
    }

    private func lossOfPairedLAN(_ session: Session?, saved: SavedMac?) -> Bool {
        guard connected, let session, let saved, let pin = saved.fingerprintData,
              saved.newKey != true, saved.revoked != true, session.why != .connectRemotely,
              UserDefaults.standard.bool(forKey: TailscaleRoute.preference) else { return false }
        // A verified Bonjour session or an ordinary pinned connection over a
        // saved local IP. Never take over cable moves, open doors or pairing.
        if session.route == .network {
            return session.home == .saved(pin: pin) && session.bonjourName != nil
        }
        return session.route == .remote(.address) && session.candidate?.kind == MacAddress.lan
    }

    /// nil lets the upstream reconnect policy run unchanged.
    private func tryLANFallback(_ r: Reconnect, now: Double, inFlight: Bool, listed: Bool) -> Bool? {
        guard r.lostLAN, r.remoteAllowed, appInForeground, !askedNearby,
              pairing == .idle, pairingDial == nil, pendingLink == nil, homeAsk == nil,
              now < r.lostAt + DiscoveryPolicy.redialWindow, now >= r.nextRemoteAt,
              let id = r.macID, let mac = savedMac(id), mac.fingerprintData != nil,
              mac.revoked != true, mac.newKey != true,
              UserDefaults.standard.bool(forKey: TailscaleRoute.preference) else { return nil }
        let addresses = mac.allAddresses + SavedMacs.remembered(mac, now: Date().timeIntervalSince1970)
        let cellularOnly = pathMonitor?.currentPath.sillCellularOnly ?? false
        let action = LANFirst.recovery(lostLAN: r.lostLAN,
                                      eligible: addresses.contains { RemoteDialPolicy.isVPNAddress($0.host) },
                                      inFlight: inFlight, listed: listed, cellularOnly: cellularOnly,
                                      failedLocal: r.rowDials > 0, remoteFailures: r.remoteFailures)
        switch action {
        case .normal: return nil
        case .waitForDial: return false
        case .dialTailnet:
            dialSaved(id, why: .automatic, failover: true)
            return true
        }
    }
}

private extension NWPath {
    var sillCellularOnly: Bool {
        status == .satisfied && usesInterfaceType(.cellular) &&
        !usesInterfaceType(.wifi) && !usesInterfaceType(.wiredEthernet)
    }
}
