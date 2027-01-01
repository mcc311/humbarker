import CryptoKit
import Foundation

/// A song, playlist, album or artist, as a list shows it.
public struct Music: Equatable, Codable, Sendable {
    public enum Kind: String, Codable, Sendable, CaseIterable { case track, album, artist, playlist }
    public let kind: Kind
    public let id: String
    public let uri: String
    public let title: String
    public let subtitle: String
    public let cover: URL?
    /// Songs only.
    public let duration: TimeInterval?

    public init(kind: Kind, id: String, uri: String, title: String, subtitle: String, cover: URL?, duration: TimeInterval? = nil) {
        self.kind = kind; self.id = id; self.uri = uri; self.title = title; self.subtitle = subtitle; self.cover = cover; self.duration = duration
    }
}

/// A phone, speaker or computer that Spotify can play on right now.
public struct SpotifyDevice: Equatable, Sendable {
    public let id: String, name: String, type: String
    public let isActive: Bool
}

/// Part of a long list. `next` is where the following part starts.
public struct MusicPage: Equatable, Sendable {
    public var items: [Music]
    public var next: Int?
    public init(items: [Music], next: Int? = nil) { self.items = items; self.next = next }
}

/// The one best match of all kinds, then the first few of each kind. Spotify ranks only within a kind.
public struct SearchResults: Equatable, Sendable {
    public var best: Music?
    public var items: [Music]
    public init(best: Music?, items: [Music]) { self.best = best; self.items = items }
}

public enum MusicSource: Hashable, Sendable { case playlists, liked, playlist(String), album(String) }

public enum WebAPIError: LocalizedError, Equatable {
    case notConnected, expired, clientID, denied, login, forbidden, missing, busy(Int), offline, server(Int)

    public var errorDescription: String? {
        switch self {
        case .notConnected: L("還沒連結 Spotify")
        case .expired: L("Spotify 連結已到期，請在設定重新連結")
        case .clientID: L("Client ID 不正確，請再檢查一次")
        case .denied: L("你沒有允許連結")
        case .login: L("連結沒有完成，請再試一次")
        case .forbidden: L("Spotify 不允許這個動作，請確認是同一個 Premium 帳號")
        case .missing: L("Spotify 沒有開放這份清單的曲目")
        case .busy(let seconds): L("請求太頻繁，請 %@ 秒後再試", seconds)
        case .offline: L("連不上 Spotify，請檢查網路")
        case .server(let status): L("Spotify 暫時有問題（HTTP %@）", status)
        }
    }
}

/// Spotify's Web API: search and the person's library. Soloist offers neither.
@MainActor
public final class WebAPI {
    public typealias Send = @Sendable (URLRequest) async throws -> (Data, URLResponse)
    public static let scheme = "humbarker"
    public static let redirect = "humbarker://callback"
    public private(set) var lastSongs: [Music] = []
    private static let scopes = "playlist-read-private playlist-read-collaborative user-library-read user-modify-playback-state user-read-recently-played user-library-modify user-read-playback-state"

    /// The login page to show, and what is needed to finish afterwards.
    public struct Login: Sendable {
        public let url: URL
        let clientID: String, verifier: String, state: String
    }

    private struct Account: Codable { var clientID: String; var refreshToken: String; var scopes: String? }
    private struct Token { let value: String; let ends: Date }

    private let file: URL
    private let send: Send
    private var account: Account?
    private var token: Token?
    private var refreshing: Task<Token, Error>?
    private var userID: String?
    /// The first part of the lists that open most, so that the panel does not start empty.
    private var recent: [MusicSource: MusicPage] = [:]
    public var onChange: (() -> Void)?

    public init(file: URL, send: Send? = nil) {
        self.file = file
        self.send = send ?? { try await URLSession(configuration: .ephemeral).data(for: $0) }
        account = (try? Data(contentsOf: file)).flatMap { try? JSONDecoder().decode(Account.self, from: $0) }
    }

    public var isConnected: Bool { account != nil }
    public var clientID: String? { account?.clientID }
    /// The login is from a version that asked for less. What it allowed still works.
    public var needsNewLogin: Bool {
        guard let account else { return false }
        return !Set(Self.scopes.split(separator: " ")).isSubset(of: (account.scopes ?? "").split(separator: " "))
    }

    // MARK: Login

    public static func isClientID(_ text: String) -> Bool { text.count == 32 && text.allSatisfy { $0.isASCII && $0.isHexDigit } }

