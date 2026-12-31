import Foundation
import XCTest
@testable import BarCore

@MainActor
final class EngineTests: XCTestCase {
    private var root: URL!
    private var engine: Engine!

    override func setUp() async throws {
        root = FileManager.default.temporaryDirectory.appending(path: "bar-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
    }

    override func tearDown() async throws {
        engine?.shutdown()
        try? FileManager.default.removeItem(at: root)
    }

    /// Packs the mock as Spotify packs Soloist, built `age` days ago.
    private func archive(age: Double = 0, version: String = "2.1.0") throws -> URL {
        let source = Bundle.module.url(forResource: "mock_soloist", withExtension: "py", subdirectory: "Fixtures")!
        let built = Int(Date().timeIntervalSince1970 - age * 86400)
        let text = try String(contentsOf: source, encoding: .utf8)
            .replacingOccurrences(of: "BUILT = 0", with: "BUILT = \(built)")
            .replacingOccurrences(of: "VERSION = \"2.1.0\"", with: "VERSION = \"\(version)\"")
        let folder = root.appending(path: "pack-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let file = folder.appending(path: "soloist")
        try text.write(to: file, atomically: true, encoding: .utf8)
        try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: file.path)
        let tar = Process()
        tar.executableURL = URL(filePath: "/usr/bin/tar")
        tar.arguments = ["-czf", folder.path + ".tar.gz", "-C", folder.path, "soloist"]
        try tar.run(); tar.waitUntilExit()
        return URL(filePath: folder.path + ".tar.gz")
    }

    private func store(_ archive: URL, trusted: Bool = true) -> SoloistStore {
        SoloistStore(root: root.appending(path: "support"), cache: root.appending(path: "cache"),
                     source: SoloistSource(fetch: {
                         let copy = archive.deletingLastPathComponent().appending(path: "dl-\(UUID().uuidString)")
                         try FileManager.default.copyItem(at: archive, to: copy)
                         return copy
                     }, verify: { _ in trusted }))
    }

    private func make(_ store: SoloistStore, idle: TimeInterval? = nil) -> Engine {
        engine = Engine(store: store, deviceName: "Test Mac", idleLimit: idle, pairingGrace: 0.2, resumeGrace: 0.5)
        return engine
    }

    /// Installs and saves a key, with the mock behaving as `settings` says.
    private func ready(_ store: SoloistStore, _ settings: String = "{}") async throws {
        let build = try await store.install()
        try await store.save(key: "test-key", with: build)
        try settings.write(to: store.data.appending(path: "mock.json"), atomically: true, encoding: .utf8)
    }

    private func wait(_ what: String, _ seconds: Double = 8, _ test: () -> Bool) async throws {
        let end = Date().addingTimeInterval(seconds)
        while !test() {
            if Date() > end { return XCTFail("timed out: \(what), phase \(engine.phase)") }
            try await Task.sleep(for: .milliseconds(20))
        }
    }

    private func log(_ store: SoloistStore) -> [String] {
        ((try? String(contentsOf: store.data.appending(path: "mock.log"), encoding: .utf8)) ?? "").split(separator: "\n").map(String.init)
    }

    func testFirstRunFromNothingToPlaying() async throws {
        let store = try store(archive())
        let engine = make(store)
        engine.start()
        XCTAssertEqual(engine.phase, .needsSoloist)
        engine.install()
        try await wait("key prompt") { engine.phase == .needsKey }
        try "{\"logged_in\": false}".write(to: store.data.appending(path: "mock.json"), atomically: true, encoding: .utf8)
        try await engine.save(key: "abc123")
        XCTAssertEqual(try String(contentsOf: store.data.appending(path: "key"), encoding: .utf8), "abc123")
        try await wait("pairing") { engine.phase == .needsPairing }
        try Data().write(to: store.data.appending(path: "pair-now"))
        try await wait("ready") { engine.phase == .ready && !engine.player.title.isEmpty }
        engine.togglePlay()
        try await wait("playing") { engine.player.isPlayingHere }
        XCTAssertEqual(engine.player.title, "第 1 首歌")
        XCTAssertEqual(engine.player.artist, "測試歌手")
    }

    func testControls() async throws {
        let store = try store(archive())
        try await ready(store)
        let engine = make(store)
        engine.start()
        try await wait("ready") { engine.phase == .ready }
        let arguments = try XCTUnwrap(log(store).first { $0.hasPrefix("args ") })
        XCTAssertTrue(arguments.contains("--initial-volume 100"))
        XCTAssertFalse(arguments.contains("--volume-passthrough"), "the phone must be able to change the volume")
        engine.play(); engine.next(); engine.setVolume(73)
        try await wait("changes") { engine.player.title == "第 2 首歌" && engine.player.volume == 73 }
        engine.togglePlay()
        try await wait("paused") { !engine.player.isPlayingHere }
        engine.seek(to: 12.5)
        try await wait("seek") { self.log(store).contains("seek {\"position_ms\": 12500}") }
    }

    func testShuffleAndRepeat() async throws {
        let store = try store(archive())
        try await ready(store)
        let engine = make(store)
        engine.start()
        try await wait("ready") { engine.phase == .ready }
        engine.toggleShuffle()
        XCTAssertTrue(engine.player.shuffles)
        for expected in ["context", "track", "off"] {
            engine.cycleRepeat()
            XCTAssertEqual(engine.player.repeats.rawValue, expected)
        }
        engine.cycleRepeat(); engine.cycleRepeat()
        let last = "set_repeat_track {\"enabled\": true}"
        try await wait("sent") { self.log(store).filter { $0 == last }.count == 2 }
        engine.next()
        try await wait("answered") { engine.player.title == "第 2 首歌" }
        XCTAssertTrue(engine.player.shuffles)
        XCTAssertEqual(engine.player.repeats, .track)
    }

    func testIdleStopsTheProcessAndPlayBringsItBack() async throws {
        let store = try store(archive())
        try await ready(store)
        let engine = make(store, idle: 0.6)
        engine.start()
        try await wait("ready") { engine.phase == .ready }
        let pid = try XCTUnwrap(engine.processID)
        engine.play()
        try await wait("playing") { engine.player.isPlayingHere }
        try await Task.sleep(for: .seconds(1.2))
        XCTAssertEqual(engine.phase, .ready, "must not stop while music plays")
        engine.pause()
        try await wait("resting") { engine.phase == .resting && !engine.isRunning }
        XCTAssertNotEqual(kill(pid, 0), 0, "process must be gone")
        XCTAssertEqual(engine.player.title, "第 1 首歌", "the song stays on screen")
        engine.play()
        try await wait("playing again") { engine.player.isPlayingHere }
    }

    func testPlayStartsLastContextWhenTheSessionForgotIt() async throws {
        let store = try store(archive())
        try await ready(store)
        let engine = make(store)
        engine.start()
        try await wait("ready") { !engine.player.contextURI.isEmpty }
        try "{\"lost_session\": true}".write(to: store.data.appending(path: "mock.json"), atomically: true, encoding: .utf8)
        engine.rest()
        engine.play()
        try await wait("playing") { engine.player.isPlayingHere }
        XCTAssertTrue(log(store).contains("play {\"uri\": \"spotify:playlist:p\"}"))
    }

    func testExpiredBuildIsReplacedOnStart() async throws {
        let store = try store(archive(age: 1, version: "2.2.0"))
        try await ready(store)
        let old = SoloistBuild(version: "2.0.0", built: Date().addingTimeInterval(-91 * 86400))
        let folder = store.builds.appending(path: old.folder)
        try FileManager.default.moveItem(at: store.executable(try XCTUnwrap(store.current)).deletingLastPathComponent(), to: folder)
        try JSONEncoder().encode(old).write(to: store.root.appending(path: "build.json"))
        let engine = make(store)
        engine.start()
        try await wait("ready") { engine.phase == .ready }
        XCTAssertEqual(engine.build?.version, "2.2.0")
        XCTAssertFalse(FileManager.default.fileExists(atPath: folder.path), "old build is removed")
        XCTAssertTrue(store.hasKey)
    }

    func testDueBuildUpdatesWithoutInterruptingMusic() async throws {
        let first = try store(archive(age: 80, version: "2.1.0"))
        try await ready(first)
        let newer = try store(archive(age: 1, version: "2.3.0"))
        let engine = make(newer, idle: 1)
        engine.start()
        engine.play()
        try await wait("playing") { engine.player.isPlayingHere }
        let pid = engine.processID
        await engine.update()
        XCTAssertEqual(engine.build?.version, "2.3.0")
        XCTAssertEqual(engine.processID, pid)
        XCTAssertTrue(engine.player.isPlayingHere)
        engine.pause()
        try await wait("resting") { engine.phase == .resting && !engine.isRunning }
        engine.play()
        try await wait("playing on the new build") { engine.player.isPlayingHere }
        XCTAssertEqual(log(newer).filter { $0.hasPrefix("start") }, ["start 2.1.0", "start 2.3.0"])
    }

    func testFreshBuildIsNotDownloadedAgain() async throws {
        let first = try store(archive(age: 10))
        try await ready(first)
        let engine = make(try store(archive(age: 0, version: "9.9")))
        await engine.update()
        XCTAssertEqual(first.current?.version, "2.1.0")
    }

    func testUnsignedDownloadIsNeverInstalled() async throws {
        let store = try store(archive(), trusted: false)
        do { _ = try await store.install(); XCTFail("installed") } catch { XCTAssertEqual(error as? SoloistError, .signature) }
        XCTAssertNil(store.current)
        XCTAssertEqual(try FileManager.default.contentsOfDirectory(atPath: store.builds.path), [])
    }

    func testFailedUpdateKeepsTheOldBuild() async throws {
        let good = try store(archive(age: 80))
        try await ready(good)
        let engine = make(try store(archive(), trusted: false))
        await engine.update()
        XCTAssertNotNil(engine.updateError)
        XCTAssertEqual(good.current?.version, "2.1.0")
    }

    func testPlayMovesMusicHereFromAnotherDevice() async throws {
        for settings in ["{\"elsewhere\": true}", "{\"elsewhere\": true, \"pauses_on_move\": true}"] {
            let store = try store(archive())
            try await ready(store, settings)
            let engine = make(store)
            engine.start()
            try await wait("elsewhere") { engine.player.isPlayingElsewhere }
            engine.togglePlay()
            try await wait("playing here") { engine.player.isPlayingHere }
            XCTAssertTrue(log(store).contains("activate {}"))
            engine.shutdown()
            try await wait("stopped") { !engine.isRunning }
        }
    }

    func testPlayingAChosenSongWakesTheEngineAndMovesMusicHere() async throws {
        let store = try store(archive())
        try await ready(store, "{\"elsewhere\": true}")
        let engine = make(store)
        engine.start()
        try await wait("ready") { engine.phase == .ready }
        engine.rest()
        await engine.play(uri: "spotify:track:chosen")
        try await wait("command") { self.log(store).last?.contains("chosen") == true }
        try await wait("playing here") { engine.player.isPlayingHere }
        XCTAssertEqual(log(store).suffix(2), ["activate {}", "play {\"uri\": \"spotify:track:chosen\"}"])
    }

    func testRestartRunsOneNewProcess() async throws {
        let store = try store(archive())
        try await ready(store)
        let engine = make(store)
        engine.start()
        try await wait("ready") { engine.phase == .ready }
        let pid = try XCTUnwrap(engine.processID)
        engine.restart()
        try await wait("ready again") { engine.phase == .ready && engine.processID != pid }
        XCTAssertNotEqual(kill(pid, 0), 0)
        XCTAssertEqual(log(store).filter { $0.hasPrefix("start") }.count, 2)
    }

    func testCrashLoopGivesUp() async throws {
        let store = try store(archive())
        try await ready(store, "{\"crash\": true}")
        let engine = make(store)
        engine.start()
        try await wait("failure", 20) { if case .failed = engine.phase { true } else { false } }
        XCTAssertEqual(log(store).filter { $0.hasPrefix("start") }.count, 4)
    }

    /// A real executable, because the check looks at the path of the running program.
    func testLeftoverSoloistIsStoppedButOtherProgramsAreNot() async throws {
        let store = try store(archive())
        try store.prepare()
        let code = root.appending(path: "wait.c")
        try "#include <unistd.h>\nint main(void) { sleep(60); return 0; }".write(to: code, atomically: true, encoding: .utf8)
        for (folder, shouldStop) in [(store.builds.appending(path: "old"), true), (root.appending(path: "other"), false)] {
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            let file = folder.appending(path: "soloist")
            let compiled = try await SoloistStore.run(URL(filePath: "/usr/bin/cc"), [code.path, "-o", file.path])
            XCTAssertEqual(compiled.status, 0)
            let child = Process()
            child.executableURL = file
            try child.run()
            try String(child.processIdentifier).write(to: store.data.appending(path: "soloist.pid"), atomically: true, encoding: .utf8)
            store.stopOrphan()
            try await Task.sleep(for: .milliseconds(300))
            XCTAssertEqual(child.isRunning, !shouldStop)
            child.terminate()
        }
    }

    func testBadKeyIsRefused() async throws {
        let store = try store(archive())
        let build = try await store.install()
        for key in ["", "has space", "多位元組"] {
            do { try await store.save(key: key, with: build); XCTFail(key) } catch { XCTAssertEqual(error as? SoloistError, .key) }
        }
        XCTAssertFalse(store.hasKey)
    }

    func testRealSignatureRuleRejectsOtherSoftware() {
        XCTAssertFalse(SoloistSource.spotify.verify(URL(filePath: "/usr/bin/tar")))
    }
}
