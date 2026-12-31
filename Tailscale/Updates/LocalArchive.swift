import CryptoKit
import Darwin
import Foundation

/// Stage the exact ZIP selected in the fork's release catalog. The caller owns
/// the private staging directory and checks code signatures before installation.
enum LocalArchive {
    private static let app = "Sill.app"
    private static let contents = "Sill.app/Contents/"
    private static let driver = contents + "Library/Audio/Sill Microphone.driver/Contents/"
    private static let mainCode = contents + "MacOS/Sill"
    private static let driverCode = driver + "MacOS/Sill Microphone"

    private enum Problem: LocalizedError {
        case release, download, checksum, archive, disk, bundle, system

        var errorDescription: String? {
            switch self {
            case .release: return updateWords("The release lacks valid download details. Check for updates again.",
                                               "发行信息不完整或无效，请重新检查更新。")
            case .download: return updateWords("Could not download the Mac update from GitHub.",
                                                "无法从 GitHub 下载 Mac 更新。")
            case .checksum: return updateWords("The ZIP size or SHA-256 checksum differs from the release. Check for updates again.",
                                                "ZIP 大小或 SHA-256 校验值与发行信息不符，请重新检查更新。")
            case .archive: return updateWords("The ZIP is damaged or contains unexpected files.",
                                               "ZIP 已损坏或包含意外的文件。")
            case .disk: return updateWords("Could not write the update. Check disk space and folder permissions.",
                                            "无法写入更新，请检查可用磁盘空间和文件夹权限。")
            case .bundle: return updateWords("The app does not match the selected release or is missing a Mac architecture.",
                                              "应用与所选版本不符，或缺少所需的 Mac 架构。")
            case .system: return updateWords("This update requires a newer version of macOS.",
                                              "此更新需要更高版本的 macOS。")
            }
        }
    }

    static func prepare(release: ForkRelease, channel: ForkChannel, in directory: URL) async throws -> URL {
        try checkRelease(release, channel: channel)
        let zip = try await Download(size: release.size).fetch(release.download)
        try Task.checkCancellation()
        return try stage(zip, release: release, channel: channel, in: directory)
    }

    private static func checkRelease(_ release: ForkRelease, channel: ForkChannel) throws {
        func hex(_ value: String, count: Int) -> Bool {
            value.utf8.count == count && value.utf8.allSatisfy { (48...57).contains($0) || (97...102).contains($0) }
        }
        let tag = channel == .stable ? "ios-v" + release.versionString : "ios-nightly"
        let url = "https://github.com/Silverhza/sill/releases/download/\(tag)/\(channel.asset)"
        guard release.download.absoluteString == url, (1...(128 << 20)).contains(release.size),
              numbers(release.versionString, count: 3...3) != nil,
              hex(release.tree, count: 40), hex(release.source, count: 40), hex(release.digest, count: 64)
        else { throw Problem.release }
    }

    // Keep the byte validation and extraction together, including for offline tests.
    static func stage(_ zip: Data, release: ForkRelease, channel: ForkChannel, in directory: URL) throws -> URL {
        try checkRelease(release, channel: channel)
        guard zip.count == release.size,
              SHA256.hash(data: zip).map({ String(format: "%02x", $0) }).joined() == release.digest
        else { throw Problem.checksum }
        guard case .success(let listing) = UpdateArchive.read(zip, top: app), listing.skipped == 0 else { throw Problem.archive }
        try checkLayout(listing)
        guard directory.isFileURL else { throw Problem.disk }
        let root = open(directory.path, O_RDONLY | O_DIRECTORY | O_NOFOLLOW | O_CLOEXEC)
        guard root >= 0 else { throw Problem.disk }
        defer { close(root) }
        var info = stat()
        guard fstat(root, &info) == 0, info.st_uid == geteuid(), info.st_mode & 0o077 == 0,
              (try? FileManager.default.contentsOfDirectory(atPath: directory.path).isEmpty) == true
        else { throw Problem.disk }
        try zip.withUnsafeBytes { bytes in
            for entry in listing.entries {
                try Task.checkCancellation()
                let parent = try folder(entry.components.dropLast(), root: root)
                defer { close(parent) }
                guard let name = entry.components.last else { throw Problem.archive }
                switch entry.kind {
                case .directory:
                    guard mkdirat(parent, name, 0o755) == 0 else { throw Problem.disk }
                case .file(let executable):
                    let range = entry.dataOffset..<(entry.dataOffset + entry.compressedSize)
                    let input = UnsafeRawBufferPointer(rebasing: bytes[range])
                    try unpack(input, entry: entry, name: name, parent: parent, executable: executable,
                               release: release, channel: channel)
                case .link: throw Problem.archive
                }
            }
        }
        return directory.appendingPathComponent(app, isDirectory: true)
    }

