import Foundation
import StreamProtocol

let tree = String(repeating: "b", count: 40)
let installed = String(repeating: "a", count: 40)
let running = SillVersion("0.8.0")!
let now = Date()

func listing(_ channel: ForkChannel, version: String = "0.8.0", revision: String = tree,
             tag: String? = nil, url: String? = nil, draft: Bool = false, uploaded: Bool = true,
             digest: String = String(repeating: "3", count: 64), size: Int = 240) -> Data {
    let name = tag ?? (channel == .nightly ? "ios-nightly" : "ios-v\(version)")
    let asset = channel.asset
    let body: [String: Any] = [
        "tag_name": name, "draft": draft, "prerelease": channel == .nightly,
        "body": "Release notes\r\n<!-- sill-source: \(installed) -->\r\n<!-- sill-version: \(version) -->\r\n<!-- sill-tree: \(revision) -->",
        "assets": [
            ["name": asset, "state": uploaded ? "uploaded" : "starter", "size": size, "digest": "sha256:" + digest,
             "browser_download_url": url ?? "https://github.com/Silverhza/sill/releases/download/\(name)/\(asset)"]
        ]
    ]
    return try! JSONSerialization.data(withJSONObject: body)
}

func answer(_ listing: Data, status: Int = 200) -> UpdatePolicy.Answer {
    .http(status: status, body: listing, etag: nil, rateLimitReset: nil)
}

let suite = "SillForkTests-\(UUID().uuidString)"
let defaults = UserDefaults(suiteName: suite)!
defer { defaults.removePersistentDomain(forName: suite) }
let info = ["SillReleaseChannel": "nightly", "SillForkRevision": installed]
var catalog = ForkCatalog(defaults: defaults, info: info)
precondition(catalog.channel == .nightly)
precondition(catalog.channel.feed.absoluteString == "https://api.github.com/repos/Silverhza/sill/releases/tags/ios-nightly")
precondition(catalog.receive(answer(listing(.nightly, revision: installed)), running: running, now: now) == .upToDate(tag: "ios-nightly"))
precondition(catalog.update(for: running) == nil)
_ = catalog.receive(answer(listing(.nightly)), running: running, now: now)
precondition(catalog.update(for: running)?.signed == false)
precondition(catalog.release?.download.lastPathComponent == "Sill-Tailscale-macOS-nightly.zip")
catalog.select(.stable)
precondition(catalog.channel.feed.absoluteString == "https://api.github.com/repos/Silverhza/sill/releases/latest")
precondition(catalog.release == nil && catalog.lastCheck == nil)
_ = catalog.receive(answer(listing(.stable, version: "0.7.0")), running: running, now: now)
precondition(catalog.update(for: running)?.version == SillVersion("0.7.0"))
precondition(catalog.release?.download.lastPathComponent == "Sill-Tailscale-macOS.zip")
let relaunched = ForkCatalog(defaults: defaults, info: info)
precondition(relaunched.channel == .stable && relaunched.release?.offer.tag == "ios-v0.7.0")
let stable = ForkCatalog(defaults: defaults, info: ["SillReleaseChannel": "stable", "SillForkRevision": installed])
precondition(stable.update(for: running) == nil)
catalog.select(.nightly)
precondition(catalog.release?.offer.tag == "ios-nightly")
_ = catalog.receive(answer(Data(), status: 404), running: running, now: now)
precondition(catalog.release == nil)
for invalid in [
    listing(.stable, draft: true), listing(.stable, uploaded: false), listing(.nightly),
    listing(.stable, tag: "ios-v0.8.0/../../other"), listing(.stable, revision: "123"),
    listing(.stable, version: "0.8.0-alpha"), listing(.stable, url: "https://github.com/other/sill"),
    listing(.stable, url: "https://github.com@other.example/release")
] {
    precondition(ForkRelease(invalid, channel: .stable) == nil)
}
for channel in ForkChannel.allCases {
    let valid = answer(listing(channel))
    for code in [200, 403, 404, 429, 503] {
        var requests: [URL] = []
        let primary = code == 200 ? valid : answer(Data(), status: code)
        let result = await channel.check(now: Date(timeIntervalSince1970: 42)) { url in
            requests.append(url)
            return requests.count == 1 ? primary : valid
        }
        let fallback = [403, 429, 503].contains(code)
        let mirror = URL(string: "https://raw.githubusercontent.com/Silverhza/sill/feeds/mac-\(channel.rawValue).json?check=42")!
        precondition(requests == (fallback ? [channel.feed, mirror] : [channel.feed]))
        precondition(result == (fallback ? valid : primary))
    }
    let limited = answer(Data(), status: 403)
    for invalid in [answer(Data(), status: 404), .tooLarge, .redirected(host: "other.example"),
                    answer(listing(channel, draft: true)), answer(listing(channel, url: "https://other.example"))] {
        let result = await channel.check { $0 == channel.feed ? limited : invalid }
        precondition(result == limited)
    }
}
print("Fork update checks passed")

