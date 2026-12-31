import Foundation
import StreamProtocol
import SwiftUI

func updateWords(_ english: String, _ chinese: String) -> String {
    Locale.preferredLanguages.first?.hasPrefix("zh") == true ? chinese : english
}

enum ForkChannel: String, CaseIterable {
    case stable, nightly

    var title: String { self == .stable ? updateWords("Stable", "稳定版") : updateWords("Nightly", "每夜版") }
    var feed: URL {
        let route = self == .stable ? "latest" : "tags/ios-nightly"
        return URL(string: "https://api.github.com/repos/Silverhza/sill/releases/\(route)")!
    }
    var asset: String { self == .stable ? "Sill-Tailscale-macOS.zip" : "Sill-Tailscale-macOS-nightly.zip" }

    // Anonymous GitHub API quotas are shared by everyone behind a public IP.
    // Only use a valid mirror response, preserving the API's original error
    // and reset time when the mirror is missing, stale for this tag or invalid.
    @MainActor
    func check(now: Date = Date(), _ fetch: (URL) async -> UpdatePolicy.Answer) async -> UpdatePolicy.Answer {
        let first = await fetch(feed)
        guard case .http(let status, _, _, _) = first,
              status == 403 || status == 429 || (500...599).contains(status) else { return first }
        // Raw GitHub caches a moving branch for five minutes. A stale tree
        // would offer the previous build as an update just after installing.
        let mirror = URL(string: "https://raw.githubusercontent.com/Silverhza/sill/feeds/mac-\(rawValue).json?check=\(Int(now.timeIntervalSince1970))")!
        let fallback = await fetch(mirror)
        guard case .http(200, let data, _, _) = fallback,
              ForkRelease(data, channel: self) != nil else { return first }
        return fallback
    }
}

struct ForkRelease {
    private struct Listing: Decodable {
        struct Asset: Decodable {
            let name, state, browser_download_url: String
            let size: Int64
            let digest: String?
        }
        let tag_name, body: String
        let prerelease, draft: Bool
        let assets: [Asset]
    }

    let tree: String
    let offer: UpdatePolicy.Offer
    let download: URL
    let versionString, source, digest: String
    let size: Int64

