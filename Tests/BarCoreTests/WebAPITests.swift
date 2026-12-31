import Foundation
import XCTest
@testable import BarCore

@MainActor
final class WebAPITests: XCTestCase {
    /// Answers requests from a script and remembers them.
    private final class Server: @unchecked Sendable {
        private let lock = NSLock()
        private var stored: [URLRequest] = []
        var answers: [String: [(Int, String)]] = [:]
        var requests: [URLRequest] { lock.withLock { stored } }
        func send(_ request: URLRequest) async throws -> (Data, URLResponse) {
            try await Task.sleep(for: .milliseconds(20))
            let path = request.url!.path
            let (status, body) = lock.withLock { () -> (Int, String) in
                stored.append(request)
                guard var list = answers[path], !list.isEmpty else { return (500, "{}") }
                let answer = list.count > 1 ? list.removeFirst() : list[0]
                answers[path] = list
                return answer
            }
            return (Data(body.utf8), HTTPURLResponse(url: request.url!, statusCode: status, httpVersion: nil, headerFields: ["Retry-After": "7"])!)
        }
        func count(_ path: String) -> Int { requests.filter { $0.url!.path == path }.count }
    }

    private var folder: URL!
    private var file: URL { folder.appending(path: "account.json") }
    private let id = String(repeating: "a1", count: 16)
    private let tokenPath = "/api/token"

    override func setUp() async throws { folder = FileManager.default.temporaryDirectory.appending(path: "api-\(UUID().uuidString)") }
    override func tearDown() async throws { try? FileManager.default.removeItem(at: folder) }