var beforeInstall = ForkCatalog(defaults: defaults, info: info)
beforeInstall.select(.nightly)
_ = beforeInstall.receive(answer(listing(.nightly, revision: installed)), running: running, now: now)
let freshInstall = ForkCatalog(defaults: defaults, info: ["SillReleaseChannel": "nightly", "SillForkRevision": tree])
precondition(freshInstall.release == nil && freshInstall.lastCheck == nil && freshInstall.channel == .nightly)

// A browser-only listing can never become a locally signed update. A fresh
// check must prove the same channel, release, build and exact ZIP.
let release = ForkRelease(listing(.nightly), channel: .nightly)!
precondition(release.installable && release.matches(release))
for other in [listing(.nightly, revision: installed), listing(.nightly, version: "0.9.0"),
              listing(.nightly, digest: String(repeating: "4", count: 64)), listing(.nightly, size: 245)] {
    precondition(!release.matches(ForkRelease(other, channel: .nightly)!))
}
precondition(!release.matches(ForkRelease(listing(.stable), channel: .stable)!))
for malformed in [listing(.nightly, size: 128 * 1024 * 1024 + 1), listing(.nightly, digest: ""),
                  listing(.nightly, digest: String(repeating: "z", count: 64))] {
    precondition(ForkRelease(malformed, channel: .nightly)?.installable != true)
}
let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
try FileManager.default.createDirectory(at: root, withIntermediateDirectories: false, attributes: [.posixPermissions:0o700])
defer {try? FileManager.default.removeItem(at: root)}
do {
    _ = try LocalArchive.stage(Data(repeating: 0, count: Int(release.size)), release:release, channel:.nightly, in:root)
    fatalError("accepted mismatching SHA-256")
} catch {}
let files = try FileManager.default.contentsOfDirectory(atPath: root.path)
precondition(files.isEmpty)
print("Local update identity, listing and ZIP checks passed")

// These tests simulate keychain results. They never request the user's keys.
let identity = LocalSignature.Identity(fingerprint: String(repeating: "1", count: 40),
                                       name: "Apple Development: Example", expiresAt: now.addingTimeInterval(60))
let second = LocalSignature.Identity(fingerprint: String(repeating: "2", count: 40), name: identity.name)
let old = LocalSignature.Identity(fingerprint: String(repeating: "3", count: 40), name: identity.name, expiresAt: now)
let temporary = SigningInventory(installed: nil, valid: [old, identity, second], now: now)
precondition(temporary.status() == .temporary && temporary.choices == [identity, second])
precondition(temporary.candidate(nil) == identity && temporary.candidate(second.fingerprint) == second)
precondition(temporary.candidate(old.fingerprint) == nil)
precondition(SigningInventory(installed: nil, valid: []).candidate(nil) == nil)
let signed = SigningInventory(installed: identity, valid: [second, identity], now: now)
precondition(signed.status(now: now) == .signed && signed.candidate(second.fingerprint) == nil)
precondition(signed.status(now: now.addingTimeInterval(61)) == .expired)
let missing = SigningInventory(installed: identity, valid: [second], now: now)
precondition(missing.status(now: now) == .missing && missing.candidate(nil) == nil)
precondition(SigningInventory(installed: old, valid: [], now: now).status(now: now) == .expired)

let tables = URL(fileURLWithPath: CommandLine.arguments[1])
for language in ["en", "zh-Hans", "zh-Hant", "ja", "ko", "de", "fr", "es", "pt-BR"] {
    let file = tables.appendingPathComponent(language + ".strings")
    let data = try Data(contentsOf: file)
    let table = try PropertyListSerialization.propertyList(from: data, format: nil) as! [String: String]
    precondition(Set(table.keys) == Set(SigningText.allCases.map(\.rawValue)))
    precondition(table.values.allSatisfy { !$0.isEmpty })
    let guide = SigningText.guide(language: language)
    precondition(guide.fragment == "mac-signing" && guide.host == "github.com")
    let path = String(guide.path.dropFirst("/Silverhza/sill/blob/main/".count))
    let repo = tables.deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
    let readme = try String(contentsOf: repo.appendingPathComponent(path), encoding: .utf8)
    precondition(readme.contains("name=\"mac-signing\"") || readme.contains("id=\"mac-signing\""))
    if ["en", "zh-Hans", "zh-Hant", "ja", "ko"].contains(language) {
        for key in ["title", "sign", "help", "refresh"] { precondition(readme.contains(table[key]!)) }
    } else {
        precondition(guide == SigningText.guide(language: "en"))
    }
}
print("Local signing states, certificate selection, languages and guide links passed")
