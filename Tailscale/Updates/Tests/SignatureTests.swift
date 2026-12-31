// Standalone test. Compile with LocalSignature.swift only. Never lists or
// uses identities from the user's keychain.
import Foundation
import Security

func updateWords(_ english: String, _ chinese: String) -> String { english }

@main
enum SignatureTests {
    private static func certificateMetadata() throws {
        // Public test fixture from Go's crypto/x509/testdata/policy_root2.pem.
        // Read the certificate directly without installing or trusting it.
        let base64 = """
        MIIBeDCCAR6gAwIBAgIBATAKBggqhkjOPQQDAjAYMRYwFAYDVQQDEw1Qb2xpY3kg
        Um9vdCAyMCAXDTAwMDEwMTAwMDAwMFoYDzIxMDAwMTAxMDAwMDAwWjAYMRYwFAYD
        VQQDEw1Qb2xpY3kgUm9vdCAyMFkwEwYHKoZIzj0CAQYIKoZIzj0DAQcDQgAEJnal
        2JdRr2O8t43E0yujFVyEK+OE6goUWCOiHlfbSAeoyLDmPkKJdW5PMf+wORRjp1Fh
        VSxADxD0icD53Y6JbaNXMFUwDgYDVR0PAQH/BAQDAgIEMBMGA1UdJQQMMAoGCCsG
        AQUFBwMBMA8GA1UdEwEB/wQFMAMBAf8wHQYDVR0OBBYEFNBp56Afsnjet1jLYZ4e
        lIdRx3USMAoGCCqGSM49BAMCA0gAMEUCIQDm9rw9ODVtJUPBn2lWoK8s7ElbyY4/
        Gc2thHR50UUzbgIgKRenEDhKiBR6cGC77RaIiaaafW8b7HMd7obuZdDU/58=
        """
        let der = Data(base64Encoded: base64, options: .ignoreUnknownCharacters)!
        let certificate = SecCertificateCreateWithData(nil, der as CFData)!
        let identity = try LocalSignature.certificateIdentity(certificate)
        let expiry = Date(timeIntervalSince1970: 4_102_444_800) // 2100-01-01 UTC
        precondition(identity.name == "Policy Root 2")
        precondition(identity.fingerprint == "5BB3A29F538E9C89B72E1EEE15A052046661E206")
        precondition(identity.expiresAt == expiry)
        precondition(LocalSignature.expiryFromProperties(certificate) == expiry)
        let plain = LocalSignature.Identity(fingerprint: identity.fingerprint, name: identity.name)
        let other = LocalSignature.Identity(fingerprint: String(repeating: "1", count: 40), name: identity.name)
        precondition(identity == plain && identity != other)
        let results = LocalSignature.withDates([other, plain], certificates: [certificate])
        precondition(results == [other, plain])
        precondition(results[0].expiresAt == nil && results[1].expiresAt == expiry)
        precondition(LocalSignature.withDates([], certificates: [certificate]).isEmpty)
    }

    static func main() throws {
        try certificateMetadata()
        let hex = String(repeating: "01abcdef", count: 5)
        let name = "Apple Development: Example User (TESTID)"
        let output = """
          1) \(hex) "\(name)"
          2) \(hex.uppercased()) "\(name)"
          3) \(String(repeating: "E", count: 40)) "Developer ID Application: Example"
          4) \(String(repeating: "D", count: 40)) "Apple Development: Expired" (CSSMERR_TP_CERT_EXPIRED)
          5) \(String(repeating: "C", count: 40)) "Example Apple Development: wrong prefix"
          6) \(hex.dropLast()) "Apple Development: Invalid"
          7) \(String(repeating: "G", count: 40)) "Apple Development: Not hex"
             2 valid identities found
        """
        let expected = LocalSignature.Identity(fingerprint: hex.uppercased(), name: name)
        precondition(LocalSignature.parseIdentities(output) == [expected])
        precondition(LocalSignature.parseIdentities("  0 valid identities found").isEmpty)

        let fs = FileManager.default
        let base = fs.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? fs.removeItem(at: base) }
        let app = base.appendingPathComponent("Sill.app")
        let contents = app.appendingPathComponent("Contents")
        let macOS = contents.appendingPathComponent("MacOS")
        try fs.createDirectory(at: macOS, withIntermediateDirectories: true)
        // Build a temporary executable with the same two slices as Sill.
        let source = base.appendingPathComponent("test.c")
        try Data("int main(void) { return 0; }".utf8).write(to: source)
        let build = Process()
        build.executableURL = URL(fileURLWithPath: "/usr/bin/xcrun")
        build.arguments = ["clang", "-arch", "arm64", "-arch", "x86_64", source.path,
                           "-o", macOS.appendingPathComponent("Sill").path]
        try build.run()
        build.waitUntilExit()
        precondition(build.terminationStatus == 0)

