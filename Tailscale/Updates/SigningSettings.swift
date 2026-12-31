import AppKit
import SwiftUI

/// The table lives only in the fork's Mac bundle. No upstream strings are changed.
enum SigningText: String, CaseIterable {
    case title, status, reading, temporary, signed, expired, missing, certificate, expires, unknown
    case unavailable, refresh, help, sign, first, ready, restore, expiredHelp, location, invalid
    case changed, confirm, notice, cancel, working, restarting, occupied, failed

    var text: String {
        Bundle.main.localizedString(forKey: rawValue, value: nil, table: "ForkSigning")
    }

    static func guide(language: String) -> URL {
        let path: String
        switch language {
        case "zh-Hans": path = ".github/README.md"
        case "zh-Hant", "ja", "ko": path = "Tailscale/docs/README.\(language).md"
        default: path = "Tailscale/docs/README.en.md"
        }
        return URL(string: "https://github.com/Silverhza/sill/blob/main/\(path)#mac-signing")!
    }
}

/// A snapshot for display only. Recheck all prerequisites when signing.
struct SigningInventory: Sendable {
    let installed: LocalSignature.Identity?
    let choices: [LocalSignature.Identity]

    init(installed: LocalSignature.Identity?, valid: [LocalSignature.Identity], now: Date = Date()) {
        self.installed = installed
        choices = valid.filter { ($0.expiresAt ?? .distantFuture) > now }
    }

    static func read(_ app: URL) throws -> Self {
        try Self(installed: LocalSignature.installedIdentity(of: app), valid: LocalSignature.identities())
    }

    func status(now: Date = Date()) -> SigningText {
        guard let installed else { return .temporary }
        if let expiry = installed.expiresAt, expiry <= now { return .expired }
        return choices.contains { $0.fingerprint == installed.fingerprint } ? .signed : .missing
    }

    // Never substitute a different certificate when a key is missing or a
    // previous selection disappeared while the settings panel was open.
    func candidate(_ selection: String?) -> LocalSignature.Identity? {
        guard installed == nil else { return nil }
        if let selection { return choices.first { $0.fingerprint == selection } }
        return choices.first
    }
}

struct SigningSettings: View {
    let checker: UpdateChecker
    @State private var inventory: SigningInventory?
    @State private var selection: String?
    @State private var error: SigningText?
    @State private var loading = true
    @State private var request = 0

    private var manager: LocalUpdate { checker.localUpdate }
    private var guidance: SigningText {
        if let error { return error }
        switch inventory?.status() {
        case .signed: return .ready
        case .missing: return .restore
        case .expired: return .expiredHelp
        default: return .first
        }
    }

    private func refresh() async {
        guard !manager.busy else { return }
        let app = Bundle.main.bundleURL.standardizedFileURL
        loading = true
        let valid = app.path == LocalSwap.installed.path && Bundle.main.bundleIdentifier == "me.saffer.sill.mac"
        let value = valid ? await Task.detached(priority: .utility) { try? SigningInventory.read(app) }.value : nil
        guard !Task.isCancelled else { return }
        inventory = value
        if value?.candidate(selection) == nil { selection = nil }
        error = !valid ? .location : (value == nil ? .invalid : nil)
        loading = false
    }

    private func label(_ identity: LocalSignature.Identity) -> String {
        identity.name + " · " + identity.fingerprint.suffix(8)
    }

    @ViewBuilder
    private func details(_ inventory: SigningInventory) -> some View {
        let state = inventory.status()
        let choice = inventory.candidate(selection)
        LabeledContent(SigningText.status.text) {
            Label(state.text, systemImage: state == .signed ? "checkmark.seal.fill" : "exclamationmark.triangle")
                .foregroundStyle(state == .signed ? Color.green : Color.orange)
        }
        if let identity = inventory.installed ?? choice {
            if inventory.installed == nil && inventory.choices.count > 1 {
                Picker(SigningText.certificate.text, selection: Binding(
                    get: { choice?.fingerprint ?? "" }, set: { selection = $0 }
                )) {
                    ForEach(inventory.choices, id: \.fingerprint) { item in
                        Text(label(item)).tag(item.fingerprint)
                    }
                }.disabled(manager.busy || loading)
            } else {
                LabeledContent(SigningText.certificate.text) {
                    Text(label(identity)).textSelection(.enabled).multilineTextAlignment(.trailing)
                }
            }
            LabeledContent(SigningText.expires.text) {
                if let date = identity.expiresAt {
                    Text(date.formatted(date: .abbreviated, time: .shortened))
                        .foregroundStyle(state == .expired ? Color.orange : Color.secondary)
                } else { Text(SigningText.unknown.text) }
            }
        } else {
            Text(SigningText.unavailable.text).foregroundStyle(.secondary)
        }
        if inventory.installed == nil {
            Button(SigningText.sign.text) {
                if let choice { manager.signCurrent(checker, using: choice) }
            }.disabled(choice == nil || loading || manager.busy || checker.phase == .checking)
        }
    }

    var body: some View {
        Section {
            if let inventory { details(inventory) }
            else if loading { Text(SigningText.reading.text) }
            HStack {
                Button(SigningText.refresh.text) { request += 1 }
                    .disabled(loading || manager.busy)
                Link(SigningText.help.text, destination: SigningText.guide(
                    language: Bundle.main.preferredLocalizations.first ?? "en"))
                if loading || (manager.signingCurrent && manager.busy) { ProgressView().controlSize(.small) }
            }
            if manager.signingCurrent, let message = manager.message {
                Text(message).font(.callout).foregroundStyle(manager.busy ? Color.secondary : Color.orange)
                    .textSelection(.enabled)
            }
        } header: {
            Text(SigningText.title.text)
        } footer: {
            Text(guidance.text).font(.footnote).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
        }
        .task(id: request) { await refresh() }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
            if !manager.busy { request += 1 }
        }
    }
}
