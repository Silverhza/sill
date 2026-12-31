import AppKit
import Darwin
import Foundation
import Observation
import Security
import SwiftUI

/// Swap two complete bundles on the same filesystem. Keep the old one until launch.
/// The installer never modifies a live bundle or requests administrator rights.
struct LocalSwap {
    static let installed = URL(fileURLWithPath: "/Applications/Sill.app", isDirectory: true)
    struct Failure: LocalizedError {
        let errorDescription: String?
        init(_ reason: String) { errorDescription = reason }
        init(_ en: String, _ zh: String) { errorDescription = updateWords(en, zh) }
    }

    private struct Stamp: Equatable {
        let device: dev_t
        let inode: ino_t
        let executable: ino_t

        init(_ url: URL) throws {
            var dir = stat(), file = stat()
            guard url.lastPathComponent == "Sill.app", lstat(url.path, &dir) == 0,
                  dir.st_mode & S_IFMT == S_IFDIR,
                  lstat(url.appendingPathComponent("Contents/MacOS/Sill").path, &file) == 0,
                  file.st_mode & S_IFMT == S_IFREG else {
                throw Failure("Check the location of Sill.app.", "请检查 Sill.app 的安装位置。")
            }
            device = dir.st_dev
            inode = dir.st_ino
            executable = file.st_ino
        }
    }

    let app: URL
    let directory: URL
    private let before: Stamp

    init(app: URL = Self.installed) throws {
        self.app = app
        before = try Stamp(app)
        let dir = try FileManager.default.url(for: .itemReplacementDirectory, in: .userDomainMask,
                                             appropriateFor: app, create: true)
        var s = stat()
        guard lstat(dir.path, &s) == 0, s.st_mode & S_IFMT == S_IFDIR, s.st_uid == getuid(),
              s.st_dev == before.device, chmod(dir.path, 0o700) == 0 else {
            throw Failure("Cannot create a private staging folder.", "无法创建私有暂存目录。")
        }
        directory = dir
    }

    /// Sign a private copy of exactly the application the user is running.
    /// No release lookup, download, preference change, or in-place signing.
    func copyForSigning() throws -> URL {
        let copy = directory.appendingPathComponent("Sill.app", isDirectory: true)
        guard try Stamp(app) == before, Self.sameProcessImage(getpid(), onDisk: app) else {
            throw Failure(SigningText.changed.text)
        }
        try FileManager.default.copyItem(at: app, to: copy)
        try LocalSignature.verifyLocalCopy(copy, matching: app)
        guard try Stamp(app) == before, Self.sameProcessImage(getpid(), onDisk: copy) else {
            throw Failure(SigningText.changed.text)
        }
        return copy
    }

    /// Only clean up a new download. Never discard the original after a failed rollback.
    func discard() {
        let staged = directory.appendingPathComponent("Sill.app")
        if (try? Stamp(staged)) != before { try? FileManager.default.removeItem(at: directory) }
    }

    @MainActor func replace(signer: String, launch: () async throws -> Void) async throws {
        let staged = directory.appendingPathComponent("Sill.app", isDirectory: true)
        let after = try Stamp(staged)
        guard try Stamp(app) == before, try LocalSignature.signer(of: staged) == signer,
              renamex_np(staged.path, app.path, UInt32(RENAME_SWAP)) == 0 else {
            throw Failure("Cannot replace this copy. Check App Management and folder permissions.",
                          "无法替换应用，请检查“应用管理”和目录权限。")
        }
        do {
            guard try Stamp(staged) == before, try Stamp(app) == after,
                  try LocalSignature.signer(of: app) == signer else {
                throw Failure("The installed signature changed.", "安装后的签名发生了变化。")
            }
            try await launch()
        } catch {
            guard (try? Stamp(app)) == after, (try? Stamp(staged)) == before,
                  renamex_np(staged.path, app.path, UInt32(RENAME_SWAP)) == 0 else {
                throw Failure("Automatic rollback failed. Check the old copy in \(directory.path)",
                              "自动恢复失败，请检查原应用目录 \(directory.path)")
            }
            throw error
        }
        try? FileManager.default.removeItem(at: directory)
    }

    // Both processes run only until Launch Services confirms the new copy
    // launched. The new host waits for the old one to release its listeners.
    // Sill rejects unrecognized command-line switches before AppKit starts.
    // Launch Services supplies this value only to the new process.
    private static let parentEnvironment = "SILL_LOCAL_UPDATE_PARENT_PID"

