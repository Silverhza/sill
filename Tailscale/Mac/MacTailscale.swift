import Foundation
import SwiftUI
import SillHostCore
import StreamProtocol
import SillTS

/// The host owns the remote listener. This node can forward to its port only
/// after Remote Access is enabled and Sill has reported a successful bind.
@MainActor
final class MacTailscale: ObservableObject {
    static let shared = MacTailscale()
    private static let preference = "Sill.inAppTailscaleMac"

    struct Status: Decodable, Equatable {
        let state: String
        var ip: String?
        var ipv6: String?
        var dnsName: String?
        var authURL: String?
        var listenPort: Int?
        var listenError: String?

        var login: URL? {
            guard state == "NeedsLogin", let authURL, let url = URL(string: authURL),
                  url.scheme == "https", url.host == "login.tailscale.com",
                  url.user == nil, url.password == nil, url.port == nil else { return nil }
            return url
        }

        func advertised(on port: Int?) -> [MacAddress] {
            guard state == "Running", let port, listenPort == port else { return [] }
            var seen = Set<String>()
            return [dnsName, ip, ipv6].compactMap { host in
                guard let host, case .success(let parsed) = AddressParser.parse(host), parsed.port == nil,
                      parsed.kind == .name ? parsed.host.lowercased().hasSuffix(".ts.net")
                                           : PairingWindowAddress.isTailscale(parsed),
                      seen.insert(parsed.host.lowercased()).inserted else { return nil }
                return MacAddress(host: parsed.host, kind: MacAddress.vpn, via: "Tailscale (Sill)")
            }
        }
    }

    @Published private(set) var enabled = false
    @Published private(set) var changing = false
    @Published private(set) var status = Status(state: "Stopped")
    @Published private(set) var derpProxy = MacDERPProxy.load()
    @Published private(set) var derpAttempt = MacDERPProxy.Attempt.waiting
    @Published private(set) var remote: RemoteAccess?
    private let worker = DispatchQueue(label: "sill.mac.tsnet")
    private var port: Int?
    private var generation = 0

    private init() {}

    func attach(_ host: RemoteAccess) {
        remote = host
        host.onTailnetPort = { [weak self] port in self?.portChanged(port) }
        // Launch arguments must not opt the user into a new network listener.
        if let bundle = Bundle.main.bundleIdentifier,
           UserDefaults.standard.persistentDomain(forName: bundle)?[Self.preference] as? Bool == true {
            configure(true)
        }
    }

    func applyDERPProxy(_ proxy: MacDERPProxy) {
        guard !changing, proxy != derpProxy else { return }
        proxy.save()
        derpProxy = proxy
        if enabled { configure(true) }
    }

    func configure(_ on: Bool, forget: Bool = false) {
        guard !changing, let remote else { return }
        // Close the in-memory accept gate immediately. The serial worker may
        // still be waiting on a status read when a listener must be revoked.
        SillTSGate(0)
        enabled = on
        UserDefaults.standard.set(on, forKey: Self.preference)
        changing = true
        generation += 1
        let request = generation
        let proxy = derpProxy
        derpAttempt = proxy.enabled ? .waiting : .disabled
        status = Status(state: on ? "Starting" : "Stopped")
        remote.announceTailnet([], on: port)
        worker.async {
            SillTSStop()
            let result = Self.prepareNode(enabled: on, forget: forget, proxy: proxy)
            DispatchQueue.main.async { [self] in
                guard generation == request else { return }
                changing = false
                status = result
                if result.state == "Starting" {
                    SillTSGate(Int32(port ?? 0))
                    poll(request)
                }
            }
        }
    }

    func shutdown() {
        SillTSGate(0)
        generation += 1
        remote?.onTailnetPort = nil
        remote = nil
        worker.async { SillTSStop() }
    }

    private nonisolated static func prepareNode(enabled: Bool, forget: Bool, proxy: MacDERPProxy) -> Status {
        do {
            let files = FileManager.default
            let base = try files.url(for: .applicationSupportDirectory, in: .userDomainMask,
                                     appropriateFor: nil, create: true)
            var dir = base.appendingPathComponent("SillTsnet-Mac", isDirectory: true)
            if enabled {
                try files.createDirectory(at: dir, withIntermediateDirectories: true,
                                          attributes: [.posixPermissions: 0o700])
            }
            if enabled || (forget && files.fileExists(atPath: dir.path)) {
                let attrs = try files.attributesOfItem(atPath: dir.path)
                guard attrs[.type] as? FileAttributeType == .typeDirectory,
                      (attrs[.ownerAccountID] as? NSNumber)?.uint32Value == getuid() else {
                    return Status(state: forget ? "ResetError" : "Error")
                }
                if forget { try files.removeItem(at: dir) }
            }
            guard enabled else { return Status(state: "Stopped") }
            try files.setAttributes([.posixPermissions: 0o700], ofItemAtPath: dir.path)
            var values = URLResourceValues()
            values.isExcludedFromBackup = true
            try dir.setResourceValues(values)
            guard proxy.configureBridge() else { return Status(state: "ProxyError") }
            let ok = dir.path.withCString { SillTSStart(UnsafeMutablePointer(mutating: $0)) }
            return Status(state: ok == 1 ? "Starting" : "Error")
        } catch {
            return Status(state: forget ? "ResetError" : "Error")
        }
    }

