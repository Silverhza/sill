import Foundation
import Network
import SwiftUI

/// Only the socket destination changes. RemoteConnector keeps the original peer
/// identity, address, ALPN, TLS options and pin for pairing and later sessions.
struct TailscaleRoute {
    static let preference = "Sill.inAppTailscale"
    let host: NWEndpoint.Host
    let port: NWEndpoint.Port
    let embedded: Bool

    static func resolve(_ host: String, port: NWEndpoint.Port) -> Self? {
        guard UserDefaults.standard.bool(forKey: preference), RemoteDialPolicy.isVPNAddress(host) else {
            return Self(host: NWEndpoint.Host(host), port: port, embedded: false)
        }
        let local = host.withCString { SillTSForward(UnsafeMutablePointer(mutating: $0), Int32(port.rawValue)) }
        // Never send a failed tsnet candidate to system DNS or the carrier's CGNAT.
        guard local > 0, let raw = UInt16(exactly: local), let endpoint = NWEndpoint.Port(rawValue: raw) else { return nil }
        return Self(host: "127.0.0.1", port: endpoint, embedded: true)
    }
}

private func words(_ english: String, _ chinese: String) -> String {
    Bundle.main.preferredLocalizations.first?.hasPrefix("zh") == true ? chinese : english
}

@MainActor
final class SillTailscale: ObservableObject {
    static let shared = SillTailscale()

    struct Status: Decodable, Equatable {
        let state: String
        var ip: String?
        var authURL: String?

        var login: URL? {
            guard state == "NeedsLogin", let authURL, let url = URL(string: authURL),
                  url.scheme == "https", url.host == "login.tailscale.com",
                  url.user == nil, url.password == nil, url.port == nil else { return nil }
            return url
        }

        var title: String {
            switch state {
            case "Running": return words("Node online", "节点在线")
            case "NeedsLogin": return login == nil ? words("Preparing sign-in…", "正在准备登录…") : words("Sign-in required", "请登录")
            case "NeedsMachineAuth": return words("Waiting for device approval", "等待管理员批准设备")
            case "Starting": return words("Connecting…", "正在连接…")
            case "Stopped": return words("Off", "已关闭")
            case "ResetError": return words("Could not clear local data", "无法清除本机数据")
            default: return words("Connection failed", "连接失败")
            }
        }
    }

    @Published private(set) var enabled = UserDefaults.standard.bool(forKey: TailscaleRoute.preference)
    @Published private(set) var status = Status(state: "Stopped")
    @Published private(set) var busy = false

    // All windows share one node. Never wait on the main thread for disk I/O,
    // the local API or shutdown. Serialize removal with shutdown and re-enable.
    private let worker = DispatchQueue(label: "sill.tsnet.lifecycle")
    private var generation = 0

    private init() {
        if enabled { configure(true) }
    }

    func configure(_ on: Bool, forget: Bool = false) {
        generation += 1
        let request = generation
        busy = true
        enabled = on
        UserDefaults.standard.set(on, forKey: TailscaleRoute.preference)
        status = Status(state: on ? "Starting" : "Stopped")
        worker.async {
            SillTSStop()
            let next = Self.configureNode(on, forget: forget)
            DispatchQueue.main.async { [self] in
                guard request == generation else { return }
                status = next
                busy = false
            }
        }
    }

    private nonisolated static func configureNode(_ on: Bool, forget: Bool) -> Status {
        do {
            let files = FileManager.default
            let base = try files.url(for: .applicationSupportDirectory, in: .userDomainMask, appropriateFor: nil, create: true)
            var dir = base.appendingPathComponent("SillTsnet", isDirectory: true)
            if forget && files.fileExists(atPath: dir.path) { try files.removeItem(at: dir) }
            guard on else { return Status(state: "Stopped") }
            try files.createDirectory(at: dir, withIntermediateDirectories: true, attributes: [
                .posixPermissions: 0o700, .protectionKey: FileProtectionType.completeUntilFirstUserAuthentication
            ])
            var protection = URLResourceValues()
            protection.isExcludedFromBackup = true
            try dir.setResourceValues(protection)
            let started = dir.path.withCString { SillTSStart(UnsafeMutablePointer(mutating: $0)) }
            return Status(state: started == 1 ? "Starting" : "Error")
        } catch {
            return Status(state: forget ? "ResetError" : "Error")
        }
    }

