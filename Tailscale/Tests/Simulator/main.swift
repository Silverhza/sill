import Darwin
import Foundation
import Network
import Security

// The Go harness reads stdout to approve the local test login.
func report(_ line: String) {
    print(line)
    fflush(stdout)
}

func fail(_ reason: String) -> Never {
    report("FAIL \(reason)")
    SillTSStop()
    exit(1)
}

let environment = ProcessInfo.processInfo.environment
guard CommandLine.arguments.count == 5,
      let control = environment["TS_CONTROL_URL"],
      let port = URLComponents(string: control)?.port, (1...65535).contains(port),
      control == "http://127.0.0.1:\(port)",
      let encoded = environment["SILL_LOCAL_TEST_PIN"], let pin = Data(base64Encoded: encoded) else {
    fail("Missing loopback control server, test certificate or arguments")
}
let directory = CommandLine.arguments[1]
let hosts = CommandLine.arguments[2...]

struct Status: Decodable {
    let state: String
    let error: String?
    let ip: String?
    let authURL: String?
}

func status() -> Status {
    guard let value = SillTSStatus() else { fail("No status") }
    defer { free(value) }
    let data = Data(bytes: value, count: strlen(value))
    guard let result = try? JSONDecoder().decode(Status.self, from: data) else { fail("Invalid status") }
    return result
}

func connect(restart: Bool) -> String {
    let scheduled = directory.withCString { SillTSStart(UnsafeMutablePointer(mutating: $0)) }
    guard scheduled == 1 else { fail("Could not start tsnet") }
    var sentLogin = false
    for _ in 0..<160 {
        let node = status()
        if node.state == "Error" { fail(node.error ?? node.state) }
        if !sentLogin, let url = node.authURL {
            guard !restart, node.state == "NeedsLogin", url.hasPrefix(control + "/auth/") else {
                fail("Unexpected login request")
            }
            report("AUTH " + url)
            sentLogin = true
        }
        if node.state == "Running", let ip = node.ip {
            guard restart || sentLogin else { fail("Missing login URL") }
            return ip
        }
        usleep(100_000)
    }
    fail("Connection timed out")
}

// Exercise the same TLS transport and ALPN as a Sill session. The echo peer
// uses a test certificate pinned here, with no dependency on device keychains.
func echo(_ host: String) {
    let raw = host.withCString { SillTSForward(UnsafeMutablePointer(mutating: $0), 7654) }
    guard raw > 0, let number = UInt16(exactly: raw), let port = NWEndpoint.Port(rawValue: number) else {
        fail("No forwarding port for \(host)")
    }
    let done = DispatchSemaphore(value: 0)
    let queue = DispatchQueue(label: "sill.test.tls")
    let tls = NWProtocolTLS.Options()
    let options = tls.securityProtocolOptions
    sec_protocol_options_add_tls_application_protocol(options, "sill/1")
    sec_protocol_options_set_min_tls_protocol_version(options, .TLSv13)
    sec_protocol_options_set_verify_block(options, { _, trust, complete in
        let value = sec_trust_copy_ref(trust).takeRetainedValue()
        guard let chain = SecTrustCopyCertificateChain(value) as? [SecCertificate], let leaf = chain.first else {
            complete(false)
            return
        }
        complete(SecCertificateCopyData(leaf) as Data == pin)
    }, queue)
    let parameters = NWParameters(tls: tls, tcp: NWProtocolTCP.Options())
    let connection = NWConnection(host: "127.0.0.1", port: port, using: parameters)
    let payload = Data("Sill iOS network echo".utf8)
    connection.stateUpdateHandler = { state in
        switch state {
        case .failed(let error), .waiting(let error):
            fail("NWConnection failed: \(error)")
        case .ready:
            connection.send(content: payload, completion: .contentProcessed { error in
                if let error { fail("Send failed: \(error)") }
                connection.receive(minimumIncompleteLength: payload.count, maximumLength: payload.count) { data, _, _, _ in
                    guard data == payload else { fail("Wrong echo from \(host)") }
                    done.signal()
                }
            })
        default: break
        }
    }
    connection.start(queue: queue)
    guard done.wait(timeout: .now() + 12) == .success else { fail("Echo timed out for \(host)") }
    connection.cancel()
    report("TLS echo succeeded via " + host)
}

let firstIP = connect(restart: false)
for host in hosts { echo(host) }
SillTSStop()
guard status().state == "Stopped" else { fail("Shutdown failed") }
guard connect(restart: true) == firstIP else { fail("Identity changed after restart") }
echo(hosts.last!)
SillTSStop()
report("PASS")
