import Foundation
import Security

/// Called off the main thread, after the installer has verified and extracted
/// the release into a private directory. Only the staged copy is ever signed.
enum LocalSignature {
    struct Identity: Sendable, Equatable {
        let fingerprint: String
        let name: String
    }

    private enum Failure: LocalizedError {
        case inventory, identity, unsafeCopy, invalid, signing, changed

        var errorDescription: String? {
            switch self {
            case .inventory:
                updateWords("Could not list Apple Development identities.", "无法读取 Apple Development 签名身份。")
            case .identity:
                updateWords("The selected Apple Development identity is unavailable.", "所选 Apple Development 签名身份不可用。")
            case .unsafeCopy:
                updateWords("Sill needs a separate, freshly extracted app to sign.", "只能对单独解压的 Sill 应用副本进行签名。")
            case .invalid:
                updateWords("The application signature could not be verified.", "无法验证应用签名。")
            case .signing:
                updateWords("Local signing failed. Check the selected identity and key access.", "本机签名失败。请检查签名身份和密钥访问权限。")
            case .changed:
                updateWords("The signing identity or designated requirement changed. The installed app was left in place.",
                            "签名身份或指定代码要求已变更。已保留当前安装的应用。")
            }
        }
    }

    // No shell and no diagnostic text in logs or user-visible errors.
    private static func run(_ executable: String, _ arguments: [String], input: Data? = nil,
                            failure: Failure) throws -> Data {
        let task = Process()
        task.executableURL = URL(fileURLWithPath: executable)
        task.arguments = arguments
        task.environment = ["PATH": "/usr/bin:/bin", "LC_ALL": "C"]
        let output = Pipe()
        let source = Pipe()
        task.standardOutput = output
        task.standardError = FileHandle.nullDevice
        if input != nil { task.standardInput = source } else { task.standardInput = FileHandle.nullDevice }
        do {
            try task.run()
            if let input {
                defer { try? source.fileHandleForWriting.close() }
                try source.fileHandleForWriting.write(contentsOf: input)
            }
            let data = try output.fileHandleForReading.readToEnd() ?? Data()
            task.waitUntilExit()
            guard task.terminationReason == .exit, task.terminationStatus == 0 else { throw failure }
            return data
        } catch {
            if task.isRunning { task.terminate() }
            throw failure
        }
    }

    static func parseIdentities(_ listing: String) -> [Identity] {
        var seen = Set<String>()
        return listing.split(whereSeparator: \.isNewline).compactMap { line in
            let fields = line.trimmingCharacters(in: .whitespaces).split(maxSplits: 2, whereSeparator: \.isWhitespace)
            guard fields.count == 3, fields[0].last == ")", Int(fields[0].dropLast()) != nil,
                  fields[1].utf8.count == 40, fields[1].allSatisfy({ $0.isASCII && $0.isHexDigit }),
                  fields[2].hasPrefix("\"Apple Development: "), fields[2].hasSuffix("\"") else { return nil }
            let name = String(fields[2].dropFirst().dropLast())
            let hash = fields[1].uppercased()
            guard name.count > "Apple Development: ".count, !name.contains("\""),
                  !name.unicodeScalars.contains(where: CharacterSet.controlCharacters.contains),
                  seen.insert(hash).inserted else { return nil }
            return Identity(fingerprint: hash, name: name)
        }
    }

    static func identities() throws -> [Identity] {
        let result = try run("/usr/bin/security", ["find-identity", "-v", "-p", "codesigning"], failure: .inventory)
        guard let listing = String(data: result, encoding: .utf8) else { throw Failure.inventory }
        return parseIdentities(listing)
    }

    private static let strict = SecCSFlags(rawValue: kSecCSCheckAllArchitectures | kSecCSCheckNestedCode |
        kSecCSStrictValidate | kSecCSRestrictSymlinks | kSecCSRestrictSidebandData | SecCSFlags.noNetworkAccess.rawValue)

    private struct Checked {
        let code: SecStaticCode
        let identifier: String
        let fingerprint: String?
        let hardened: Bool
        let entitlements: [String: Any]