    /// Poll only while a connect screen is visible. Updates from a previous
    /// lifecycle must not bring an old login URL back after a reset.
    func refresh() async {
        guard enabled, !busy else { return }
        let request = generation
        let next: Status = await withCheckedContinuation { continuation in
            worker.async {
                guard let value = SillTSStatus() else {
                    continuation.resume(returning: Status(state: "Error"))
                    return
                }
                defer { free(value) }
                let data = Data(bytes: value, count: strlen(value))
                continuation.resume(returning: (try? JSONDecoder().decode(Status.self, from: data)) ?? Status(state: "Error"))
            }
        }
        if request == generation && next != status { status = next }
    }
}

struct TailscaleSettingsRow: View {
    @ObservedObject private var node = SillTailscale.shared
    @Environment(\.scenePhase) private var phase
    @State private var presented = false

    var body: some View {
        Button { presented = true } label: {
            HStack {
                Text(verbatim: "Tailscale").foregroundStyle(Palette.accent)
                Spacer(minLength: 8)
                Text(node.status.title).font(.footnote).foregroundStyle(Palette.muted)
                Image(systemName: "chevron.right").font(.caption).foregroundStyle(Palette.muted)
            }
            .font(.system(size: 15, weight: .semibold))
            .frame(maxWidth: .infinity, minHeight: 44)
            .padding(.horizontal, 10)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .sheet(isPresented: $presented) { TailscaleSettings(node: node) }
        .task(id: phase == .active && node.enabled && !node.busy && !presented) {
            guard phase == .active && node.enabled && !node.busy && !presented else { return }
            while !Task.isCancelled {
                await node.refresh()
                try? await Task.sleep(for: .seconds(node.status.state == "Running" ? 15 : 3))
            }
        }
    }
}

private struct TailscaleSettings: View {
    @ObservedObject var node: SillTailscale
    @Environment(\.dismiss) private var dismiss
    @Environment(\.scenePhase) private var phase
    @State private var confirmReset = false

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    Toggle(words("Use Tailscale in Sill", "在 Sill 内使用 Tailscale"),
                           isOn: Binding(get: { node.enabled }, set: { node.configure($0) }))
                        .disabled(node.busy)
                    LabeledContent(words("Status", "状态"), value: node.status.title)
                    if let ip = node.status.ip {
                        LabeledContent(words("This device", "本机地址"), value: ip)
                            .textSelection(.enabled)
                    }
                    if let login = node.status.login {
                        Link(destination: login) {
                            Label(words("Sign in with Tailscale", "登录 Tailscale"), systemImage: "safari")
                        }
                    }
                    if node.enabled && node.status.state != "Running" && !node.busy {
                        Button(words("Try again", "重新连接")) { node.configure(true) }
                    }
                } footer: {
                    Text(words("An online node is ready for remote connections. Sill tries the local network first and can reconnect through Tailscale if the local connection drops. Your system VPN stays available.",
                               "“节点在线”表示 Tailscale 可用。Sill 优先尝试局域网直连，连接中断后可通过 Tailscale 自动重连，不占用系统 VPN。"))
                }

                Section(words("Connect to your Mac", "连接你的 Mac")) {
                    Text(words("On your Mac, join the same tailnet and turn on Remote Access in Sill. Pair as usual, or enter the Mac’s 100.x address or full .ts.net name when pairing by code.",
                               "在 Mac 上加入同一 Tailscale 网络，打开 Sill 的“远程访问”并正常配对。手动配对时，可填写 Mac 的 100.x 地址或完整的 .ts.net 域名。"))
                }

                Section {
                    Button(words("Forget this Tailscale node", "清除此设备的 Tailscale 身份"), role: .destructive) {
                        confirmReset = true
                    }
                    .disabled(node.busy)
                } footer: {
                    Text(words("Turning it off keeps your login. Forgetting erases it locally. You can remove sill-ios in the Tailscale admin console.",
                               "关闭开关会保留登录信息。清除后需重新登录，也可在 Tailscale 管理后台移除 sill-ios 节点。"))
                }
            }
            .navigationTitle("Tailscale")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button(words("Done", "完成")) { dismiss() }
                }
            }
            .confirmationDialog(words("Delete local Tailscale identity?", "清除本机的 Tailscale 身份？"),
                                isPresented: $confirmReset, titleVisibility: .visible) {
                Button(words("Forget", "清除"), role: .destructive) { node.configure(false, forget: true) }
            }
            .task(id: phase == .active && node.enabled && !node.busy) {
                guard phase == .active && node.enabled && !node.busy else { return }
                while !Task.isCancelled {
                    await node.refresh()
                    try? await Task.sleep(for: .seconds(node.status.state == "Running" ? 10 : 1))
                }
            }
        }
    }
}