    @MainActor static func startReplacement() async throws {
        let config = NSWorkspace.OpenConfiguration()
        config.createsNewApplicationInstance = true
        config.activates = false
        config.addsToRecentItems = false
        config.allowsRunningApplicationSubstitution = false
        config.environment = [parentEnvironment: String(getpid())]
        let child = try await NSWorkspace.shared.openApplication(at: installed, configuration: config)
        let deadline = Date().addingTimeInterval(15)
        while !child.isFinishedLaunching && !child.isTerminated && Date() < deadline {
            try await Task.sleep(nanoseconds: 100_000_000)
        }
        guard child.processIdentifier != getpid(), !child.isTerminated, child.isFinishedLaunching,
              child.bundleURL?.standardizedFileURL.path == installed.path,
              sameProcessImage(child.processIdentifier, onDisk: installed) else {
            throw Failure("The new app could not start. The update was cancelled.",
                          "新版本未能启动，已取消本次更新。")
        }
    }

    static func sameProcessImage(_ pid: pid_t, onDisk app: URL) -> Bool {
        var guest: SecCode?, running: SecStaticCode?, disk: SecStaticCode?
        let attributes = [kSecGuestAttributePid as String: NSNumber(value: pid)] as CFDictionary
        func identifier(_ code: SecStaticCode) -> Data? {
            var info: CFDictionary?
            guard SecCodeCopySigningInformation(code, [], &info) == errSecSuccess else { return nil }
            return (info as? [String: Any])?[kSecCodeInfoUnique as String] as? Data
        }
        guard SecCodeCopyGuestWithAttributes(nil, attributes, [], &guest) == errSecSuccess, let guest,
              SecCodeCopyStaticCode(guest, [], &running) == errSecSuccess, let running,
              SecStaticCodeCreateWithPath(app as CFURL, [], &disk) == errSecSuccess, let disk,
              let expected = identifier(disk) else { return false }
        return identifier(running) == expected
    }

    @MainActor static func waitForPrevious(then start: @escaping @MainActor () -> Void) -> Bool {
        guard let text = ProcessInfo.processInfo.environment[parentEnvironment],
              let pid = pid_t(text), pid > 1, pid != getpid(),
              let old = NSRunningApplication(processIdentifier: pid),
              old.bundleIdentifier == Bundle.main.bundleIdentifier else { return false }
        let deadline = Date().addingTimeInterval(30)
        let timer = Timer(timeInterval: 0.2, repeats: true) { timer in
            MainActor.assumeIsolated {
                if old.isTerminated || (kill(pid, 0) != 0 && errno == ESRCH) {
                    timer.invalidate()
                    start()
                } else if Date() >= deadline {
                    timer.invalidate()
                    NSApp.terminate(nil)
                }
            }
        }
        RunLoop.main.add(timer, forMode: .common)
        return true
    }
}

/// A local, user-initiated operation. Neither scheduled checks nor an update
/// feed can request a signature. The installed app pins subsequent updates.
@MainActor @Observable
final class LocalUpdate {
    private(set) var busy = false
    private(set) var signingCurrent = false
    var message: String?
    @ObservationIgnored var available: () -> Bool = { false }
    @ObservationIgnored var hold: (Bool) -> Int = { _ in 1 }

    private func confirm(_ choices: [LocalSignature.Identity], release: ForkRelease,
                         channel: ForkChannel) async -> LocalSignature.Identity? {
        guard let window = NSApp.keyWindow else { return nil }
        let alert = NSAlert()
        alert.messageText = updateWords("Sign and restart Sill?", "使用本机证书安装并重启 Sill？")
        let source = "Silverhza/sill · " + channel.title + " " + release.versionString + " · " + release.tree.prefix(8)
        let text = updateWords("Only proceed if you trust this GitHub release. The private key stays on this Mac.",
                               "请确认你信任此 GitHub 版本。私钥保留在这台 Mac。")
        let notice = updateWords("You may need to grant permissions again after changing identities.", "首次更换签名身份后，可能需要重新授权。")
        alert.informativeText = String(source) + "\n\n" + text + "\n" + notice
        let picker = NSPopUpButton(frame: NSRect(x: 0, y: 0, width: 360, height: 28))
        for id in choices { picker.addItem(withTitle: id.name + " · " + String(id.fingerprint.suffix(8))) }
        alert.accessoryView = picker
        alert.addButton(withTitle: updateWords("Sign & Install", "签名并安装"))
        alert.addButton(withTitle: updateWords("Cancel", "取消"))
        guard await alert.beginSheetModal(for: window) == .alertFirstButtonReturn, choices.indices.contains(picker.indexOfSelectedItem) else { return nil }
        return choices[picker.indexOfSelectedItem]
    }

