import Foundation
import SwiftUI
import StreamProtocol
import SillTS

/// Settings for the Mac node's outgoing DERP dials. No system proxy changes.
struct MacDERPProxy: Equatable, Sendable {
    static let preference = "Sill.macDERPProxy"
    static let initial = MacDERPProxy(enabled: true, host: "127.0.0.1", port: "7897")!
    let enabled: Bool
    let host: String
    let port: Int

    init?(enabled: Bool, host: String, port: String) {
        // Reuse Sill's strict parser. The host field cannot carry a URL,
        // credentials or an embedded port. Strip brackets from IPv6 literals.
        let number = port.trimmingCharacters(in: .whitespacesAndNewlines)
        guard case .success(let parsed) = AddressParser.parse(host), parsed.port == nil,
              (1...5).contains(number.utf8.count), number.utf8.allSatisfy({ (48...57).contains($0) }),
              let port = Int(number), (1...65535).contains(port) else { return nil }
        self.enabled = enabled
        self.host = parsed.host
        self.port = port
    }

    static func load(from defaults: UserDefaults = .standard, domain: String? = Bundle.main.bundleIdentifier) -> Self {
        // Ignore launch arguments that could redirect the Mac's DERP traffic.
        guard let domain, let value = defaults.persistentDomain(forName: domain)?[preference] else { return initial }
        if let record = value as? [String: Any], let enabled = record["enabled"] as? Bool,
           let host = record["host"] as? String, let port = record["port"] as? Int,
           let valid = Self(enabled: enabled, host: host, port: String(port)) { return valid }
        return Self(enabled: false, host: initial.host, port: String(initial.port))!
    }

    func save(to defaults: UserDefaults = .standard) {
        defaults.set(["enabled": enabled, "host": host, "port": port], forKey: Self.preference)
    }

    /// Called only on the node worker between Stop and Start.
    func configureBridge() -> Bool {
        host.withCString { SillTSSetDERPProxy(UnsafeMutablePointer(mutating: $0), enabled ? Int32(port) : 0) == 1 }
    }

    enum Attempt: String, Sendable {
        case disabled, waiting, proxy, fallback, unknown

        static func read() -> Self {
            guard let value = SillTSDERPStatus() else { return .unknown }
            defer { free(value) }
            return Self(rawValue: String(cString: value)) ?? .unknown
        }

        var title: String {
            switch self {
            case .disabled: return tailnetWords("Proxy off", "代理已关闭")
            case .waiting: return tailnetWords("No attempt yet", "等待首次尝试")
            case .proxy: return tailnetWords("Via Clash", "经由 Clash")
            case .fallback: return tailnetWords("Proxy failed, tried direct", "代理失败，已尝试直连")
            case .unknown: return tailnetWords("Unavailable", "暂时无法获取")
            }
        }
    }
}

struct MacDERPProxyControls: View {
    @ObservedObject var node: MacTailscale
    @State private var enabled: Bool
    @State private var host: String
    @State private var port: String

    init(node: MacTailscale) {
        self.node = node
        let saved = node.derpProxy
        _enabled = State(initialValue: saved.enabled)
        _host = State(initialValue: saved.host)
        _port = State(initialValue: String(saved.port))
    }

    private var draft: MacDERPProxy? {
        // A half-edited field must never prevent switching the proxy off.
        let saved = node.derpProxy
        return MacDERPProxy(enabled: enabled, host: enabled ? host : saved.host,
                            port: enabled ? port : String(saved.port))
    }

    var body: some View {
        Group {
            Toggle(tailnetWords("Use Clash for DERP", "DERP 通过 Clash 连接"), isOn: $enabled)
            if enabled {
                TextField(tailnetWords("HTTP proxy host", "HTTP 代理主机"), text: $host, prompt: Text("127.0.0.1"))
                TextField(tailnetWords("Port", "代理端口"), text: $port, prompt: Text("7897"))
                if draft == nil {
                    Text(tailnetWords("Enter a hostname or IP address without a URL or credentials, and a port from 1 to 65535.",
                               "请填写主机名或 IP 地址，不要填写协议、账号或密码。端口范围为 1 至 65535。"))
                        .foregroundStyle(.orange)
                }
            }
            if node.enabled && node.status.state == "Running" {
                LabeledContent(tailnetWords("Last DERP dial attempt", "最近一次 DERP 连接尝试"), value: node.derpAttempt.title)
            }
            Text(tailnetWords("When enabled, DERP uses HTTP CONNECT without authentication and retries directly if the proxy fails. Sill prefers direct UDP connections between devices.",
                       "启用后，DERP 使用无需认证的 HTTP CONNECT 代理，代理失败时尝试直连。设备之间仍优先使用 UDP 直连。"))
                .font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            if node.enabled, let draft, draft != node.derpProxy {
                Text(tailnetWords("Applying changes restarts this Mac’s Tailscale node and interrupts its active connections.",
                           "应用更改会重启此 Mac 的内置 Tailscale 节点，并中断经由此节点的连接。"))
                    .font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            }
            HStack {
                Button(tailnetWords("Apply", "应用")) {
                    if let draft { node.applyDERPProxy(draft) }
                }
                .disabled(draft == nil || draft == node.derpProxy)
                if draft != node.derpProxy {
                    Button(tailnetWords("Cancel", "取消")) { reset(node.derpProxy) }
                }
            }
        }
        .disabled(node.changing)
        .onChange(of: node.derpProxy) { _, saved in reset(saved) }
    }

    private func reset(_ saved: MacDERPProxy) {
        enabled = saved.enabled
        host = saved.host
        port = String(saved.port)
    }
}