        let plist = contents.appendingPathComponent("Info.plist")
        func fixture(_ url: URL, version: String = "1", identifier: String = "me.saffer.sill.mac",
                     hardened: Bool = true, debug: Bool = false) throws {
            let data = try PropertyListSerialization.data(fromPropertyList: [
                "CFBundleIdentifier": identifier, "CFBundlePackageType": "APPL",
                "CFBundleExecutable": "Sill", "CFBundleVersion": version
            ], format: .xml, options: 0)
            try data.write(to: url.appendingPathComponent("Contents/Info.plist"))
            var flags = hardened ? ["--options", "runtime"] : []
            if debug {
                let file = base.appendingPathComponent("test.entitlements")
                try PropertyListSerialization.data(fromPropertyList: ["com.apple.security.get-task-allow": true],
                                                   format: .xml, options: 0).write(to: file)
                flags += ["--entitlements", file.path]
            }
            let task = Process()
            task.executableURL = URL(fileURLWithPath: "/usr/bin/codesign")
            task.arguments = ["--force", "--timestamp=none", "--sign", "-"] + flags + [url.path]
            try task.run()
            task.waitUntilExit()
            precondition(task.terminationStatus == 0)
        }
        try fixture(app)
        let signer = try LocalSignature.signer(of: app)
        precondition(signer == nil)
        let installed = try LocalSignature.installedIdentity(of: app)
        precondition(installed == nil)
        let copy = base.appendingPathComponent("staged/Sill.app")
        try fs.createDirectory(at: copy.deletingLastPathComponent(), withIntermediateDirectories: true)
        func stage() throws {
            if fs.fileExists(atPath: copy.path) { try fs.removeItem(at: copy) }
            try fs.copyItem(at: app, to: copy)
        }
        func mustReject(_ candidate: URL, _ reason: String) {
            do {
                try LocalSignature.verifyLocalCopy(candidate, matching: app)
                fatalError("accepted " + reason)
            } catch {}
        }
        try stage()
        try LocalSignature.verifyLocalCopy(copy, matching: app)
        mustReject(app, "the installed app as its own staging directory")
        let copiedPlist = copy.appendingPathComponent("Contents/Info.plist")
        try fs.removeItem(at: copiedPlist)
        try fs.linkItem(at: plist, to: copiedPlist)
        mustReject(copy, "a hard link into the installed app")
        try fs.removeItem(at: copiedPlist)
        try fs.createSymbolicLink(at: copiedPlist, withDestinationURL: plist)
        mustReject(copy, "a symbolic link into the installed app")
        try stage()
        try fixture(copy, version: "2")
        let otherBuild = try LocalSignature.installedIdentity(of: copy)
        precondition(otherBuild == nil)
        mustReject(copy, "a different build")
        try fixture(app, hardened: false)
        try stage()
        mustReject(copy, "missing hardened runtime")
        try fixture(app, debug: true)
        try stage()
        mustReject(copy, "debug entitlements")
        try fixture(app, identifier: "local.example.SignatureTests")
        try stage()
        mustReject(copy, "another bundle identifier")
        try (Data(contentsOf: plist) + Data([10])).write(to: plist)
        do {
            _ = try LocalSignature.installedIdentity(of: app)
            fatalError("accepted changed bundle metadata")
        } catch {}
        print("Local signature tests passed")
    }
}