    private func portChanged(_ next: Int?) {
        guard next != port else { return }
        port = next
        guard enabled, !changing else { return }
        SillTSGate(Int32(next ?? 0))
        status.listenPort = nil
        status.listenError = nil
        // Invalidate delayed polls and stop relaying to the old port first.
        generation += 1
        worker.async { SillTSUnlisten() }
        poll(generation)
    }

    private nonisolated static func readStatus() -> Status {
        guard let value = SillTSStatus() else { return Status(state: "Error") }
        defer { free(value) }
        let data = Data(bytes: value, count: strlen(value))
        return (try? JSONDecoder().decode(Status.self, from: data)) ?? Status(state: "Error")
    }

    private nonisolated static func reconcile(_ port: Int?) -> Status {
        var next = readStatus()
        if next.state == "Running", let port {
            if next.listenPort != port {
                _ = SillTSListen(Int32(port))
                next = readStatus()
            }
        } else {
            SillTSUnlisten()
        }
        return next
    }

    // Stay available while the settings window is closed. One outstanding poll
    // per generation, never do disk I/O, IPC or shutdown on the main thread.
    private func poll(_ request: Int) {
        guard generation == request else { return }
        let wanted = port
        worker.async {
            let next = Self.reconcile(wanted)
            let attempt = MacDERPProxy.Attempt.read()
            DispatchQueue.main.async { [self] in
                guard generation == request else { return }
                if status != next { status = next }
                if derpAttempt != attempt { derpAttempt = attempt }
                remote?.announceTailnet(next.advertised(on: wanted), on: wanted)
                let delay = next.state == "Running" && next.listenPort == wanted ? 15.0 : 2.0
                DispatchQueue.main.asyncAfter(deadline: .now() + delay) { self.poll(request) }
            }
        }
    }
}

func tailnetWords(_ en: String, _ zh: String) -> String {
    Locale.preferredLanguages.first?.hasPrefix("zh") == true ? zh : en
}

struct MacTailscaleSection: View {
    let remoteAccess: Bool
    @ObservedObject private var node = MacTailscale.shared
    @State private var confirming = false

    private var description: String {
        switch node.status.state {
        case "Running":
            if !remoteAccess { return tailnetWords("Connected · Remote Access off", "已连接 · 远程访问已关闭") }
            if let port = node.status.listenPort {
                return tailnetWords("Listening on port \(port)", "正在监听端口 \(port)")
            }
            if node.status.listenError != nil { return tailnetWords("Retrying listener…", "正在重试监听…") }
            return tailnetWords("Waiting for Remote Access…", "正在等待远程访问就绪…")
        case "NeedsLogin":
            return node.status.login == nil ? tailnetWords("Preparing sign-in…", "正在准备登录…") : tailnetWords("Sign in to connect", "请登录")
        case "NeedsMachineAuth": return tailnetWords("Waiting for device approval", "等待管理员批准设备")
        case "Starting": return tailnetWords("Connecting…", "正在连接…")
        case "Stopped": return tailnetWords("Off", "已关闭")
        case "ResetError": return tailnetWords("Could not remove local data", "无法清除本机数据")
        case "ProxyError": return tailnetWords("Check the Clash proxy settings", "请检查 Clash 代理设置")
        default: return tailnetWords("Unable to connect", "连接失败")
        }
    }

    var body: some View {
        Section {
            Toggle(tailnetWords("Use Tailscale in Sill", "在 Sill 内使用 Tailscale"),
                   isOn: Binding(get: { node.enabled }, set: { node.configure($0) }))
                .disabled(node.changing || node.remote == nil)
            if node.enabled || node.status.state == "ResetError" {
                LabeledContent(tailnetWords("Status", "状态"), value: description)
            }
            if let login = node.status.login {
                Link(tailnetWords("Sign in with Tailscale", "登录 Tailscale"), destination: login)
            }
            if let ip = node.status.ip {
                LabeledContent(tailnetWords("This Mac", "本机地址")) {
                    Text(ip).monospacedDigit().textSelection(.enabled)
                }
            }
            MacDERPProxyControls(node: node)
            HStack {
                if node.enabled {
                    Button(tailnetWords("Restart", "重新连接")) { node.configure(true) }
                }
                Button(tailnetWords("Forget this node…", "清除此节点…")) { confirming = true }
            }
            .disabled(node.changing || node.remote == nil)
            .confirmationDialog(tailnetWords("Delete this Mac’s local Tailscale identity?", "清除此 Mac 上的 Tailscale 身份？"),
                                isPresented: $confirming, titleVisibility: .visible) {
                Button(tailnetWords("Forget", "清除"), role: .destructive) { node.configure(false, forget: true) }
                Button(tailnetWords("Cancel", "取消"), role: .cancel) {}
            } message: {
                Text(tailnetWords("To revoke this node, also remove sill-mac in the Tailscale admin console.",
                           "如需撤销此节点，请同时在 Tailscale 管理后台移除 sill-mac。"))
            }
        } header: {
            Text(verbatim: "Tailscale")
        } footer: {
            Text(tailnetWords("Join the same tailnet on both devices. Turn on Remote Access to accept paired devices over Tailscale. Turning off Tailscale keeps your sign-in.",
                       "请在两台设备上加入同一 Tailscale 网络。开启远程访问后，已配对设备可通过 Tailscale 连接。关闭 Tailscale 会保留登录信息。"))
        }
    }
}
