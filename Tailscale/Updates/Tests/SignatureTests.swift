// Standalone test. Compile with LocalSignature.swift only. Never lists or
// uses identities from the user's keychain.
import Foundation

func updateWords(_ english: String, _ chinese: String) -> String { english }

@main
enum SignatureTests {
    static func main() throws {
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
        // Sign only a disposable copy of this test binary.
        try fs.copyItem(at: Bundle.main.executableURL!, to: macOS.appendingPathComponent("Sill"))
        let plist = contents.appendingPathComponent("Info.plist")
        let data = try PropertyListSerialization.data(fromPropertyList: [
            "CFBundleIdentifier": "local.example.SignatureTests", "CFBundlePackageType": "APPL",
            "CFBundleExecutable": "Sill", "CFBundleVersion": "1"
        ], format: .xml, options: 0)
        try data.write(to: plist)
        let task = Process()
        task.executableURL = URL(fileURLWithPath: "/usr/bin/codesign")
        task.arguments = ["--force", "--options", "runtime", "--timestamp=none", "--sign", "-", app.path]
        try task.run()
        task.waitUntilExit()
        precondition(task.terminationStatus == 0)
        let signer = try LocalSignature.signer(of: app)
        precondition(signer == nil)
        do {
            try LocalSignature.sign(app, using: expected, matching: app)
            fatalError("accepted the installed app as its own staging directory")
        } catch {}
        try (data + Data([10])).write(to: plist)
        do {
            _ = try LocalSignature.signer(of: app)
            fatalError("accepted changed bundle metadata")
        } catch {}
        print("Local signature tests passed")
    }
}
