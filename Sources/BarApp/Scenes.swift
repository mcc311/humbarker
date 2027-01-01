#if MOCK_ENGINE
import AppKit
import BarCore
import SwiftUI

/// Test build only: walks through every state with the stand-in engine and saves a picture of each, all in the background.
@MainActor
enum Scenes {
    private static let environment = ProcessInfo.processInfo.environment

    static var source: SoloistSource {
        let archive = URL(filePath: environment["MOCK_ARCHIVE"]!)
        return SoloistSource(fetch: {
            try await Task.sleep(for: .seconds(1))
            let copy = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
            try FileManager.default.copyItem(at: archive, to: copy)
            return copy
        }, verify: { _ in true })
    }

    /// Answers like Spotify's Web API.
    static let send: WebAPI.Send = { request in
        let path = request.url!.path, cover = ProcessInfo.processInfo.environment["MOCK_COVER"] ?? ""
        try await Task.sleep(for: .milliseconds(150))
        func entry(_ kind: String, _ n: Int, _ name: String) -> [String: Any] {
            ["type": kind, "id": "\(kind)\(n)", "uri": "spotify:\(kind):\(n)", "name": name, "artists": [["name": "測試歌手"]], "duration_ms": kind == "track" ? 127_000 + n * 9_000 : NSNull(),
             "owner": ["display_name": "我"], "images": n % 4 == 3 ? [] : [["url": "file://\(cover)?\(n)", "width": 64]]]
        }
        func some(_ kind: String, _ count: Int, _ name: String) -> [String: Any] {
            ["items": (1...count).map { entry(kind, $0, $0 == 2 ? "\(name) \($0)：名稱很長很長很長很長，用來檢查截斷" : "\(name) \($0)") }]
        }
        var status = 200, answer: [String: Any]
        switch path {
        case "/api/token": answer = ["access_token": "a", "expires_in": 3600, "refresh_token": "r"]
        case "/v1/me/playlists": answer = some("playlist", 14, "我的歌單")
        case "/v1/me/tracks", "/v1/playlists/playlist1/items":
            answer = ["items": (some("track", 50, "第")["items"] as! [[String: Any]]).map { ["item": $0] }, "next": "more"]
        case "/v1/me/player/recently-played": answer = ["items": (some("track", 5, "聽過")["items"] as! [[String: Any]]).map { ["track": $0] }]
        case "/v1/me/library/contains": return (Data("[false]".utf8), HTTPURLResponse(url: request.url!, statusCode: 200, httpVersion: nil, headerFields: nil)!)
        case "/v1/me/library": answer = [:]
        case "/v1/me/player/devices":
            answer = ["devices": [["id": "p", "name": "手機", "type": "Smartphone", "is_active": false, "is_restricted": false], ["id": "s", "name": "客廳喇叭", "type": "Speaker", "is_active": false, "is_restricted": false]]]
        case "/v1/search":
            let nothing = request.url!.query()!.contains("nothing")
            answer = nothing ? [:] : ["best_match": ["items": [entry("artist", 1, "歌手 1")]], "tracks": some("track", 6, "歌曲"), "playlists": some("playlist", 6, "歌單"), "albums": some("album", 6, "專輯"), "artists": some("artist", 6, "歌手")]
        case "/repos/mcc311/humbarker/releases/latest": answer = ["tag_name": "v9.0.0"]
        default: status = 404; answer = [:]
        }
        return (try JSONSerialization.data(withJSONObject: answer), HTTPURLResponse(url: request.url!, statusCode: status, httpVersion: nil, headerFields: nil)!)
    }