    private func grant(_ access: String, refresh: String? = nil) -> (Int, String) {
        (200, "{\"access_token\":\"\(access)\",\"expires_in\":3600\(refresh.map { ",\"refresh_token\":\"\($0)\"" } ?? "")}")
    }
    private func query(_ url: URL) -> [String: String] {
        Dictionary(uniqueKeysWithValues: URLComponents(url: url, resolvingAgainstBaseURL: false)!.queryItems!.map { ($0.name, $0.value ?? "") })
    }
    private func body(_ request: URLRequest) -> String { String(decoding: request.httpBody ?? Data(), as: UTF8.self) }
    private func connected(_ server: Server) throws -> WebAPI {
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        try Data("{\"clientID\":\"\(id)\",\"refreshToken\":\"old\"}".utf8).write(to: file)
        return WebAPI(file: file, send: { try await server.send($0) })
    }
    private func track(_ n: Int) -> String {
        "{\"type\":\"track\",\"id\":\"t\(n)\",\"uri\":\"spotify:track:t\(n)\",\"name\":\"Song \(n)\",\"duration_ms\":127000,\"artists\":[{\"name\":\"A\"},{\"name\":\"B\"}],\"album\":{\"images\":[{\"url\":\"https://i.scdn.co/640\",\"width\":640},{\"url\":\"https://i.scdn.co/300\",\"width\":300},{\"url\":\"https://i.scdn.co/64\",\"width\":64}]}}"
    }

    func testLoginKeepsTheAccountPrivateAndAcrossLaunches() async throws {
        let server = Server()
        server.answers[tokenPath] = [grant("one", refresh: "r1")]
        let api = WebAPI(file: file, send: { try await server.send($0) })
        let login = api.login(clientID: id), asked = query(login.url)
        XCTAssertEqual(asked["redirect_uri"], "humbarker://callback")
        XCTAssertEqual(asked["code_challenge_method"], "S256")
        try await api.finish(login, with: URL(string: "humbarker://callback?code=c%2B1&state=\(asked["state"]!)")!)
        XCTAssertTrue(api.isConnected)
        XCTAssertTrue(body(server.requests[0]).contains("code=c%2B1"))
        XCTAssertFalse(body(server.requests[0]).contains("client_secret"))
        let mode = try FileManager.default.attributesOfItem(atPath: file.path)[.posixPermissions] as? Int
        XCTAssertEqual(mode, 0o600)
        XCTAssertTrue(WebAPI(file: file).isConnected)
        api.disconnect()
        XCTAssertFalse(WebAPI(file: file).isConnected)
    }

    func testLoginRefusesAnswersThatAreNotOurs() async throws {
        let server = Server()
        let api = WebAPI(file: file, send: { try await server.send($0) })
        let login = api.login(clientID: id), state = query(login.url)["state"]!
        for (answer, expected) in [("code=c&state=other", WebAPIError.login), ("code=c", .login), ("error=access_denied&state=\(state)", .denied)] {
            do { try await api.finish(login, with: URL(string: "humbarker://callback?\(answer)")!); XCTFail(answer) }
            catch { XCTAssertEqual(error as? WebAPIError, expected, answer) }
        }
        XCTAssertTrue(server.requests.isEmpty)
        XCTAssertFalse(api.isConnected)
    }

    func testManyRequestsShareOneRefreshAndKeepTheNewToken() async throws {
        let server = Server()
        server.answers = [tokenPath: [grant("one", refresh: "new")], "/v1/me/tracks": [(200, "{\"items\":[]}")], "/v1/me/playlists": [(200, "{\"items\":[]}")]]
        let api = try connected(server)
        async let a = api.page(.liked), b = api.page(.playlists), c = api.page(.liked)
        _ = try await (a, b, c)
        XCTAssertEqual(server.count(tokenPath), 1)
        XCTAssertTrue(try String(contentsOf: file, encoding: .utf8).contains("\"new\""))
    }

    func testRejectedTokenIsReplacedOnce() async throws {
        let server = Server()
        server.answers = [tokenPath: [grant("one"), grant("two")], "/v1/me/tracks": [(401, "{}"), (200, "{\"items\":[]}")]]
        let api = try connected(server)
        _ = try await api.page(.liked)
        XCTAssertEqual(server.requests.last?.value(forHTTPHeaderField: "Authorization"), "Bearer two")
    }

    func testAnEndedLoginDisconnectsButATroubledServerDoesNot() async throws {
        let server = Server()
        server.answers[tokenPath] = [(503, "")]
        let api = try connected(server)
        do { _ = try await api.page(.liked); XCTFail("503") } catch { XCTAssertEqual(error as? WebAPIError, .server(503)) }
        XCTAssertTrue(api.isConnected)
        server.answers[tokenPath] = [(400, "{\"error\":\"invalid_grant\"}")]
        do { _ = try await api.page(.liked); XCTFail("grant") } catch { XCTAssertEqual(error as? WebAPIError, .expired) }
        XCTAssertFalse(api.isConnected)
        XCTAssertFalse(FileManager.default.fileExists(atPath: file.path))
    }

    func testSearchSkipsHolesAndKeepsTheOrder() async throws {
        let server = Server()
        let playlist = "{\"type\":\"playlist\",\"id\":\"p\",\"uri\":\"spotify:playlist:p\",\"name\":\"List\",\"owner\":{\"display_name\":\"Me\"},\"images\":[{\"url\":\"https://mosaic.scdn.co/x\",\"width\":null}]}"
        server.answers = [tokenPath: [grant("one")], "/v1/search": [(200, "{\"tracks\":{\"items\":[\(track(1)),\(track(1)),null]},\"playlists\":{\"items\":[null,\(playlist)]},\"albums\":{\"items\":[]},\"artists\":null}")]]
        let found = try await connected(server).search("a+b & 周杰倫").items
        XCTAssertEqual(found.map(\.title), ["Song 1", "List"])
        XCTAssertEqual(found[0].subtitle, "A, B")
        XCTAssertEqual(found[0].duration, 127)
        XCTAssertNil(found[1].duration)
        XCTAssertEqual(found[0].cover?.path, "/64")
        XCTAssertEqual(found[1].cover?.path, "/x")
        let url = server.requests.last!.url!
        XCTAssertTrue(url.query(percentEncoded: true)!.contains("a%2Bb%20%26%20"))
        XCTAssertLessThanOrEqual(Int(query(url)["limit"]!)!, 10, "Spotify refuses more")
    }

    func testTheBestMatchComesFirstAndOnlyOnce() async throws {
        let server = Server()
        server.answers = [tokenPath: [grant("one")], "/v1/search": [(200, "{\"best_match\":{\"items\":[\(track(2))]},\"tracks\":{\"items\":[\((1...6).map(track).joined(separator: ","))]}}"),
                                                                     (200, "{\"best_match\":{\"items\":[]},\"tracks\":{\"items\":[]}}")]]
        let api = try connected(server), found = try await api.search("x")
        XCTAssertEqual(found.best?.id, "t2")
        XCTAssertEqual(found.items.map(\.id), ["t1", "t3", "t4", "t5", "t6"])
        XCTAssertEqual(query(server.requests.last!.url!)["best_match"], "true")
        let nothing = try await api.search("y")
        XCTAssertEqual(nothing, SearchResults(best: nil, items: []))
    }

    func testOneKindContinuesUntilSpotifyStops() async throws {
        let server = Server()
        server.answers = [tokenPath: [grant("one")], "/v1/search": [(200, "{\"tracks\":{\"items\":[\(track(1)),null],\"next\":\"more\"}}")]]
        let api = try connected(server), page = try await api.search("x", only: .track, from: 10)
        XCTAssertEqual(page, MusicPage(items: page.items, next: 12))
        XCTAssertEqual(page.items.map(\.id), ["t1"])
        let sent = query(server.requests.last!.url!)
        XCTAssertEqual([sent["type"], sent["offset"], sent["limit"]], ["track", "10", "10"])
        let last = try await api.search("x", only: .track, from: 990)
        XCTAssertNil(last.next)
    }

    func testLastSongsComeOnceAndAnOldLoginOnlyMissesThem() async throws {
        let server = Server()
        let played = [1, 1, 2, 3, 4].map { "{\"track\":\(track($0))}" }.joined(separator: ",")
        server.answers = [tokenPath: [grant("one")], "/v1/me/player/recently-played": [(200, "{\"items\":[\(played)]}"), (403, "")]]
        let api = try connected(server)
        try await api.updateLastSongs()
        XCTAssertEqual(api.lastSongs.map(\.id), ["t1", "t2", "t3"])
        do { try await api.updateLastSongs(); XCTFail("403") } catch { XCTAssertEqual(error as? WebAPIError, .forbidden) }
        XCTAssertTrue(api.isConnected)
    }

    func testSearchHistoryKeepsTheNewestOnce() {
        let name = "history-\(UUID())", defaults = UserDefaults(suiteName: name)!
        defer { defaults.removePersistentDomain(forName: name) }
        let history = SearchHistory(defaults)
        for n in [1, 2, 1, 3, 4] { history.add(Music(kind: .track, id: "\(n)", uri: "u\(n)", title: "", subtitle: "", cover: nil)) }
        XCTAssertEqual(history.items.map(\.id), ["4", "3", "1"])
        history.clear()
        XCTAssertEqual(history.items, [])
    }

    func testAnOldLoginAsksForTheNewPermissionsAndKeepsThemAfterARefresh() async throws {
        let server = Server()
        let api = try connected(server)
        XCTAssertTrue(api.needsNewLogin)
        server.answers = [tokenPath: [(200, "{\"access_token\":\"a\",\"expires_in\":0,\"refresh_token\":\"r1\"}"), grant("b", refresh: "r2")],
                          "/v1/me/library/contains": [(200, "[true]")]]
        let login = api.login(clientID: id)
        try await api.finish(login, with: URL(string: "humbarker://callback?code=c&state=\(query(login.url)["state"]!)")!)
        XCTAssertFalse(api.needsNewLogin)
        let liked = try await api.isLiked("spotify:track:1")
        XCTAssertTrue(liked)
        XCTAssertFalse(WebAPI(file: file).needsNewLogin)
    }

    func testLikingAndDevices() async throws {
        let server = Server()
        server.answers = [tokenPath: [grant("one")], "/v1/me/library": [(200, "")], "/v1/me/player": [(204, "")], "/v1/me/player/devices": [(200, """
            {"devices":[{"id":"a","name":"Phone","type":"Smartphone","is_active":true,"is_restricted":false},{"id":null,"name":"x"},{"id":"b","name":"Car","type":"Automobile","is_restricted":true}]}
            """)]]
        let api = try connected(server)
        for likes in [true, false] {
            try await api.setLiked("spotify:track:1", likes)
            XCTAssertEqual(server.requests.last?.httpMethod, likes ? "PUT" : "DELETE")
            XCTAssertEqual(query(server.requests.last!.url!), ["uris": "spotify:track:1"])
        }
        let devices = try await api.devices()
        XCTAssertEqual(devices, [SpotifyDevice(id: "a", name: "Phone", type: "smartphone", isActive: true)])
        try await api.move(to: devices[0])
        XCTAssertEqual(body(server.requests.last!), "{\"device_ids\":[\"a\"]}")
    }

    func testListsContinueAfterItemsThatCannotPlay() async throws {
        let server = Server()
        let local = "{\"item\":{\"type\":\"track\",\"id\":null,\"uri\":\"spotify:local:x\",\"name\":\"File\"}}"
        server.answers = [tokenPath: [grant("one")],
                          "/v1/playlists/p/items": [(200, "{\"items\":[{\"item\":\(track(1))},\(local),{\"item\":null},{\"track\":\(track(2))}],\"next\":\"more\"}")]]
        let page = try await connected(server).page(.playlist("p"))
        XCTAssertEqual(page.items.map(\.id), ["t1", "t2"])
        XCTAssertEqual(page.next, 4)
    }

    func testPlayStartsTheListAtTheSong() async throws {
        let server = Server()
        server.answers = [tokenPath: [grant("one")], "/v1/me": [(200, "{\"id\":\"me\"}")], "/v1/me/player/play": [(204, "")]]
        let api = try connected(server)
        let song = Music(kind: .track, id: "t", uri: "spotify:track:t", title: "", subtitle: "", cover: nil)
        try await api.play(song, in: .liked, on: "mac")
        let sent = try JSONSerialization.jsonObject(with: server.requests.last!.httpBody!) as! [String: Any]
        XCTAssertEqual(sent["context_uri"] as? String, "spotify:user:me:collection")
        XCTAssertEqual((sent["offset"] as? [String: String])?["uri"], "spotify:track:t")
        XCTAssertEqual(query(server.requests.last!.url!)["device_id"], "mac")
    }

    func testErrorsSayWhatToDo() async throws {
        let server = Server()
        server.answers = [tokenPath: [grant("one")], "/v1/playlists/p/items": [(404, ""), (403, ""), (429, "")]]
        let api = try connected(server)
        for expected in [WebAPIError.missing, .forbidden, .busy(7)] {
            do { _ = try await api.page(.playlist("p")); XCTFail("\(expected)") } catch { XCTAssertEqual(error as? WebAPIError, expected) }
        }
    }
}
