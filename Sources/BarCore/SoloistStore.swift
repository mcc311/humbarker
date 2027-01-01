import Foundation
import Security

/// One Soloist build. Each stops starting 90 days after its build date.
public struct SoloistBuild: Codable, Equatable, Sendable {
    public let version: String
    public let built: Date

    public var expires: Date { built.addingTimeInterval(90 * 86400) }
    public func isExpired(at now: Date = Date()) -> Bool { now >= expires }
    /// The last 14 days, so a failed update has many more tries before the build stops working.
    public func isDue(at now: Date = Date()) -> Bool { now >= expires.addingTimeInterval(-14 * 86400) }

    var folder: String { "\(version)-\(Int(built.timeIntervalSince1970))" }

    /// Reads `soloist 2.1.0.5 build 1793685705 (20261103) …`.
    static func parse(_ text: String) -> SoloistBuild? {
        let words = text.split(whereSeparator: \.isWhitespace)
        guard words.count > 3, words[0] == "soloist",
              words[1].allSatisfy({ $0.isNumber || $0 == "." || $0 == "-" || $0.isLetter }), !words[1].hasPrefix("."),
              let mark = words.firstIndex(of: "build"), words.indices.contains(mark + 1),
              let seconds = TimeInterval(words[mark + 1])
        else { return nil }
        return SoloistBuild(version: String(words[1]), built: Date(timeIntervalSince1970: seconds))
    }
}

/// Where Soloist comes from and how it is checked. Tests replace both.
public struct SoloistSource: Sendable {
    var fetch: @Sendable () async throws -> URL
    var verify: @Sendable (URL) -> Bool

    public init(fetch: @escaping @Sendable () async throws -> URL, verify: @escaping @Sendable (URL) -> Bool) {
        self.fetch = fetch
        self.verify = verify
    }

    public static let spotify = SoloistSource(fetch: {
        let url = URL(string: "https://soloist-builds.spotifycdn.com/soloist_release_osx_arm64.tar.gz")!
        let session = URLSession(configuration: .ephemeral)
        defer { session.finishTasksAndInvalidate() }
        let (file, response) = try await session.download(from: url)
        let status = (response as? HTTPURLResponse)?.statusCode ?? 0
        guard status == 200, response.url?.scheme == "https", response.url?.host() == url.host() else {
            try? FileManager.default.removeItem(at: file)
            throw SoloistError.download(status)
        }
        return file
    }, verify: { executable in
        // Spotify's Developer ID team and Soloist's identifier. Anything else is never run.
        let rule = #"anchor apple generic and identifier "com.spotify.soloist" and certificate leaf[subject.OU] = "2FNC3A47ZF""#
        var code: SecStaticCode?
        var requirement: SecRequirement?
        guard SecStaticCodeCreateWithPath(executable as CFURL, [], &code) == errSecSuccess, let code,
              SecRequirementCreateWithString(rule as CFString, [], &requirement) == errSecSuccess, let requirement
        else { return false }
        let flags = SecCSFlags(rawValue: kSecCSCheckAllArchitectures | kSecCSStrictValidate)
        return SecStaticCodeCheckValidity(code, flags, requirement) == errSecSuccess
    })
}

public enum SoloistError: LocalizedError, Equatable {
    case download(Int), unpack, signature, version, expired, key

    public var errorDescription: String? {
        switch self {
        case .download(let status): L("下載 Soloist 失敗（HTTP %@）", status)
        case .unpack: L("Soloist 壓縮檔無法解開")
        case .signature: L("下載的檔案沒有 Spotify 的有效簽章，已刪除")
        case .version: L("讀不到 Soloist 的版本")
        case .expired: L("Spotify 目前提供的 Soloist 已過期")
        case .key: L("key 無法儲存，請確認沒有空白或換行")
        }
    }
}

/// The files on disk: Soloist's builds, and the data directory that holds its key and pairing.
public struct SoloistStore: Sendable {
    let root: URL
    let cache: URL
    let source: SoloistSource

    public init(root: URL, cache: URL, source: SoloistSource) {
        self.root = root
        self.cache = cache
        self.source = source
    }

    public var dataFolder: URL { data }
    /// The Web API login. Kept apart from Soloist's own data.
    public var accountFile: URL { root.appending(path: "account.json") }
    var data: URL { root.appending(path: "data") }
    var builds: URL { root.appending(path: "builds") }
    private var record: URL { root.appending(path: "build.json") }
    private var keyMark: URL { root.appending(path: "key-saved") }

    private var pairedMark: URL { root.appending(path: "paired") }

    /// Whether a Spotify account was connected the last time Soloist ran.
    public internal(set) var isPaired: Bool {
        get { FileManager.default.fileExists(atPath: pairedMark.path) }
        nonmutating set {
            guard newValue != isPaired else { return }
            if newValue { try? Data().write(to: pairedMark) } else { try? FileManager.default.removeItem(at: pairedMark) }
        }
    }