    private func confirmCurrent(_ id: LocalSignature.Identity) async -> Bool {
        guard let window = NSApp.keyWindow else { return false }
        let alert = NSAlert()
        alert.messageText = SigningText.confirm.text
        alert.informativeText = id.name + " · " + id.fingerprint.suffix(8) + "\n\n" + SigningText.notice.text
        alert.addButton(withTitle: SigningText.sign.text)
        alert.addButton(withTitle: SigningText.cancel.text)
        return await alert.beginSheetModal(for: window) == .alertFirstButtonReturn
    }

    private enum Action {
        case installed(LocalSignature.Identity)
        case update(ForkRelease)
    }

    func start(_ checker: UpdateChecker, release: ForkRelease) {
        perform(.update(release), checker: checker)
    }

    func signCurrent(_ checker: UpdateChecker, using identity: LocalSignature.Identity) {
        perform(.installed(identity), checker: checker)
    }

    private func perform(_ action: Action, checker: UpdateChecker) {
        guard !busy else { return }
        busy = true
        if case .installed = action { signingCurrent = true } else { signingCurrent = false }
        message = nil
        let channel = checker.catalog.channel
        Task {
            defer { busy = false }
            do {
                let app = LocalSwap.installed
                guard Bundle.main.bundleURL.standardizedFileURL.path == app.path,
                      Bundle.main.bundleIdentifier == "me.saffer.sill.mac",
                      !checker.configuration.testPattern, !checker.configuration.testFeed,
                      LocalSwap.sameProcessImage(getpid(), onDisk: app) else {
                    throw LocalSwap.Failure(SigningText.location.text)
                }
                let occupied = LocalSwap.Failure(SigningText.occupied.text)
                guard available() else { throw occupied }
                let inventory = try await Task.detached { try SigningInventory.read(app) }.value
                let swap = try LocalSwap()
                defer { swap.discard() }
                let staged: URL
                let identity: LocalSignature.Identity
                let stale = LocalSwap.Failure("The release changed or could not be verified. Check for updates again.",
                                              "发布版本已变化或无法验证，请重新检查更新。")
                switch action {
                case .installed(let selected):
                    guard let current = inventory.candidate(selected.fingerprint), current == selected else {
                        throw LocalSwap.Failure(SigningText.changed.text)
                    }
                    guard await confirmCurrent(current) else { return }
                    guard available() else { throw occupied }
                    identity = current
                    message = SigningText.working.text
                    staged = try await Task.detached { try swap.copyForSigning() }.value
                case .update(let release):
                    guard checker.offer != nil, release.installable else { throw stale }
                    if let old = inventory.installed {
                        guard let match = inventory.choices.first(where: { $0.fingerprint == old.fingerprint }) else {
                            throw LocalSwap.Failure(inventory.status() == .expired ? SigningText.expiredHelp.text : SigningText.restore.text)
                        }
                        identity = match
                    } else {
                        guard !inventory.choices.isEmpty else { throw LocalSwap.Failure(SigningText.unavailable.text) }
                        guard let picked = await confirm(inventory.choices, release: release, channel: channel) else { return }
                        identity = picked
                    }
                    message = updateWords("Downloading and verifying…", "正在下载并验证…")
                    guard checker.catalog.channel == channel, let verified = await checker.freshRelease(channel),
                          release.matches(verified) else { throw stale }
                    staged = try await LocalArchive.prepare(release: verified, channel: channel, in: swap.directory)
                }
                message = SigningText.working.text
                try await Task.detached {
                    try LocalSignature.sign(staged, using: identity, matching: app)
                }.value
                if case .update(let release) = action {
                    guard checker.catalog.channel == channel, checker.offer != nil,
                          checker.catalog.release?.matches(release) == true else { throw stale }
                }
                guard available() else { throw occupied }
                guard hold(true) == 0 else { _ = hold(false); throw occupied }
                do {
                    guard available() else { throw occupied }
                    try await swap.replace(signer: identity.fingerprint, launch: LocalSwap.startReplacement)
                } catch {
                    _ = hold(false)
                    throw error
                }
                message = SigningText.restarting.text
                let quit = Timer(timeInterval: 0.1, repeats: false) { _ in
                    MainActor.assumeIsolated { NSApp.terminate(nil) }
                }
                RunLoop.main.add(quit, forMode: .common)
            } catch {
                message = (error as? LocalizedError)?.errorDescription ?? SigningText.failed.text
            }
        }
    }
}

struct LocalInstallButton: View {
    let checker: UpdateChecker
    let release: ForkRelease
    var body: some View {
        HStack {
            if checker.localUpdate.busy && !checker.localUpdate.signingCurrent { ProgressView().controlSize(.small) }
            Button(updateWords("Update & Restart", "更新并重启")) {
                checker.localUpdate.start(checker, release: release)
            }.disabled(checker.localUpdate.busy)
        }
    }
}