        init(_ url: URL) throws {
            var ref: SecStaticCode?
            var info: CFDictionary?
            let options = SecCSFlags(rawValue: kSecCSSigningInformation | kSecCSContentInformation)
            let verify = url.pathExtension == "app" ? strict.union(SecCSFlags(rawValue: kSecCSRestrictToAppLike)) : strict
            guard SecStaticCodeCreateWithPath(url as CFURL, [], &ref) == errSecSuccess, let ref,
                  SecStaticCodeCheckValidity(ref, verify, nil) == errSecSuccess,
                  SecCodeCopySigningInformation(ref, options, &info) == errSecSuccess,
                  let list = info as? [String: Any],
                  let id = list[kSecCodeInfoIdentifier as String] as? String,
                  let bits = list[kSecCodeInfoFlags as String] as? NSNumber else { throw Failure.invalid }
            code = ref
            identifier = id
            let flags = SecCodeSignatureFlags(rawValue: bits.uint32Value)
            hardened = flags.contains(.runtime)
            entitlements = list[kSecCodeInfoEntitlementsDict as String] as? [String: Any] ?? [:]
            if flags.contains(.adhoc) {
                fingerprint = nil
            } else {
                guard let leaf = (list[kSecCodeInfoCertificates as String] as? [SecCertificate])?.first else {
                    throw Failure.invalid
                }
                // Match the SHA-1 label used by security and codesign. Only the
                // public certificate is passed to the system digest tool.
                let hash = try run("/usr/bin/openssl", ["dgst", "-sha1", "-binary"],
                                   input: SecCertificateCopyData(leaf) as Data, failure: .invalid)
                guard hash.count == 20 else { throw Failure.invalid }
                let hex = hash.map { String(format: "%02X", $0) }.joined()
                try Self.check(ref, requirement: "certificate leaf = H\"\(hex)\"")
                fingerprint = hex
            }
        }

        static func check(_ code: SecStaticCode, requirement: String) throws {
            var req: SecRequirement?
            guard SecRequirementCreateWithString(requirement as CFString, [], &req) == errSecSuccess, let req,
                  SecStaticCodeCheckValidity(code, strict, req) == errSecSuccess else { throw Failure.invalid }
        }

        func accepts(_ other: Checked) throws {
            var req: SecRequirement?
            guard SecCodeCopyDesignatedRequirement(code, [], &req) == errSecSuccess, let req,
                  SecStaticCodeCheckValidity(other.code, strict, req) == errSecSuccess else { throw Failure.changed }
        }
    }

    static func signer(of app: URL) throws -> String? {
        try Checked(app).fingerprint
    }

    private static func checkCopy(_ app: URL, installed: URL) throws {
        let fs = FileManager.default
        var relation = FileManager.URLRelationship.other
        do {
            guard app.isFileURL, installed.isFileURL, app.lastPathComponent == "Sill.app" else { throw Failure.unsafeCopy }
            let old = installed.resolvingSymlinksInPath()
            let copy = app.resolvingSymlinksInPath()
            try fs.getRelationship(&relation, ofDirectoryAt: old, toItemAt: copy)
            guard relation == .other else { throw Failure.unsafeCopy }
            try fs.getRelationship(&relation, ofDirectoryAt: copy, toItemAt: old)
            guard relation == .other else { throw Failure.unsafeCopy }
            // A fresh extraction has neither symlinks nor shared regular files.
            func visit(_ item: URL) throws {
                let attributes = try fs.attributesOfItem(atPath: item.path)
                let kind = attributes[.type] as? FileAttributeType
                if kind == .typeDirectory {
                    for child in try fs.contentsOfDirectory(at: item, includingPropertiesForKeys: nil) { try visit(child) }
                } else if kind != .typeRegular || (attributes[.referenceCount] as? NSNumber)?.intValue != 1 {
                    throw Failure.unsafeCopy
                }
            }
            try visit(app)
        } catch { throw Failure.unsafeCopy }
    }

    static func sign(_ app: URL, using identity: Identity, matching installed: URL) throws {
        try checkCopy(app, installed: installed)
        let old = try Checked(installed)
        let target = try Checked(app)
        guard old.identifier == "me.saffer.sill.mac", target.identifier == old.identifier,
              old.fingerprint == nil || old.fingerprint == identity.fingerprint else { throw Failure.changed }
        guard try identities().contains(identity) else { throw Failure.identity }

        func signCopy(_ url: URL) throws -> Checked {
            _ = try run("/usr/bin/codesign", ["--force", "--options", "runtime", "--timestamp=none",
                                              "--sign", identity.fingerprint, url.path], failure: .signing)
            let signed = try Checked(url)
            guard signed.fingerprint == identity.fingerprint, signed.hardened, signed.entitlements.isEmpty else {
                throw Failure.signing
            }
            try Checked.check(signed.code, requirement: "anchor apple generic")
            return signed
        }

        let driver = app.appendingPathComponent("Contents/Library/Audio/Sill Microphone.driver")
        if FileManager.default.fileExists(atPath: driver.path) { _ = try signCopy(driver) }
        let signed = try signCopy(app)
        guard signed.identifier == old.identifier else { throw Failure.changed }
        if old.fingerprint != nil {
            try old.accepts(signed)
            try signed.accepts(old)
        }
    }
}