    public var hasKey: Bool { FileManager.default.fileExists(atPath: keyMark.path) }

    public var current: SoloistBuild? {
        guard let bytes = try? Data(contentsOf: record),
              let build = try? JSONDecoder().decode(SoloistBuild.self, from: bytes),
              FileManager.default.isExecutableFile(atPath: executable(build).path)
        else { return nil }
        return build
    }

    func executable(_ build: SoloistBuild) -> URL {
        builds.appending(path: build.folder).appending(path: "soloist")
    }

    func prepare() throws {
        for folder in [root, data, builds, cache] {
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true,
                                                    attributes: [.posixPermissions: 0o700])
        }
    }

    func verified(_ build: SoloistBuild) async -> Bool {
        let file = executable(build), verify = source.verify
        return await Task.detached { verify(file) }.value
    }

    /// Downloads the newest build next to the current one, and switches the record only after
    /// every check passes. A failure leaves the current build as it was.
    func install() async throws -> SoloistBuild {
        try prepare()
        let archive = try await source.fetch()
        defer { try? FileManager.default.removeItem(at: archive) }
        let stage = builds.appending(path: "staging-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: stage, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: stage) }

        let tar = URL(filePath: "/usr/bin/tar")
        guard try await Self.run(tar, ["-xzf", archive.path, "-C", stage.path]).status == 0 else { throw SoloistError.unpack }
        let executable = stage.appending(path: "soloist"), verify = source.verify
        let kind = try? FileManager.default.attributesOfItem(atPath: executable.path)[.type] as? FileAttributeType
        guard kind == .typeRegular else { throw SoloistError.unpack }
        guard await Task.detached(operation: { verify(executable) }).value else { throw SoloistError.signature }

        let printed = try await Self.run(executable, ["--version"])
        if printed.status == 10 { throw SoloistError.expired }
        guard printed.status == 0, let build = SoloistBuild.parse(printed.output) else { throw SoloistError.version }
        guard !build.isExpired() else { throw SoloistError.expired }
        if let old = current, old.built >= build.built { return old }

        let destination = builds.appending(path: build.folder)
        try? FileManager.default.removeItem(at: destination)
        try FileManager.default.moveItem(at: stage, to: destination)
        try JSONEncoder().encode(build).write(to: record, options: .atomic)
        return build
    }

    func removeOldBuilds(keeping build: SoloistBuild) {
        for name in (try? FileManager.default.contentsOfDirectory(atPath: builds.path)) ?? []
        where name != build.folder && !name.hasPrefix("staging-") {
            try? FileManager.default.removeItem(at: builds.appending(path: name))
        }
    }

    /// Hands the key to Soloist on standard input, so it never shows up in a process listing.
    func save(key: String, with build: SoloistBuild) async throws {
        guard (1...4096).contains(key.utf8.count), key.utf8.allSatisfy({ (0x21...0x7e).contains($0) }) else { throw SoloistError.key }
        try prepare()
        guard await verified(build) else { throw SoloistError.signature }
        let result = try await Self.run(executable(build), ["setup-api-key", "--data-dir", data.path], input: key + "\n")
        guard result.status == 0 else { throw SoloistError.key }
        try Data().write(to: keyMark)
    }

    /// Stops a Soloist that a crash of this app left running. Only touches our own builds.
    func stopOrphan() {
        guard let text = try? String(contentsOf: data.appending(path: "soloist.pid"), encoding: .utf8),
              let pid = pid_t(text.trimmingCharacters(in: .whitespacesAndNewlines)), pid > 1 else { return }
        var buffer = [CChar](repeating: 0, count: 4096)
        guard proc_pidpath(pid, &buffer, UInt32(buffer.count)) > 0 else { return }
        let path = buffer.withUnsafeBufferPointer { String(cString: $0.baseAddress!) }
        let folder = builds.resolvingSymlinksInPath().path + "/"
        guard URL(filePath: path).resolvingSymlinksInPath().path.hasPrefix(folder) else { return }
        kill(pid, SIGTERM)
        for _ in 0..<30 where kill(pid, 0) == 0 { usleep(100_000) }
    }

    static func run(_ executable: URL, _ arguments: [String], input: String = "") async throws -> (status: Int32, output: String) {
        try await Task.detached {
            let process = Process(), stdin = Pipe(), stdout = Pipe()
            process.executableURL = executable
            process.arguments = arguments
            process.standardInput = stdin
            process.standardOutput = stdout
            process.standardError = FileHandle.nullDevice
            try process.run()
            _ = fcntl(stdin.fileHandleForWriting.fileDescriptor, F_SETNOSIGPIPE, 1)
            try? stdin.fileHandleForWriting.write(contentsOf: Data(input.utf8))
            try? stdin.fileHandleForWriting.close()
            let output = try stdout.fileHandleForReading.readToEnd() ?? Data()
            process.waitUntilExit()
            return (process.terminationStatus, String(decoding: output, as: UTF8.self))
        }.value
    }
}