    // ditto writes each directory before its children. Require those exact
    // parent names even on a case-insensitive volume. Only resources vary.
    private static func checkLayout(_ listing: UpdateArchive.Listing) throws {
        let required: Set = [mainCode, contents + "Info.plist", contents + "_CodeSignature/CodeResources"]
        let microphone: Set = [driverCode, driver + "Info.plist", driver + "_CodeSignature/CodeResources"]
        let allowed = required.union(microphone).union([contents + "PkgInfo"])
        var directories: Set<String> = []
        var files: Set<String> = []
        for entry in listing.entries {
            let path = entry.path
            let parent = entry.components.dropLast().joined(separator: "/")
            guard path == app || directories.contains(parent), entry.components.count <= 16 else { throw Problem.archive }
            let resource = path.hasPrefix(contents + "Resources/")
            switch entry.kind {
            case .link: throw Problem.archive
            case .directory:
                guard resource || path == contents + "Resources" || allowed.contains(where: { $0.hasPrefix(path + "/") })
                else { throw Problem.archive }
                directories.insert(path)
            case .file(let executable):
                guard (resource || allowed.contains(path)), executable == (path == mainCode || path == driverCode)
                else { throw Problem.archive }
                files.insert(path)
            }
        }
        guard required.isSubset(of: files),
              !directories.contains(contents + "Library") || microphone.isSubset(of: files)
        else { throw Problem.archive }
    }

    private static func folder(_ parts: ArraySlice<String>, root: Int32) throws -> Int32 {
        var fd = dup(root)
        guard fd >= 0 else { throw Problem.disk }
        for part in parts {
            let next = openat(fd, part, O_RDONLY | O_DIRECTORY | O_NOFOLLOW | O_CLOEXEC)
            close(fd)
            guard next >= 0 else { throw Problem.disk }
            fd = next
        }
        return fd
    }

    private static func unpack(_ bytes: UnsafeRawBufferPointer, entry: UpdateArchive.Entry, name: String,
                               parent: Int32, executable: Bool, release: ForkRelease, channel: ForkChannel) throws {
        let fd = openat(parent, name, O_RDWR | O_CREAT | O_EXCL | O_NOFOLLOW | O_CLOEXEC, 0o600)
        guard fd >= 0 else { throw Problem.disk }
        defer { close(fd) }
        func writeChunk(_ buffer: UnsafeRawBufferPointer) -> Bool {
            var offset = 0
            while offset < buffer.count {
                let count = Darwin.write(fd, buffer.baseAddress!.advanced(by: offset), buffer.count - offset)
                if count < 0 && errno == EINTR { continue }
                guard count > 0 else { return false }
                offset += count
            }
            return true
        }
        let crc: UInt32
        if entry.method == 0 {
            guard writeChunk(bytes) else { throw Problem.disk }
            crc = UpdateArchive.crc32(bytes)
        } else {
            switch UpdateArchive.inflate(bytes, size: entry.size, name: entry.path, write: writeChunk) {
            case .success(let value): crc = value
            case .failure(.writeFailed): throw Problem.disk
            case .failure: throw Problem.archive
            }
        }
        guard crc == entry.crc32 else { throw Problem.archive }
        if executable {
            try checkUniversal(fd, size: entry.size, isApp: entry.path == mainCode)
        } else if entry.path == contents + "Info.plist" || entry.path == driver + "Info.plist" {
            guard (1...1_048_576).contains(entry.size) else { throw Problem.bundle }
            try checkInfo(read(fd, at: 0, count: entry.size), isApp: entry.path == contents + "Info.plist",
                          release: release, channel: channel)
        }
        guard fchmod(fd, executable ? 0o755 : 0o644) == 0, fsync(fd) == 0 else { throw Problem.disk }
    }

