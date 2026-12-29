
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

    private var canRecoverLAN: Bool {
        appInForeground && !askedNearby && !moveUnderWay && pairing == .idle &&
        pairingDial == nil && pendingLink == nil && homeAsk == nil
    }

    func hasTailnetAddress(_ mac: SavedMac) -> Bool {
        let addresses = mac.allAddresses + SavedMacs.remembered(mac, now: Date().timeIntervalSince1970)
        return addresses.contains { RemoteDialPolicy.isVPNAddress($0.host) }
    }

    func lossOfPairedLAN(_ session: Session?, saved: SavedMac?, error: NWError?) -> Bool {
        guard let session, let saved, let pin = saved.fingerprintData,
              saved.newKey != true, saved.revoked != true, session.why != .connectRemotely,
              error.flatMap({ RemoteTLS.status(of: $0) }) == nil,
              UserDefaults.standard.bool(forKey: TailscaleRoute.preference) else { return false }
        if !connected {
            guard reconnect == nil, canRecoverLAN, session.route == .network,
                  let row = session.row, row.tapped, !pinRefusedRows.contains(row.id),
                  hasTailnetAddress(saved) else { return false }
        }
        // A verified Bonjour session or an ordinary pinned connection over a
        // saved local IP. Never take over cable moves, open doors or pairing.
        if session.route == .network {
            return session.home == .saved(pin: pin) && session.bonjourName != nil
        }
        return session.route == .remote(.address) && session.candidate?.kind == MacAddress.lan
    }

    /// The tap deadline normally skips sessionEnded. Rejoin it only for a
    /// pinned LAN attempt with another route. Its caller already closed c.
    func recoverTimedOutLAN() -> Bool {
        guard !connected, connection == nil, goodbye == nil, let id = session?.macID,
              lossOfPairedLAN(session, saved: savedMac(id), error: nil) else { return false }
        sessionEnded(error: nil, end: nil)
        return true
    }

    /// Count the tap against the listing it actually dialed. An intervening
    /// fresh listing resets these fields in Sill's normal reconnect logic.
    private func recordFailedLANTap(_ s: Session?) {
        guard var r = reconnect, let s, s.macID == r.macID else { return }
        r.rowListing = s.lanTapListing
        r.rowDials = 1
        r.lastRowDialAt = r.lostAt
        reconnect = r
    }

    /// nil lets the upstream reconnect policy run unchanged.
    private func tryLANFallback(_ r: Reconnect, now: Double, inFlight: Bool, listed: Bool) -> Bool? {
        guard r.lostLAN, r.remoteAllowed,
              let id = r.macID, let mac = savedMac(id), mac.fingerprintData != nil,
              mac.revoked != true, mac.newKey != true,
              UserDefaults.standard.bool(forKey: TailscaleRoute.preference) else { return nil }
        guard canRecoverLAN else { return false }
        let cellularOnly = pathMonitor?.currentPath.sillCellularOnly ?? false
        let local = DiscoveryPolicy.redialRow(failed: r.rowDials, lastDialAt: r.lastRowDialAt,
                                              foreground: appInForeground, now: now)
        let action = LANFirst.recovery(lostLAN: r.lostLAN,
                                      eligible: hasTailnetAddress(mac),
                                      inFlight: inFlight, listed: listed, cellularOnly: cellularOnly,
                                      failedLocal: r.rowDials > 0, now: now, nextRemote: r.nextRemoteAt,
                                      cutoff: r.lostAt + DiscoveryPolicy.redialWindow,
                                      nextLocal: local.dial ? now : local.recheckAt)
        switch action {
        case .normal: return nil
        case .waitForDial: return false
        case .recheck(let at):
            let work = DispatchWorkItem { [weak self] in self?.reconnectIfListed() }
            reconnectCheck = work
            DispatchQueue.main.asyncAfter(deadline: .now() + max(0.01, at - now), execute: work)
            return false
        case .dialTailnet:
            // If the first tailnet dial failed and Wi-Fi returned without
            // Bonjour, let the saved on-link IP compete on the next retry.
            let retryLAN = r.remoteFailures > 0 && !localNetworkDenied &&
                pathMonitor?.currentPath.usesInterfaceType(.wifi) == true &&
                WiFiReturn.target(mac.allAddresses, port: mac.remotePort,
                                  networks: Self.localIPv4Networks(lanOnly: true), attempt: 0) != nil
            dialSaved(id, why: .automatic, failover: !retryLAN)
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
