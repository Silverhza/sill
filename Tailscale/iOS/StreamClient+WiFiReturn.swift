
// Appended to the staged StreamClient.swift to reuse its private, fenced
// move protocol and to avoid exposing any new upstream API.
extension StreamClient {
    var sillUsingTailnet: Bool {
        guard let session, case .remote(.vpn) = session.route,
              let candidate = session.candidate, candidate.via == "Tailscale",
              RemoteDialPolicy.isVPNAddress(candidate.host) else { return false }
        return UserDefaults.standard.bool(forKey: TailscaleRoute.preference)
    }

    private func sillWiFiNetworks(_ path: NWPath?) -> [LANFirst.Network] {
        guard let path, path.status == .satisfied else { return [] }
        let names = Set(path.availableInterfaces.filter { $0.type == .wifi && LANFirst.isLANInterface($0.name) }.map(\.name))
        guard !names.isEmpty else { return [] }
        return Self.localIPv4Networks(lanOnly: true, interfaces: names)
    }

    private func sillObserveWiFi(_ path: NWPath?) {
        let networks = sillWiFiNetworks(path)
        let key = networks.map { "\($0.address)/\($0.prefix)" }.sorted().joined(separator: ",")
        let wifi = path?.status == .satisfied && path?.usesInterfaceType(.wifi) == true
        sillReturn.observe(key.isEmpty ? (wifi ? "wifi-no-ipv4" : nil) : key, explicit: session?.why == .connectRemotely,
                           now: ProcessInfo.processInfo.systemUptime)
    }

    func sillWiFiChanged(_ path: NWPath) {
        guard connected, let c = connection else { return }
        if sillUsingTailnet {
            sillObserveWiFi(path)
            moveHomeIfListed()
            return
        }
        // On cellular transition allow a moment for NWConnection to recover.
        // A change of the default route alone never cancels a usable stream.
        guard path.status == .satisfied, path.usesInterfaceType(.cellular), !path.usesInterfaceType(.wifi),
              session?.route == .network && route == .wifi || session?.route == .remote(.address),
              UserDefaults.standard.bool(forKey: TailscaleRoute.preference) else { return }
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) { [weak self, weak c] in
            guard let self, let c, self.connection === c, self.connected, self.appInForeground,
                  !self.moveUnderWay, self.goodbye == nil, self.freshPictureWait == nil,
                  let id = self.session?.macID, let saved = self.savedMac(id),
                  self.lossOfPairedLAN(self.session, saved: saved, error: nil),
                  self.hasTailnetAddress(saved),
                  self.pathMonitor?.currentPath.usesInterfaceType(.cellular) == true,
                  self.pathMonitor?.currentPath.usesInterfaceType(.wifi) == false,
                  c.currentPath?.status != .satisfied,
                  ProcessInfo.processInfo.systemUptime - self.lastPongAt > 1.25 else { return }
            self.connectionLost(c)
            c.cancel()
        }
    }

    private func sillMayMoveHome(_ s: Session) -> Bool {
        guard sillUsingTailnet else { return s.why != .connectRemotely }
        sillObserveWiFi(pathMonitor?.currentPath)
        // IPv6-only Wi-Fi and cable still use Sill's original Bonjour move.
        return s.why != .connectRemotely || sillReturn.canReturn
    }

    private func sillRecheck(after delay: Double) {
        let work = DispatchWorkItem { [weak self] in self?.moveHomeIfListed() }
        homeMoveCheck = work
        DispatchQueue.main.asyncAfter(deadline: .now() + max(0.05, delay), execute: work)
    }

    private func sillWiFiTarget(_ saved: SavedMac) -> RemoteDialPolicy.Candidate? {
        guard sillUsingTailnet, !localNetworkDenied, appInForeground,
              saved.revoked != true, saved.newKey != true, saved.macID == session?.macID,
              let signed = macInfoVerified, signed.fingerprint == saved.fingerprintData,
              signed.info.macID == saved.macID, signed.info.remoteAccess,
              let host = sessionHost, !host.isEmpty else { return nil }
        return WiFiReturn.target(signed.info.addresses, port: signed.info.remotePort,
                                 networks: sillWiFiNetworks(pathMonitor?.currentPath), attempt: sillReturn.failures,
                                 excluding: sillReturn.refused)
    }

    // No reliable Bonjour listing. Use the LAN IP and remote access port
    // advertised by this Mac. Keep the tsnet connection until finishMove.
    private func sillTryWiFi(_ saved: SavedMac) {
        guard sillUsingTailnet, appInForeground, !localNetworkDenied, let pin = saved.fingerprintData else { return }
        guard sillReturn.canReturn else { return }
        let now = ProcessInfo.processInfo.systemUptime
        if now < sillReturn.due { sillRecheck(after: sillReturn.due - now); return }
        // Path changes can arrive before DHCP. Avoid polling forever on IPv6-only Wi-Fi.
        if sillReturn.network == "wifi-no-ipv4" {
            if now < sillReturn.due + 12 { sillRecheck(after: 3) }
            return
        }
        guard let address = sillWiFiTarget(saved), let port = NWEndpoint.Port(rawValue: UInt16(address.port)) else { return }
        sillReturn.attempting(address)
        homeMoveListing = nil
        homeMoveRow = nil
        homeMoveName = nil
        homeMoveTrust = .saved(pin: pin)
        homeInfo.moveStarted()
        homeMoveViewport = lastViewport
        startMove(to: .hostPort(host: NWEndpoint.Host(address.host), port: port), kind: .fromRemote, fallback: nil)
    }

    private func sillCheckWiFiMove(_ c: NWConnection) -> Bool {
        guard let pending = sillReturn.candidate else { return true }
        guard let path = c.currentPath, path.status == .satisfied,
              path.usesInterfaceType(.wifi), !path.usesInterfaceType(.other),
              !DeviceFilesCopy.movesWait(out: fileOut, incoming: fileIn),
              let id = session?.macID, let saved = savedMac(id),
              sillWiFiTarget(saved)?.key == pending.key else { return false }
        return true
    }

    private func sillFinishWiFi(_ address: RemoteDialPolicy.Candidate, on c: NWConnection) {
        // IP + remote port is still a remote-door session, with local quality.
        // Do not record a Bonjour TLS upgrade or carry over the old VPN report.
        session?.route = .remote(.address)
        session?.why = .automatic
        session?.candidate = address
        session?.endpoint = c.endpoint
        session?.home = nil
        session?.row = nil
        remoteRoute = .address
        route = nil
        sound.setAway(false)
        homeMoveTrust = nil
        homeMoveRow = nil
        homeInfo.moveEnded()
        sillReturn = WiFiReturn()
        if let i = savedMacs.firstIndex(where: { $0.macID == session?.macID }) {
            savedMacs[i].lastWorked = address.key
            savedMacs[i].lastRoute = RemoteRoute.address.saved
            persistSavedMacs()
        }
    }
}