    private static func read(_ fd: Int32, at offset: Int, count: Int) throws -> Data {
        var data = Data(count: count)
        let received = data.withUnsafeMutableBytes { pread(fd, $0.baseAddress, count, off_t(offset)) }
        guard received == count else { throw Problem.bundle }
        return data
    }

    // The release builder uses lipo's 32-bit fat header with two 64-bit slices.
    // Verify each slice's own CPU and file type as well as the outer table.
    private static func checkUniversal(_ fd: Int32, size: Int, isApp: Bool) throws {
        func word(_ data: Data, _ offset: Int) -> UInt32 {
            data.withUnsafeBytes { $0.loadUnaligned(fromByteOffset: offset, as: UInt32.self) }
        }
        let header = try read(fd, at: 0, count: 48)
        guard word(header, 0).bigEndian == 0xcafebabe, word(header, 4).bigEndian == 2 else { throw Problem.bundle }
        var cpus: Set<UInt32> = [0x01000007, 0x0100000c] // x86_64, arm64
        var first: Range<Int>?
        for offset in [8, 28] {
            let cpu = word(header, offset).bigEndian
            let start = Int(word(header, offset + 8).bigEndian)
            let length = Int(word(header, offset + 12).bigEndian)
            let slice = start..<(start + length)
            guard cpus.remove(cpu) != nil, start >= 48, length >= 32, slice.upperBound <= size,
                  first?.overlaps(slice) != true else { throw Problem.bundle }
            let mach = try read(fd, at: start, count: 32)
            guard word(mach, 0).littleEndian == 0xfeedfacf, word(mach, 4).littleEndian == cpu,
                  word(mach, 12).littleEndian == (isApp ? 2 : 8) else { throw Problem.bundle }
            first = slice
        }
    }

    private static func numbers(_ string: String, count: ClosedRange<Int>) -> [Int]? {
        let parts = string.split(separator: ".", omittingEmptySubsequences: false)
        guard count.contains(parts.count), parts.allSatisfy({ part in
            (1...9).contains(part.utf8.count) && part.utf8.allSatisfy { (48...57).contains($0) }
        }) else { return nil }
        return parts.compactMap { Int($0) }
    }

    private static func checkInfo(_ data: Data, isApp: Bool, release: ForkRelease, channel: ForkChannel) throws {
        let name = isApp ? "Sill" : "Sill Microphone"
        guard let info = (try? PropertyListSerialization.propertyList(from: data, format: nil)) as? [String: Any],
              info["CFBundleIdentifier"] as? String == (isApp ? "me.saffer.sill.mac" : "me.saffer.sill.microphone"),
              info["CFBundleName"] as? String == name, info["CFBundleExecutable"] as? String == name,
              info["CFBundlePackageType"] as? String == (isApp ? "APPL" : "BNDL"),
              info["CFBundleShortVersionString"] as? String == release.versionString,
              let build = info["CFBundleVersion"] as? String, numbers(build, count: 1...1)?.first ?? 0 > 0,
              let minimum = info["LSMinimumSystemVersion"] as? String,
              let os = numbers(minimum, count: 2...3) else { throw Problem.bundle }
        guard ProcessInfo.processInfo.isOperatingSystemAtLeast(.init(majorVersion: os[0], minorVersion: os[1],
                                                                      patchVersion: os.count == 3 ? os[2] : 0))
        else { throw Problem.system }
        if isApp {
            guard info["CFBundleDisplayName"] as? String == "Sill",
                  (channel == .nightly ? info["SillChannel"] as? String == "nightly" : info["SillChannel"] == nil),
                  info["SillReleaseChannel"] as? String == channel.rawValue,
                  info["SillForkRevision"] as? String == release.tree,
                  info["SillCommit"] as? String == release.source else { throw Problem.bundle }
        }
    }

    /// The delegate queue is serial. Stop before appending any data beyond the
    /// listing's byte count, including when the server omits Content-Length.
    private final class Download: NSObject, URLSessionDataDelegate, @unchecked Sendable {
        private let size: Int64
        private var data = Data()
        private var redirects = 0
        private var accepted = false
        private var failure: Problem?
        private let result = AsyncThrowingStream<Data, Error>.makeStream()