    /// Nothing here is ever put on the screen, so the person can keep working. The glass itself is the one thing it cannot show.
    static func run(_ app: AppDelegate) -> Bool {
        guard let path = environment["MOCK_SCENES"] else { return false }
        NSApp.appearance = NSAppearance(named: environment["MOCK_DARK"] == nil ? .aqua : .darkAqua)
        let folder = URL(filePath: path)
        Task {
            let engine = app.engine!, data = engine.store.dataFolder
            @MainActor func logIn() async {
                let login = app.api.login(clientID: "mock")
                let state = URLComponents(url: login.url, resolvingAgainstBaseURL: false)!.queryItems!.first { $0.name == "state" }!.value!
                try? await app.api.finish(login, with: URL(string: "\(WebAPI.redirect)?code=c&state=\(state)")!)
            }
            @MainActor func panel(_ name: String, open: Bool = false, volume: Bool = false, modes: Bool = false, type: String? = nil, hide: Bool = false, connect: Bool = false, _ act: @MainActor (LibraryView) -> Void = { _ in }) async {
                let player = app.makePlayer(), stage = Stage(player)
                await pause(0.4)
                if open { player.toggleDrawer(); await pause(0.5) }
                if volume { player.toggleVolume() }
                if let type { player.offer?.type(type); await pause(0.3) }
                if hide { press(L("不再顯示"), in: stage.root); await pause(0.3) }
                if connect { await logIn(); app.show(player); await pause(0.9) }
                if modes { player.tapAll(); await pause(0.5); print("devices:", await player.deviceTitles()) }
                if let view = find(stage.root) { act(view); await pause(0.9) }
                stage.save(folder.appending(path: "\(name)-panel.png"))
                stage.close()
            }
            @MainActor func settings(_ name: String, _ search: SettingsModel.SearchSetup = .closed, hasKeyPage: Bool = false, hasAppPage: Bool = false) async {
                app.model.search = search
                defer { app.model.search = .closed }
                let stage = Stage(NSHostingController(rootView: SettingsView(model: app.model, hasKeyPage: hasKeyPage, hasAppPage: hasAppPage)))
                await pause(0.4)
                stage.save(folder.appending(path: "\(name)-settings.png"))
                stage.close()
            }
            await pause(0.3)
            if !app.model.hasAgreed {
                if environment["MOCK_DAILY"] == nil { await panel("0-terms"); await settings("0-terms"); print("before the terms:", engine.phase, "running", engine.isRunning) }
                app.model.agree()
            }
            memory("launched")
            if environment["MOCK_DAILY"] != nil {
                await until { engine.phase == .ready }
                engine.play()
                await pause(1); memory("playing, nothing opened")
                // For a recording of just this part of the screen.
                try? "\(Int(app.item.button!.window!.frame.maxX))".write(to: folder.appending(path: "right-end"), atomically: true, encoding: .utf8)
                engine.next(); await pause(2)
                print("button", app.item.button!.bounds, "dog", app.stage.dog?.frame as Any, "title", app.stage.title?.frame as Any)
                // macOS draws the menu bar itself, so only a screen recording shows how this looks (see MenuBarStage).
                @MainActor func watch(_ name: String, _ seconds: Double, _ act: @MainActor () -> Void) async {
                    act(); await pause(seconds)
                    let stage = app.stage
                    print("button \(name): width \(app.item.length), dog at \(Int(stage.dog?.frame.minX ?? -1)), title \(stage.title?.title ?? "-")")
                }
                let stage = app.stage, song = engine.player.title
                await watch("pause", 2.5) { engine.pause() }
                await watch("play", 2.5) { engine.play() }
                for name in ["Hey Jude", "A Much Longer Title Than Before 很長的歌名", "Hi", ""] { await watch("song \(name.count)", 1.8) { stage.show(song: name, isDimmed: true) } }
                await watch("song again", 1.8) { stage.show(song: song, isDimmed: true) }
                await watch("nervous pause", 3) { Task { for quick in [nil, song, nil, song, nil] as [String?] { stage.show(song: quick, isDimmed: true); await pause(0.12) } } }
                await watch("play from short", 2) { stage.show(song: "Hi", isDimmed: true) }
                await watch("longer", 2) { stage.show(song: song, isDimmed: true) }
                let before = clock()
                await pause(8)
                print(String(format: "cpu %.2f%% while playing", (clock() - before) / 8 * 100))
                let small = app.makePlayer(), first = Stage(small); await pause(1); first.save(nil); memory("capsule open")
                small.toggleDrawer(); await pause(1); first.save(nil); memory("drawer open"); first.close()
                await pause(1); memory("panel closed")
                final class Weak { weak var value: AnyObject?; init(_ value: AnyObject?) { self.value = value } }
                var old: [Weak] = []
                for _ in 0..<30 {
                    let player = app.makePlayer(), stage = Stage(player); player.toggleDrawer(); await pause(0.25)
                    old.append(Weak(find(stage.root))); stage.save(nil); stage.close()
                }
                await pause(1); memory("opened 30 more times, still alive: \(old.filter { $0.value != nil }.count)")
                // This account is from before the newest permissions.
                await settings("old-login")
                return NSApp.terminate(nil)
            }
            for (name, dog) in [("quiet", Dog.quiet), ("barking", Dog.still)] {
                try? (dog.representations[1] as? NSBitmapImageRep)?.representation(using: .png, properties: [:])?.write(to: folder.appending(path: "0-menubar-\(name).png"))
            }
            await panel("1-start"); await settings("1-start")
            engine.install()
            await settings("2-downloading")
            await until { engine.phase == .needsKey }
            await settings("3-key"); await settings("3b-paste", hasKeyPage: true)
            try? await engine.save(key: "demo")
            await until { engine.phase == .needsPairing }
            await panel("4-pairing"); await settings("4-pairing")
            try? Data().write(to: data.appending(path: "pair-now"))
            await until { engine.phase == .ready }
            await panel("5-paired"); await settings("5-paired"); await settings("5b-create", .create); await settings("5b2-opened", .create, hasAppPage: true); await settings("5c-paste", .paste)
            engine.play()
            await until { engine.player.isPlayingHere }
            await panel("6-playing"); await panel("6-playing-open", open: true)
            await panel("6a-typed", open: true, type: "周")
            await panel("6d-connects-while-open", open: true, connect: true); app.api.disconnect()
            await panel("6b-hidden", open: true, type: "周", hide: true); await panel("6c-hidden-again", open: true)
            engine.next()
            await pause(0.3)
            await panel("7-long-title")
            await logIn()
            await panel("a-connected"); await panel("a-open", open: true); await panel("a-volume", open: true, volume: true); await panel("a-modes", open: true, modes: true); await settings("a-connected")
            // Another language while the settings are open.
            let open = Stage(NSHostingController(rootView: SettingsView(model: app.model)))
            await pause(0.4); app.model.language = "ja"; await pause(0.4)
            open.save(folder.appending(path: "a-language-settings.png"))
            app.model.language = ""
            open.close()
            await panel("b-search", open: true) { $0.type("歌") }
            await panel("b2-artists", open: true) { $0.type("歌"); $0.pick(3) }
            await panel("b3-last", open: true) { view in
                view.type("歌")
                Task { await pause(0.6); for _ in 0..<30 { view.press(#selector(NSResponder.moveDown)) } }
            }
            await panel("c-nothing", open: true) { $0.type("nothing") }
            for (name, steps) in [("d0-liked", 4), ("d-playlist", 5), ("e-closed-list", 6)] {
                await panel(name, open: true) { for _ in 0..<steps { $0.press(#selector(NSResponder.moveDown)) }; $0.press(#selector(NSResponder.insertNewline)) }
            }
            await panel("f-history", open: true) { view in
                view.type("歌")
                Task {
                    await pause(0.5)
                    view.press(#selector(NSResponder.insertNewline))
                    for _ in 0..<2 { view.press(#selector(NSResponder.moveDown)); view.press(#selector(NSResponder.insertNewline)) }
                    view.press(#selector(NSResponder.cancelOperation))
                }
            }
            engine.rest()
            await panel("8-resting")
            try? "{\"crash\": true}".write(to: data.appending(path: "mock.json"), atomically: true, encoding: .utf8)
            await pause(0.5)
            engine.start()
            await until(20) { if case .failed = engine.phase { true } else { false } }
            await panel("9-failed"); await settings("9-failed")
            NSApp.terminate(nil)
        }
        return true
    }

    /// A window that is never shown. It gives views the size and appearance they would have.
    @MainActor
    private final class Stage {
        let root: NSView
        private let content: NSViewController
        private let window: NSWindow

        init(_ content: NSViewController) {
            self.content = content
            root = content.view
            window = NSWindow(contentRect: NSRect(origin: .zero, size: content.view.fittingSize), styleMask: .borderless, backing: .buffered, defer: false)
            window.isReleasedWhenClosed = false
            window.contentView = root
            content.viewWillAppear(); content.viewDidAppear()
        }

        func save(_ url: URL?) {
            window.setContentSize(root.fittingSize)
            root.layoutSubtreeIfNeeded()
            guard let picture = root.bitmapImageRepForCachingDisplay(in: root.bounds) else { return }
            root.effectiveAppearance.performAsCurrentDrawingAppearance {
                NSGraphicsContext.saveGraphicsState()
                NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: picture)
                NSColor.windowBackgroundColor.setFill()
                root.bounds.fill()
                NSGraphicsContext.restoreGraphicsState()
            }
            root.cacheDisplay(in: root.bounds, to: picture)
            if let url { try? picture.representation(using: .png, properties: [:])?.write(to: url) }
        }

        func close() { content.viewDidDisappear(); window.contentView = nil; window.close() }
    }

    private static func find(_ view: NSView) -> LibraryView? { view as? LibraryView ?? view.subviews.lazy.compactMap(find).first }

    private static func press(_ title: String, in view: NSView) {
        if let button = view as? NSButton, button.title == title { return button.performClick(nil) }
        view.subviews.forEach { press(title, in: $0) }
    }

    private static func memory(_ label: String) {
        var info = task_vm_info_data_t()
        var count = mach_msg_type_number_t(MemoryLayout<task_vm_info_data_t>.size / MemoryLayout<integer_t>.size)
        _ = withUnsafeMutablePointer(to: &info) { $0.withMemoryRebound(to: integer_t.self, capacity: Int(count)) { task_info(mach_task_self_, task_flavor_t(TASK_VM_INFO), $0, &count) } }
        print("memory \(info.phys_footprint / 1_048_576) MB:", label)
    }

    /// Seconds of processor time so far.
    private static func clock() -> Double {
        var usage = rusage(); getrusage(RUSAGE_SELF, &usage)
        return Double(usage.ru_utime.tv_sec + usage.ru_stime.tv_sec) + Double(usage.ru_utime.tv_usec + usage.ru_stime.tv_usec) / 1e6
    }

    private static func pause(_ seconds: Double) async { try? await Task.sleep(for: .seconds(seconds)) }
    private static func until(_ seconds: Double = 8, _ test: @MainActor () -> Bool) async {
        let end = Date().addingTimeInterval(seconds)
        while !test(), Date() < end { await pause(0.05) }
    }
}
#endif