    public func login(clientID: String) -> Login {
        let verifier = Self.random(48), state = Self.random(16)
        var parts = URLComponents(string: "https://accounts.spotify.com/authorize")!
        parts.queryItems = [
            .init(name: "client_id", value: clientID), .init(name: "response_type", value: "code"),
            .init(name: "redirect_uri", value: Self.redirect), .init(name: "scope", value: Self.scopes),
            .init(name: "state", value: state), .init(name: "code_challenge_method", value: "S256"),
            .init(name: "code_challenge", value: Self.base64(Data(SHA256.hash(data: Data(verifier.utf8))))),
        ]
        return Login(url: parts.url!, clientID: clientID, verifier: verifier, state: state)
    }

    public func finish(_ login: Login, with callback: URL) async throws {
        let items = URLComponents(url: callback, resolvingAgainstBaseURL: false)?.queryItems ?? []
        func value(_ name: String) -> String? { items.first { $0.name == name }?.value }
        guard value("state") == login.state else { throw WebAPIError.login }
        if let error = value("error") { throw error == "access_denied" ? WebAPIError.denied : .login }
        guard let code = value("code") else { throw WebAPIError.login }
        let answer = try await grant(["grant_type": "authorization_code", "code": code, "redirect_uri": Self.redirect,
                                      "client_id": login.clientID, "code_verifier": login.verifier])
        guard let refresh = answer.refresh_token else { throw WebAPIError.login }
        forget()
        try save(Account(clientID: login.clientID, refreshToken: refresh, scopes: answer.scope ?? Self.scopes))
        token = Token(value: answer.access_token, ends: Date().addingTimeInterval(answer.expires_in - 60))
        onChange?()
    }

    public func disconnect() {
        lastSongs = []
        forget()
        account = nil
        try? FileManager.default.removeItem(at: file)
        onChange?()
    }

    private func forget() {
        refreshing?.cancel(); refreshing = nil
        token = nil; userID = nil; recent = [:]
    }