        init(size: Int64) { self.size = size }

        func fetch(_ url: URL) async throws -> Data {
            let config = URLSessionConfiguration.ephemeral
            config.timeoutIntervalForRequest = 30
            config.timeoutIntervalForResource = 180
            config.urlCache = nil
            config.urlCredentialStorage = nil
            config.httpCookieStorage = nil
            config.httpShouldSetCookies = false
            config.waitsForConnectivity = false
            config.requestCachePolicy = .reloadIgnoringLocalCacheData
            config.httpAdditionalHeaders = ["Accept-Encoding": "identity", "User-Agent": "Sill-Mac-Updater"]
            let session = URLSession(configuration: config, delegate: self, delegateQueue: nil)
            // Cancelling the awaiting task ends iteration, even before the
            // first response, so no cancellation can race a continuation.
            defer { session.invalidateAndCancel() }
            try Task.checkCancellation()
            session.dataTask(with: url).resume()
            for try await zip in result.stream { return zip }
            try Task.checkCancellation()
            throw Problem.download
        }

        func urlSession(_ session: URLSession, task: URLSessionTask, willPerformHTTPRedirection response: HTTPURLResponse,
                        newRequest request: URLRequest, completionHandler: @escaping (URLRequest?) -> Void) {
            redirects += 1
            guard redirects <= 3, let url = request.url, Self.isAsset(url) else {
                failure = .download
                completionHandler(nil)
                task.cancel()
                return
            }
            completionHandler(request)
        }

        private static func isAsset(_ url: URL) -> Bool {
            guard let parts = URLComponents(url: url, resolvingAgainstBaseURL: false) else { return false }
            return parts.scheme == "https" && parts.user == nil && parts.password == nil && parts.fragment == nil
                && (parts.port == nil || parts.port == 443)
                && ["release-assets.githubusercontent.com", "objects.githubusercontent.com"].contains(parts.host)
                && parts.percentEncodedPath.hasPrefix("/github-production-release-asset/")
        }

        func urlSession(_ session: URLSession, didReceive challenge: URLAuthenticationChallenge,
                        completionHandler: @escaping (URLSession.AuthChallengeDisposition, URLCredential?) -> Void) {
            completionHandler(challenge.protectionSpace.authenticationMethod == NSURLAuthenticationMethodServerTrust
                              ? .performDefaultHandling : .cancelAuthenticationChallenge, nil)
        }

        func urlSession(_ session: URLSession, task: URLSessionTask, didReceive challenge: URLAuthenticationChallenge,
                        completionHandler: @escaping (URLSession.AuthChallengeDisposition, URLCredential?) -> Void) {
            urlSession(session, didReceive: challenge, completionHandler: completionHandler)
        }

        func urlSession(_ session: URLSession, dataTask: URLSessionDataTask, didReceive response: URLResponse,
                        completionHandler: @escaping (URLSession.ResponseDisposition) -> Void) {
            guard !accepted, let http = response as? HTTPURLResponse, http.statusCode == 200,
                  let url = http.url, url == dataTask.originalRequest?.url || Self.isAsset(url),
                  (http.value(forHTTPHeaderField: "Content-Encoding") ?? "identity").lowercased() == "identity"
            else { failure = .download; completionHandler(.cancel); return }
            guard http.expectedContentLength == -1 || http.expectedContentLength == size
            else { failure = .checksum; completionHandler(.cancel); return }
            accepted = true
            completionHandler(.allow)
        }

        func urlSession(_ session: URLSession, dataTask: URLSessionDataTask, didReceive chunk: Data) {
            guard accepted, failure == nil, chunk.count <= size - Int64(data.count) else {
                failure = .checksum
                dataTask.cancel()
                return
            }
            data.append(chunk)
        }

        func urlSession(_ session: URLSession, task: URLSessionTask, didCompleteWithError error: Error?) {
            if let failure { result.continuation.finish(throwing: failure) }
            else if !accepted || error != nil { result.continuation.finish(throwing: Problem.download) }
            else if data.count != size { result.continuation.finish(throwing: Problem.checksum) }
            else {
                result.continuation.yield(data)
                result.continuation.finish()
            }
        }
    }
}
