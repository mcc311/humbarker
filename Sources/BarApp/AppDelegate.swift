import AppKit
import BarCore

let appName = Bundle.main.object(forInfoDictionaryKey: "CFBundleName") as? String ?? "MenubarPlayer"
let bundleID = Bundle.main.bundleIdentifier ?? "dev.local.menubar-player"

/// Gives freed memory back to the system once a window is really gone.
@MainActor
func returnMemory() {
    DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) { malloc_zone_pressure_relief(nil, 0) }
}

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    private let defaults = UserDefaults.standard
    let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
    private(set) var engine: Engine!
    private(set) var settings: SettingsWindow!
    private(set) var api: WebAPI!
    private var playTask: Task<Void, Never>?
    private(set) var barkingDog: BarkingDog?
    private(set) var longTitle: ScrollingTitle?
    private(set) var model: SettingsModel!
    private var nowPlaying: NowPlaying!
    private let network = LocalNetwork()
    private var updateTimer: Timer?
    private(set) var panel: GlassPanel?
    private var player: PlayerPanel?
    private var panelClosed = Date.distantPast

    func applicationDidFinishLaunching(_ notification: Notification) {
        #if MOCK_ENGINE
        let source = Scenes.source
        #else
        let source = SoloistSource.spotify
        #endif
        let store = SoloistStore(root: URL.applicationSupportDirectory.appending(path: bundleID),
                                 cache: URL.cachesDirectory.appending(path: bundleID), source: source)
        engine = Engine(store: store, deviceName: "\(Host.current().localizedName ?? "Mac") (\(appName))",
                        volume: defaults.object(forKey: "volume") as? Int ?? 100)
        #if MOCK_ENGINE
        api = WebAPI(file: store.accountFile, send: Scenes.send)
        #else
        api = WebAPI(file: store.accountFile)
        #endif
        api.onChange = { [weak self] in self?.settings.refresh() }
        model = SettingsModel(engine: engine, api: api, network: network)
        network.changed = { [weak self] in self?.refresh() }
        network.allowed = { [weak self] in self?.engine.restart() }
        engine.idleLimit = model.idleLimit
        model.preferencesChanged = { [weak self] in self?.refresh() }
        settings = SettingsWindow(model: model)
        nowPlaying = NowPlaying(engine: engine)
        engine.onChange = { [weak self] in self?.refresh() }

        NSApp.mainMenu = shortcuts()
        item.button?.imagePosition = .imageLeading
        item.button?.target = self
        item.button?.action = #selector(togglePanel)
        refresh()
        engine.start()

        let timer = Timer(timeInterval: 86400, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.checkForUpdate() }
        }
        timer.tolerance = 3600
        RunLoop.main.add(timer, forMode: .common)
        updateTimer = timer
        checkForUpdate()

        #if MOCK_ENGINE
        if Scenes.run(self) { return }
        #endif
        // Show people where the app is, but stay out of the way when the Mac starts.
        let event = NSAppleEventManager.shared().currentAppleEvent
        let atLogin = event?.paramDescriptor(forKeyword: keyAEPropData)?.enumCodeValue == keyAELaunchedAsLogInItem
        if !atLogin { DispatchQueue.main.async { self.openFront() } }
    }

    /// Opening the app again, for example from Spotlight.
    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows: Bool) -> Bool {
        openFront()
        return false
    }

    func applicationWillTerminate(_ notification: Notification) { engine.shutdown() }

    private func openFront() { engine.isSetUp ? openPanel() : settings.show() }
    private func checkForUpdate() { Task { await engine.update() } }

    private func refresh() {
        let player = engine.player
        // Only pairing needs the network search. Playback and control go through Soloist itself.
        switch engine.phase {
        case .needsPairing: network.start()
        case .starting: break
        default: network.stop()
        }
        let failed = if case .failed = engine.phase { true } else { false }
        showItem(barks: player.isPlayingHere && !failed, title: model.showsTitle && player.isPlayingHere && !failed ? player.title : "")
        if failed { item.button?.image = NSImage(systemSymbolName: "exclamationmark.triangle", accessibilityDescription: appName) }
        item.button?.appearsDisabled = !player.isPlayingHere && engine.isSetUp && !failed
        item.button?.toolTip = player.title.isEmpty ? appName : "\(player.title) — \(player.artist)"
        if defaults.object(forKey: "volume") as? Int != engine.volume { defaults.set(engine.volume, forKey: "volume") }
        self.player?.refresh()
        panel?.fit()
        settings.refresh()
        nowPlaying.refresh()
    }

    // MARK: Menu bar

    /// The dog barks while music plays here. People who asked macOS for less motion get a still dog and a shortened title.
    private func showItem(barks: Bool, title: String) {
        guard let button = item.button else { return }
        let moves = barks && !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion, isLong = ScrollingTitle.isLong(title), scrolls = moves && isLong, gap: CGFloat = 6
        if !moves { barkingDog?.removeFromSuperview(); barkingDog = nil } else if barkingDog == nil {
            let dog = BarkingDog()
            button.addSubview(dog)
            barkingDog = dog
        }
        if longTitle?.title != (scrolls ? title : nil) {
            longTitle?.removeFromSuperview()
            longTitle = scrolls ? ScrollingTitle(title) : nil
            if let longTitle { button.addSubview(longTitle) }
        }
        let width = Dog.size.width + (scrolls ? gap + ScrollingTitle.width : 0), text = scrolls ? "\(appName)，\(title)" : appName
        // A new picture is costly, so only when it differs.
        if !moves { button.image = barks ? Dog.still : Dog.quiet }
        else if button.image?.size.width != width || button.image?.accessibilityDescription != text || button.image === Dog.still { button.image = Dog.blank(width: width, describedAs: text) }
        var short = title
        if isLong { while !short.isEmpty, ScrollingTitle.isLong(short + "…") { short.removeLast() }; short += "…" }
        let shown = title.isEmpty || scrolls ? "" : " " + short
        if button.title != shown { button.title = shown }

        guard moves, let place = (button.cell as? NSButtonCell)?.imageRect(forBounds: button.bounds), place.width > 0 else { return }
        barkingDog?.setFrameOrigin(NSPoint(x: place.minX, y: place.midY - Dog.size.height / 2))
        if let longTitle { longTitle.setFrameOrigin(NSPoint(x: place.minX + Dog.size.width + gap, y: (place.midY - longTitle.bounds.height / 2).rounded())) }
    }

    /// The newest choice wins. Goes on when the panel closes.
    private func play(_ music: Music, in source: MusicSource?) {
        playTask?.cancel()
        playTask = Task {
            if let source, music.kind == .track, await engine.becomeReady(), let device = engine.deviceID {
                do { return try await api.play(music, in: source, on: device) } catch {}
            }
            // Search results stand alone. Also the way out when Spotify refuses to start the list at this song.
            if !Task.isCancelled { await engine.play(uri: music.uri) }
        }
    }

    // MARK: Panel

    @objc private func togglePanel() {
        if let panel { return panel.close() }
        // The click that closes the panel also reaches the icon: do not open it again.
        if Date().timeIntervalSince(panelClosed) > 0.3 { openPanel() }
    }

    func makePlayer() -> PlayerPanel {
        PlayerPanel(engine: engine, api: api, network: network,
                    playMusic: { [weak self] in self?.play($0, in: $1) }, openSettings: { [weak self] in self?.showSettings() })
    }

    func openPanel() {
        guard panel == nil, let button = item.button else { return }
        let content = makePlayer()
        let new = GlassPanel(content: content)
        content.accentChanged = { [weak new] in new?.tint($0?.withAlphaComponent(0.18)) }
        new.closed = { [weak self] in
            self?.panel = nil
            self?.player = nil
            self?.panelClosed = Date()
            self?.item.button?.highlight(false)
            returnMemory()
        }
        panel = new
        player = content
        new.open(under: button)
        // After the click ends, or the button clears its own highlight.
        DispatchQueue.main.async { [weak self] in self?.item.button?.highlight(self?.panel != nil) }
    }

    @objc private func showSettings() { panel?.close(); settings.show() }

    /// A menu bar app never shows its main menu, but the menu is what makes ⌘V and the like work.
    private func shortcuts() -> NSMenu {
        let menu = NSMenu(), row = NSMenuItem(), commands = NSMenu()
        for (action, key) in [(#selector(NSText.cut), "x"), (#selector(NSText.copy(_:)), "c"), (#selector(NSText.paste), "v"),
                              (#selector(NSText.selectAll), "a"), (#selector(NSWindow.performClose), "w"),
                              (#selector(showSettings), ","), (#selector(NSApplication.terminate), "q")] {
            commands.addItem(withTitle: key, action: action, keyEquivalent: key)
        }
        row.submenu = commands
        menu.addItem(row)
        return menu
    }
}