    // Reading a listing and opening a browser are still possible for older
    // releases. Signing always requires complete metadata from a fresh check.
    var installable: Bool {
        size > 0 && size <= 128 * 1024 * 1024 &&
        digest.range(of: #"^[a-f0-9]{64}$"#, options: .regularExpression) != nil && digest.utf8.count == 64 &&
        source.range(of: #"^[a-f0-9]{40}$"#, options: .regularExpression) != nil && source.utf8.count == 40
    }

    func matches(_ other: Self) -> Bool {
        installable && other.installable && download == other.download &&
        digest == other.digest && size == other.size && versionString == other.versionString &&
        tree == other.tree && source == other.source
    }

    // Treat the API response and the cached copy as untrusted. Never take a URL
    // from either. The only downloads we offer are the two Mac archives.
    init?(_ data: Data, channel: ForkChannel) {
        guard data.count <= UpdatePolicy.maxBody,
              let listing = try? JSONDecoder().decode(Listing.self, from: data),
              !listing.draft, listing.prerelease == (channel == .nightly) else { return nil }
        func marker(_ key: String) -> String? {
            let prefix = "<!-- sill-\(key): "
            let matches = listing.body.split(whereSeparator: \.isNewline).filter {
                $0.hasPrefix(prefix) && $0.hasSuffix(" -->")
            }
            guard matches.count == 1 else { return nil }
            return String(matches[0].dropFirst(prefix.count).dropLast(4))
        }
        let tag = listing.tag_name
        guard let tree = marker("tree"), tree.utf8.count == 40,
              tree.utf8.allSatisfy({ (48...57).contains($0) || (97...102).contains($0) }),
              let number = marker("version"),
              number.range(of: #"^[0-9]{1,9}\.[0-9]{1,9}\.[0-9]{1,9}$"#, options: .regularExpression) != nil,
              let version = SillVersion(number),
              tag == (channel == .stable ? "ios-v\(number)" : "ios-nightly") else { return nil }
        let root = "https://github.com/Silverhza/sill/releases"
        let archive = "\(root)/download/\(tag)/\(channel.asset)"
        let assets = listing.assets.filter { $0.name == channel.asset }
        guard assets.count == 1, let asset = assets.first, asset.state == "uploaded",
              asset.size > 0, asset.browser_download_url == archive else { return nil }
        self.tree = tree
        versionString = number
        source = marker("source") ?? ""
        size = asset.size
        digest = asset.digest.flatMap { $0.hasPrefix("sha256:") ? String($0.dropFirst(7)) : nil } ?? ""
        // The menu opens the release notes. Only an explicit click in Settings
        // downloads a ZIP. Upstream's unattended installer requires its own keys.
        offer = UpdatePolicy.Offer(version: version, tag: tag, url: URL(string: "\(root)/tag/\(tag)")!)
        download = URL(string: archive)!
    }
}

struct ForkCatalog {
    private static let preference = "sill.fork.update.channel"
    private let defaults: UserDefaults
    let installed: ForkChannel
    let revision: String?
    private(set) var channel: ForkChannel
    private(set) var release: ForkRelease?
    private(set) var lastCheck: Date?
    private var prefix: String { "sill.fork.update.\(channel.rawValue)." }

    init(defaults: UserDefaults, info: [String: Any] = Bundle.main.infoDictionary ?? [:]) {
        self.defaults = defaults
        installed = ForkChannel(rawValue: info["SillReleaseChannel"] as? String ?? "") ?? .stable
        revision = info["SillForkRevision"] as? String
        channel = defaults.string(forKey: Self.preference).flatMap(ForkChannel.init) ?? installed
        // A manual replacement can leave yesterday's offer in preferences.
        // Invalidate only the installed channel's update cache, once per tree.
        let cache = "sill.fork.update.\(installed.rawValue)."
        if let revision, defaults.string(forKey: cache + "installed") != revision {
            defaults.set(revision, forKey: cache + "installed")
            defaults.removeObject(forKey: cache + "listing")
            defaults.removeObject(forKey: cache + "checked")
        }
        restore()
    }

    private mutating func restore() {
        lastCheck = defaults.object(forKey: prefix + "checked") as? Date
        release = defaults.data(forKey: prefix + "listing").flatMap { ForkRelease($0, channel: channel) }
    }

    mutating func select(_ selected: ForkChannel) {
        channel = selected
        defaults.set(channel.rawValue, forKey: Self.preference)
        restore()
    }

    func update(for running: SillVersion?) -> UpdatePolicy.Offer? {
        guard let running, let release else { return nil }
        // An explicit channel switch can offer an older stable version. Within
        // a channel, a new tree can mean a rebuild of the same version.
        if channel == installed {
            guard release.offer.version >= running else { return nil }
            if release.offer.version == running && (revision == nil || revision == release.tree) { return nil }
        }
        return release.offer
    }

    mutating func receive(_ answer: UpdatePolicy.Answer, running: SillVersion, now: Date) -> UpdatePolicy.Outcome {
        if case .http(let status, let body, _, _) = answer, status == 200 || status == 404 {
            lastCheck = now
            defaults.set(now, forKey: prefix + "checked")
            release = status == 200 ? ForkRelease(body, channel: channel) : nil
            defaults.set(release == nil ? nil : body, forKey: prefix + "listing")
            guard let release else {
                return status == 404 ? .noRelease : .notARelease("missing or invalid Mac archive")
            }
            return update(for: running).map(UpdatePolicy.Outcome.newer) ?? .upToDate(tag: release.offer.tag)
        }
        let (outcome, _) = UpdatePolicy.interpret(answer, stored: .init(), running: running, now: now, anyReleaseURL: false)
        if outcome.answered {
            lastCheck = now
            defaults.set(now, forKey: prefix + "checked")
        }
        return outcome
    }
}

@MainActor
struct ForkUpdatesSection: View {
    let checker: UpdateChecker
    @Binding var automatic: Bool

    var body: some View {
        let catalog = checker.catalog
        let pane = checker.pane
        Section {
            Picker(updateWords("Update channel", "更新通道"),
                   selection: Binding(get: { checker.catalog.channel }, set: { checker.selectChannel($0) })) {
                ForEach(ForkChannel.allCases, id: \.self) { Text($0.title).tag($0) }
            }
            .disabled(checker.phase == .checking || checker.localUpdate.busy)
            Toggle(updateWords("Check for updates automatically", "自动检查更新"), isOn: $automatic)
            LabeledContent {
                Button(updateWords("Check Now", "立即检查")) { checker.checkNow() }
                    .disabled(!pane.canCheck || checker.localUpdate.busy)
            } label: {
                Text(pane.line)
                    .foregroundStyle(pane.failed ? Color.orange : Color.primary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            if let release = catalog.release, checker.offer != nil, checker.phase == .idle {
                let label = "\(catalog.channel.title) \(release.offer.version) · \(release.tree.prefix(8))"
                LabeledContent(label) {
                    Link(updateWords("Release notes", "发行说明"), destination: release.offer.url)
                    Link(updateWords("Download ZIP", "下载 ZIP"), destination: release.download)
                }
                if release.installable {
                    LocalInstallButton(checker: checker, release: release)
                }
            }
            if !checker.localUpdate.signingCurrent, let message = checker.localUpdate.message {
                Text(message).font(.callout).foregroundStyle(.secondary).textSelection(.enabled)
            }
        } footer: {
            let revision = String(catalog.revision?.prefix(8) ?? "")
            Text(updateWords("Installed \(catalog.installed.title) \(revision). Automatic checks run daily. Use the same local Apple Development identity for each update to help retain permissions. A manual ZIP replacement changes that identity.",
                             "当前为\(catalog.installed.title) \(revision)。开启自动检查后每天查询一次。每次更新使用同一本机 Apple Development 证书有助于保留授权。手动用 ZIP 覆盖会改变签名身份。"))
                .font(.footnote).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
        }
        SigningSettings(checker: checker)
    }
}