    /// Only this Mac user may read the file: the refresh token works like a password for the library.
    private func save(_ new: Account) throws {
        account = new
        try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true,
                                                attributes: [.posixPermissions: 0o700])
        let part = file.appendingPathExtension("part")
        try? FileManager.default.removeItem(at: part)
        guard FileManager.default.createFile(atPath: part.path, contents: try JSONEncoder().encode(new), attributes: [.posixPermissions: 0o600]),
              rename(part.path, file.path) == 0 else { throw CocoaError(.fileWriteUnknown) }
    }

    private struct Grant: Decodable { let access_token: String; let expires_in: Double; let refresh_token: String?; let scope: String? }
    private struct GrantError: Decodable { let error: String? }

    private func grant(_ fields: [String: String]) async throws -> Grant {
        var request = URLRequest(url: URL(string: "https://accounts.spotify.com/api/token")!)
        request.httpMethod = "POST"
        request.setValue("application/x-www-form-urlencoded", forHTTPHeaderField: "Content-Type")
        let safe = CharacterSet(charactersIn: "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789-._~")
        request.httpBody = Data(fields.map { "\($0)=\($1.addingPercentEncoding(withAllowedCharacters: safe)!)" }.joined(separator: "&").utf8)
        let (data, status, wait) = try await exchange(request)
        if status == 200, let answer = try? JSONDecoder().decode(Grant.self, from: data) { return answer }
        switch (try? JSONDecoder().decode(GrantError.self, from: data))?.error {
        case "invalid_grant": throw WebAPIError.expired
        case "invalid_client": throw WebAPIError.clientID
        default: throw status == 429 ? WebAPIError.busy(wait) : .server(status)
        }
    }

    /// Several requests may need a new token at once, but an old refresh token may work only once.
    private func validToken() async throws -> String {
        if let token, token.ends > Date() { return token.value }
        if let refreshing { return try await refreshing.value.value }
        guard let account else { throw WebAPIError.notConnected }
        let task = Task { () throws -> Token in
            let answer = try await grant(["grant_type": "refresh_token", "refresh_token": account.refreshToken, "client_id": account.clientID])
            try Task.checkCancellation()
            if let new = answer.refresh_token, new != account.refreshToken { try save(Account(clientID: account.clientID, refreshToken: new, scopes: account.scopes)) }
            let new = Token(value: answer.access_token, ends: Date().addingTimeInterval(answer.expires_in - 60))
            token = new
            refreshing = nil
            return new
        }
        refreshing = task
        do { return try await task.value.value } catch {
            if refreshing == task {
                refreshing = nil
                // The login is over for good. Everything else may work again later.
                if error as? WebAPIError == .expired { disconnect() }
            }
            throw error
        }
    }

    // MARK: Requests

    private func exchange(_ request: URLRequest) async throws -> (Data, Int, Int) {
        do {
            let (data, response) = try await send(request)
            let http = response as? HTTPURLResponse
            return (data, http?.statusCode ?? 0, http?.value(forHTTPHeaderField: "Retry-After").flatMap { Int($0) } ?? 30)
        } catch let error as URLError where error.code != .cancelled { throw WebAPIError.offline }
    }

    @discardableResult
    private func call(_ path: String, _ query: [String: String] = [:], method: String = "GET", body: [String: Any]? = nil) async throws -> Data {
        var parts = URLComponents(string: "https://api.spotify.com/v1/\(path)")!
        if !query.isEmpty { parts.queryItems = query.sorted { $0.key < $1.key }.map { URLQueryItem(name: $0.key, value: $0.value) } }
        // URLComponents leaves "+" alone, but servers read it as a space.
        parts.percentEncodedQuery = parts.percentEncodedQuery?.replacingOccurrences(of: "+", with: "%2B")
        var request = URLRequest(url: parts.url!, timeoutInterval: 15)
        request.httpMethod = method
        if let body {
            request.httpBody = try JSONSerialization.data(withJSONObject: body)
            request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        } else if method == "PUT" { request.httpBody = Data() }
        for attempt in 0...1 {
            request.setValue("Bearer \(try await validToken())", forHTTPHeaderField: "Authorization")
            let (data, status, wait) = try await exchange(request)
            switch status {
            case 200..<300: return data
            case 401 where attempt == 0: token = nil
            case 401: throw WebAPIError.expired
            case 403: throw WebAPIError.forbidden
            case 404: throw WebAPIError.missing
            case 429: throw WebAPIError.busy(wait)
            default: throw WebAPIError.server(status)
            }
        }
        throw WebAPIError.expired
    }

    // MARK: Lists

    /// Results by kind, in the order of `Music.Kind`.
    public func search(_ text: String) async throws -> SearchResults {
        let found = try await find(text, Music.Kind.allCases, ["limit": "6", "best_match": "true"])
        let best = found.best_match?.items.first??.music
        // One more than shown, in case the best match is among them.
        let items = Music.Kind.allCases.flatMap { kind in Self.unique(found[kind]).filter { $0.uri != best?.uri }.prefix(5) }
        return SearchResults(best: best, items: items)
    }

    /// Results of one kind, as many as someone scrolls to.
    public func search(_ text: String, only kind: Music.Kind, from offset: Int = 0) async throws -> MusicPage {
        let found = try await find(text, [kind], ["limit": "10", "offset": String(offset)])[kind], count = found?.items.count ?? 0
        // Spotify stops at 1000.
        return MusicPage(items: Self.unique(found), next: found?.next != nil && count > 0 && offset + count <= 990 ? offset + count : nil)
    }

    private func find(_ text: String, _ kinds: [Music.Kind], _ more: [String: String]) async throws -> Found {
        let query = more.merging(["q": String(text.prefix(250)), "type": kinds.map(\.rawValue).joined(separator: ",")]) { $1 }
        return try JSONDecoder().decode(Found.self, from: try await call("search", query))
    }

    /// The songs played last on any device, each once. Logins from before this existed do not allow it.
    public func updateLastSongs() async throws {
        let list = try JSONDecoder().decode(Listing<Saved>.self, from: try await call("me/player/recently-played", ["limit": "20"]))
        var seen: Set<String> = []
        lastSongs = Array(list.items.compactMap { $0?.track?.music }.filter { seen.insert($0.uri).inserted }.prefix(3))
    }

    public func recentPage(_ source: MusicSource) -> MusicPage? { recent[source] }

    public func page(_ source: MusicSource, from offset: Int = 0) async throws -> MusicPage {
        let path: String
        switch source {
        case .playlists: path = "me/playlists"
        case .liked: path = "me/tracks"
        case .playlist(let id): path = "playlists/\(id)/items"
        case .album(let id): path = "albums/\(id)/tracks"
        }
        let data = try await call(path, ["limit": "50", "offset": String(offset)])
        let items: [Music], more: Bool, count: Int
        switch source {
        case .playlists, .album:
            let list = try JSONDecoder().decode(Listing<Entry>.self, from: data)
            (items, more, count) = (list.items.compactMap { $0?.music }, list.next != nil, list.items.count)
        case .liked, .playlist:
            let list = try JSONDecoder().decode(Listing<Saved>.self, from: data)
            (items, more, count) = (list.items.compactMap { ($0?.item ?? $0?.track)?.music }, list.next != nil, list.items.count)
        }
        let page = MusicPage(items: items, next: more && count > 0 ? offset + count : nil)
        if offset == 0, source == .playlists || source == .liked { recent[source] = page }
        return page
    }

    // MARK: Playing

    /// Starts a list at one of its songs, which Soloist cannot do by itself.
    public func play(_ song: Music, in source: MusicSource, on device: String) async throws {
        let context: String
        switch source {
        case .playlist(let id): context = "spotify:playlist:\(id)"
        case .album(let id): context = "spotify:album:\(id)"
        case .liked:
            if userID == nil { userID = try JSONDecoder().decode(User.self, from: try await call("me")).id }
            context = "spotify:user:\(userID!):collection"
        case .playlists: return
        }
        try await call("me/player/play", ["device_id": device], method: "PUT", body: ["context_uri": context, "offset": ["uri": song.uri]])
    }

    /// Moves the music to another device, playing or paused as it is.
    public func move(to device: SpotifyDevice) async throws {
        try await call("me/player", method: "PUT", body: ["device_ids": [device.id]])
    }

    public func devices() async throws -> [SpotifyDevice] {
        try JSONDecoder().decode(Devices.self, from: try await call("me/player/devices")).devices.compactMap { device in
            guard let id = device.id, device.is_restricted != true else { return nil }
            return SpotifyDevice(id: id, name: device.name ?? L("未命名裝置"), type: device.type?.lowercased() ?? "", isActive: device.is_active ?? false)
        }
    }

    // MARK: Liked songs

    public func isLiked(_ uri: String) async throws -> Bool {
        try JSONDecoder().decode([Bool].self, from: try await call("me/library/contains", ["uris": uri])).first ?? false
    }

    public func setLiked(_ uri: String, _ likes: Bool) async throws {
        try await call("me/library", ["uris": uri], method: likes ? "PUT" : "DELETE")
        recent[.liked] = nil
    }

    // MARK: Answers

    private struct Devices: Decodable {
        struct Device: Decodable { let id: String?, name: String?, type: String?; let is_active: Bool?, is_restricted: Bool? }
        let devices: [Device]
    }

    private struct User: Decodable { let id: String }
    private struct Listing<Item: Decodable>: Decodable { let items: [Item?]; let next: String? }
    private struct Best: Decodable { let items: [Entry?] }
    private struct Found: Decodable {
        let best_match: Best?, tracks: Listing<Entry>?, albums: Listing<Entry>?, artists: Listing<Entry>?, playlists: Listing<Entry>?
        subscript(kind: Music.Kind) -> Listing<Entry>? {
            switch kind { case .track: tracks; case .album: albums; case .artist: artists; case .playlist: playlists }
        }
    }
    private struct Saved: Decodable { let item: Entry?; let track: Entry? }

    private struct Entry: Decodable {
        struct Named: Decodable { let name: String? }
        struct Picture: Decodable { let url: String; let width: Int? }
        struct Owner: Decodable { let display_name: String? }
        struct Album: Decodable { let images: [Picture]? }
        let type: String?, id: String?, uri: String?, name: String?
        let artists: [Named]?, images: [Picture]?, album: Album?, owner: Owner?, duration_ms: Double?

        /// nil for what cannot be played here, such as files that were only on someone's computer.
        var music: Music? {
            guard let kind = type.flatMap(Music.Kind.init), let id, let uri, uri.hasPrefix("spotify:\(kind.rawValue):"), let name else { return nil }
            let people = (artists ?? []).compactMap(\.name).joined(separator: ", ")
            let subtitle = switch kind {
            case .track, .album: people
            case .playlist: owner?.display_name ?? ""
            case .artist: ""
            }
            // The smallest picture that is still sharp in a row.
            let pictures = images ?? album?.images ?? []
            let picture = pictures.filter { $0.width ?? 0 >= 64 }.min { $0.width! < $1.width! } ?? pictures.first
            return Music(kind: kind, id: id, uri: uri, title: name, subtitle: subtitle, cover: picture.flatMap { URL(string: $0.url) }, duration: duration_ms.map { $0 / 1000 })
        }
    }

    private static func unique(_ list: Listing<Entry>?) -> [Music] {
        var seen = Set<String>()
        return (list?.items ?? []).compactMap { $0?.music }.filter { seen.insert($0.uri).inserted }
    }

    private static func random(_ count: Int) -> String {
        base64(Data((0..<count).map { _ in UInt8.random(in: .min ... .max) }))
    }

    private static func base64(_ data: Data) -> String {
        data.base64EncodedString().replacingOccurrences(of: "+", with: "-").replacingOccurrences(of: "/", with: "_").replacingOccurrences(of: "=", with: "")
    }
}
