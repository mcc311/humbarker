import AppKit
import BarCore

/// A small capsule with what plays. Its search button opens the panel downwards: search and lists first, the capsule under them, the volume last.
/// Built when the panel opens and dropped when it closes.
@MainActor
final class PlayerPanel: NSViewController {
    private static let inset: CGFloat = 18, width: CGFloat = 340, coverSize: CGFloat = 40
    private let api: WebAPI
    private let playMusic: (Music, MusicSource?) -> Void
    /// What is around the capsule while the panel is open. Made anew each time, so the capsule alone stays light.
    private var extras: [NSView] = []
    private var library: LibraryView?
    private var speaker: NSButton?, heartButton: NSButton?, shuffleButton: NSButton?, repeatButton: NSButton?
    private var besidesVolume: [NSView] = []
    private var isLiked = false, likedURI = ""
    private var likeTask: Task<Void, Never>?
    private var notice: String?
    /// The capsule's distances: tight alone, roomier and in line with the list while the panel is open.
    private var distances: [(constraint: NSLayoutConstraint, alone: CGFloat, open: CGFloat)] = []
    private let engine: Engine
    private let network: LocalNetwork
    private let openSettings: () -> Void
    var accentChanged: (NSColor?) -> Void = { _ in }

    private let cover = NSImageView()
    private let titleLabel = PlayerPanel.label(.systemFont(ofSize: 13.5, weight: .semibold), .labelColor)
    private let artistLabel = PlayerPanel.label(.systemFont(ofSize: 11.5), .secondaryLabelColor)
    private let position = LevelBar(label: L("播放位置"))
    private let volume = LevelBar(label: L("音量"))
    private lazy var timeline = Timeline(position)
    private let levelLabel = PlayerPanel.label(.monospacedDigitSystemFont(ofSize: 11, weight: .regular), .secondaryLabelColor)
    private let setupTitle = PlayerPanel.label(.systemFont(ofSize: 15, weight: .semibold), .labelColor)
    private let setupText = PlayerPanel.label(.systemFont(ofSize: 12), .secondaryLabelColor, lines: 4)
    private var setupButton: NSButton!
    private var previousButton: NSButton!, toggleButton: NSButton!, nextButton: NSButton!, searchButton: NSButton!
    /// Set by someone who does not want search. The settings still offer it.
    private static let hidesOfferKey = "hidesSearchOffer"
    private var showsTop: Bool { api.isConnected || !UserDefaults.standard.bool(forKey: Self.hidesOfferKey) }
    private var playerBox: NSStackView!, setupBox: NSView!
    private var coverURL: URL?
    private var coverTask: Task<Void, Never>?
    private var accent: NSColor?
    private var clock: Timer?
    private var holdPositionUntil = Date.distantPast

    init(engine: Engine, api: WebAPI, network: LocalNetwork, playMusic: @escaping (Music, MusicSource?) -> Void, openSettings: @escaping () -> Void) {
        self.engine = engine
        self.api = api
        self.playMusic = playMusic
        self.network = network
        self.openSettings = openSettings
        super.init(nibName: nil, bundle: nil)
    }
    required init?(coder: NSCoder) { nil }

    override func loadView() {
        cover.wantsLayer = true
        cover.layer?.cornerRadius = Self.coverSize / 2
        cover.layer?.masksToBounds = true
        cover.setAccessibilityElement(false)
        position.changed = { [weak self] in self?.seek($0); self?.tick() }
        position.dragged = { [weak self] in self?.tick() }
        timeline.changed = { [weak self] in self?.tick() }
        volume.isContinuous = true
        volume.strength = 0.6
        volume.changed = { [weak self] in self?.engine.setVolume(Int(($0 * 100).rounded())); self?.showLevel() }

        previousButton = RoundButton("backward.fill", L("上一首"), 13, side: 30, target: self, action: #selector(tapPrevious))
        toggleButton = RoundButton("play.fill", L("播放"), 14, side: 34, solid: true, target: self, action: #selector(tapToggle))
        nextButton = RoundButton("forward.fill", L("下一首"), 13, side: 30, target: self, action: #selector(tapNext))
        searchButton = RoundButton("magnifyingglass", L("搜尋和音量"), 14, side: 30, target: self, action: #selector(toggleDrawer))
        searchButton.keyEquivalent = "f"
        searchButton.keyEquivalentModifierMask = .command

        setupButton = NSButton(title: "", target: self, action: #selector(tapSetup))
        setupButton.controlSize = .large
        setupButton.keyEquivalent = "\r"
        let setup = Self.column([Self.row([setupTitle, Self.spacer()]), setupText, setupButton], spacing: 14)
        setup.setCustomSpacing(6, after: setup.views[0])
        setup.edgeInsets = NSEdgeInsets(top: Self.inset, left: Self.inset, bottom: Self.inset, right: Self.inset)
        setupBox = setup
        let player = Self.column([capsule()], spacing: 0)
        playerBox = player

        let stack = Self.column([player, setup], spacing: 0)
        stack.translatesAutoresizingMaskIntoConstraints = false
        let root = NSView()
        root.addSubview(stack)
        NSLayoutConstraint.activate([
            stack.leadingAnchor.constraint(equalTo: root.leadingAnchor), stack.trailingAnchor.constraint(equalTo: root.trailingAnchor),
            stack.topAnchor.constraint(equalTo: root.topAnchor), stack.bottomAnchor.constraint(equalTo: root.bottomAnchor),
            root.widthAnchor.constraint(equalToConstant: Self.width),
            player.widthAnchor.constraint(equalToConstant: Self.width), setup.widthAnchor.constraint(equalToConstant: Self.width),
        ] + setup.views.map { $0.widthAnchor.constraint(equalToConstant: Self.width - Self.inset * 2) })
        view = root
        refresh()
    }

    private func capsule() -> NSView {
        let words = Self.column([titleLabel, artistLabel], spacing: 1)
        words.setHuggingPriority(.init(1), for: .horizontal)
        let song = Self.row([cover, words, previousButton, toggleButton, nextButton, searchButton], spacing: 4)
        song.setCustomSpacing(10, after: cover)
        song.setCustomSpacing(8, after: words)
        let box = NSView()
        for view in [song, timeline] as [NSView] { view.translatesAutoresizingMaskIntoConstraints = false; box.addSubview(view) }
        distances = [
            (box.heightAnchor.constraint(equalToConstant: 0), 64, 86),
            (song.leadingAnchor.constraint(equalTo: box.leadingAnchor), 10, 16), (song.trailingAnchor.constraint(equalTo: box.trailingAnchor), -12, -12),
            (song.topAnchor.constraint(equalTo: box.topAnchor), 8, 16),
            (timeline.leadingAnchor.constraint(equalTo: box.leadingAnchor), 26, 18), (timeline.trailingAnchor.constraint(equalTo: box.trailingAnchor), -26, -18),
            (timeline.bottomAnchor.constraint(equalTo: box.bottomAnchor), -1, -4),
        ]
        for item in distances { item.constraint.constant = item.alone }
        NSLayoutConstraint.activate(distances.map(\.constraint) + [
            box.widthAnchor.constraint(equalToConstant: Self.width),
            cover.widthAnchor.constraint(equalToConstant: Self.coverSize), cover.heightAnchor.constraint(equalToConstant: Self.coverSize),
            song.heightAnchor.constraint(equalToConstant: Self.coverSize),
        ])
        return box
    }

    /// The library, or the way to add it. Its button to close is where the search button was, so a second click closes it.
    private func makeTop() -> NSView {
        let close = RoundButton("chevron.up", L("收起"), 13, side: 30, target: self, action: #selector(toggleDrawer))
        close.keyEquivalent = "f"
        close.keyEquivalentModifierMask = .command
        if api.isConnected {
            let library = LibraryView(api: api, closeButton: close, play: playMusic, openSettings: openSettings, dismiss: { [weak self] in self?.toggleDrawer() })
            self.library = library
            return library
        }
        let connect = plain("magnifyingglass", L("加上搜尋和歌單"), 12, #selector(tapSetup))
        connect.title = " " + L("加上搜尋和歌單…")
        connect.imagePosition = .imageLeading
        connect.imageHugsTitle = true
        connect.font = .systemFont(ofSize: 13)
        let hide = plain("xmark", L("不再顯示"), 10, #selector(hideOffer))
        hide.widthAnchor.constraint(equalToConstant: 24).isActive = true
        hide.heightAnchor.constraint(equalToConstant: 24).isActive = true
        let row = Self.row([connect, hide, Self.spacer(), close], spacing: 6)
        row.edgeInsets = NSEdgeInsets(top: 0, left: 16, bottom: 0, right: 12)
        row.heightAnchor.constraint(equalToConstant: 54).isActive = true
        return row
    }

    private func makeFooter() -> NSView {
        let menu = icon("ellipsis", L("選單"), #selector(showMenu)), speaker = icon("speaker.wave.2.fill", L("音量"), #selector(toggleVolume))
        let shuffle = icon("shuffle", L("隨機播放"), #selector(tapShuffle)), again = icon("repeat", L("循環播放"), #selector(tapRepeat))
        self.speaker = speaker; shuffleButton = shuffle; repeatButton = again
        var left = [shuffle, again], right = [speaker, menu]
        if api.isConnected {
            let heart = icon("heart", L("加入喜歡的歌曲"), #selector(tapHeart)), devices = icon("laptopcomputer.and.iphone", L("播放裝置"), #selector(showDevices))
            heartButton = heart
            left.insert(heart, at: 0); right.insert(devices, at: 0)
            besidesVolume = left + [devices]
        } else { besidesVolume = left }
        volume.isHidden = true; levelLabel.isHidden = true
        levelLabel.setContentHuggingPriority(.required, for: .horizontal)
        levelLabel.setContentCompressionResistancePriority(.required, for: .horizontal)
        let space = Self.spacer()
        besidesVolume.append(space)
        let footer = Self.row(left + [space, volume, levelLabel] + right, spacing: 12)
        footer.edgeInsets = NSEdgeInsets(top: 0, left: 16, bottom: 8, right: 16)
        footer.heightAnchor.constraint(equalToConstant: 44).isActive = true
        return footer
    }

    private func icon(_ name: String, _ label: String, _ action: Selector) -> NSButton {
        let button = plain(name, label, 13, action)
        button.imagePosition = .imageOnly
        button.widthAnchor.constraint(equalToConstant: 24).isActive = true
        button.heightAnchor.constraint(equalToConstant: 24).isActive = true
        return button
    }

    /// The slider takes the place of the other buttons, and only when asked for.
    @objc func toggleVolume() {
        let shows = volume.isHidden
        volume.isHidden = !shows; levelLabel.isHidden = !shows
        for view in besidesVolume { view.isHidden = shows }
        speaker?.contentTintColor = shows ? .labelColor : .secondaryLabelColor
    }

    private func showLevel() {
        let level = engine.volume, name = level == 0 ? "speaker.slash.fill" : level < 34 ? "speaker.wave.1.fill" : level < 67 ? "speaker.wave.2.fill" : "speaker.wave.3.fill"
        speaker?.image = Self.image(name, L("音量"), 13)
        speaker?.toolTip = L("音量 %@%%", level)
        levelLabel.stringValue = "\(level)%"
    }

    /// Shuffle, repeat and the heart, in the cover's colour while they are on.
    private func showModes() {
        guard !extras.isEmpty else { return }
        let player = engine.player, canControl = engine.phase == .ready
        func mark(_ button: NSButton?, _ name: String, _ label: String, _ isOn: Bool, _ isEnabled: Bool) {
            button?.image = Self.image(name, label, 13)
            button?.toolTip = label
            button?.contentTintColor = isOn ? accent ?? .controlAccentColor : .secondaryLabelColor
            button?.isEnabled = isEnabled
        }
        mark(shuffleButton, "shuffle", player.shuffles ? L("隨機播放：開") : L("隨機播放：關"), player.shuffles, canControl)
        let modes: [Player.Repeat: String] = [.off: L("循環播放：關"), .context: L("循環播放：整張"), .track: L("循環播放：這首歌")]
        mark(repeatButton, player.repeats == .track ? "repeat.1" : "repeat", modes[player.repeats]!, player.repeats != .off, canControl)
        let isSong = player.uri.hasPrefix("spotify:track:")
        mark(heartButton, isLiked ? "heart.fill" : "heart", isLiked ? L("從喜歡的歌曲移除") : L("加入喜歡的歌曲"), isLiked, isSong)
        guard heartButton != nil, isSong, likedURI != player.uri else { return }
        let uri = player.uri
        likedURI = uri
        isLiked = false
        mark(heartButton, "heart", L("加入喜歡的歌曲"), false, true)
        likeTask?.cancel()
        likeTask = Task {
            guard let answer = try? await api.isLiked(uri), !Task.isCancelled, likedURI == uri else { return }
            isLiked = answer
            showModes()
        }
    }

    @objc private func tapShuffle() { engine.toggleShuffle() }
    @objc private func tapRepeat() { engine.cycleRepeat() }

    @objc private func tapHeart() {
        if api.needsNewLogin { return openSettings() }
        let uri = engine.player.uri, wanted = !isLiked
        likeTask?.cancel()
        isLiked = wanted
        showModes()
        // Goes on when the panel closes.
        Task {
            do { try await api.setLiked(uri, wanted) } catch {
                if likedURI == uri { isLiked = !wanted; showModes() }
                say(error.localizedDescription)
            }
        }
    }

    /// Instead of the artist for a moment.
    private func say(_ text: String) {
        notice = text
        refresh()
        Task {
            try? await Task.sleep(for: .seconds(4))
            if notice == text { notice = nil; refresh() }
        }
    }

    @objc private func showDevices(_ sender: NSButton) {
        if api.needsNewLogin { return openSettings() }
        sender.isEnabled = false
        Task {
            defer { sender.isEnabled = true }
            do {
                let all = try await api.devices()
                guard sender.window != nil, !sender.isHidden else { return }
                popUp(deviceMenu(all), at: NSPoint(x: 0, y: sender.bounds.maxY + 4), in: sender)
            } catch { say(error.localizedDescription) }
        }
    }

    private func deviceMenu(_ all: [SpotifyDevice]) -> NSMenu {
        let menu = NSMenu(), others = all.filter { $0.id != engine.deviceID && $0.name != engine.deviceName }
        menu.autoenablesItems = false
        func add(_ title: String, _ symbol: String, _ isActive: Bool, _ device: SpotifyDevice?) {
            let item = menu.addItem(withTitle: title, action: #selector(chooseDevice), keyEquivalent: "")
            item.target = self
            item.image = NSImage(systemSymbolName: symbol, accessibilityDescription: nil)
            item.state = isActive ? .on : .off
            item.representedObject = device
        }
        add(L("這台 Mac"), "desktopcomputer", engine.player.isActive, nil)
        for device in others {
            let symbol = switch device.type { case "smartphone": "iphone"; case "tablet": "ipad"; case "computer": "laptopcomputer"; case "tv": "tv"; case "automobile": "car"; default: "hifispeaker" }
            add(device.name, symbol, device.isActive && !engine.player.isActive, device)
        }
        if others.isEmpty {
            menu.addItem(.separator())
            menu.addItem(withTitle: L("找不到其他裝置，先在上面打開 Spotify"), action: nil, keyEquivalent: "").isEnabled = false
        }
        return menu
    }

    @objc private func chooseDevice(_ item: NSMenuItem) {
        guard item.state == .off else { return }
        let device = item.representedObject as? SpotifyDevice
        Task {
            guard let device else { return await engine.moveHere() }
            do { try await api.move(to: device) } catch { say(error.localizedDescription) }
        }
    }

    @objc func toggleDrawer() {
        let opens = extras.isEmpty
        if opens {
            let top = showsTop ? [makeTop(), Divider()] : [], footer = makeFooter()
            extras = top + [footer]
            for (index, view) in top.enumerated() { playerBox.insertArrangedSubview(view, at: index) }
            playerBox.addArrangedSubview(footer)
            for view in extras { view.widthAnchor.constraint(equalToConstant: Self.width).isActive = true }
            markPlaying()
            showLevel()
            showModes()
        } else {
            view.window?.makeFirstResponder(nil)
            library?.close()
            library = nil
            speaker = nil; heartButton = nil; shuffleButton = nil; repeatButton = nil
            besidesVolume = []
            likeTask?.cancel(); likedURI = ""
            extras.forEach { $0.removeFromSuperview() }
            extras = []
        }
        for item in distances { item.constraint.constant = opens ? item.open : item.alone }
        searchButton.isHidden = opens && showsTop
        showUnfoldButton()
        (view.window as? GlassPanel)?.fit()
        if let library { view.window?.makeFirstResponder(library.search) }
    }

    /// A magnifier only where there is something to search. With no row on top, the same button also closes.
    private func showUnfoldButton() {
        let (name, label) = !extras.isEmpty ? ("chevron.up", L("收起")) : api.isConnected ? ("magnifyingglass", L("搜尋和音量")) : ("chevron.down", L("更多"))
        searchButton.image = Self.image(name, label, name == "magnifyingglass" ? 14 : 13)
        searchButton.toolTip = label
    }

    @objc func hideOffer() {
        UserDefaults.standard.set(true, forKey: Self.hidesOfferKey)
        guard !extras.isEmpty else { return }
        extras.dropLast().forEach { $0.removeFromSuperview() }
        extras = extras.suffix(1)
        searchButton.isHidden = false
        showUnfoldButton()
        (view.window as? GlassPanel)?.fit()
    }

    override func viewDidAppear() {
        super.viewDidAppear()
        clock?.invalidate()
        let timer = Timer(timeInterval: 1, repeats: true) { [weak self] _ in MainActor.assumeIsolated { self?.tick() } }
        timer.tolerance = 0.1
        RunLoop.main.add(timer, forMode: .common)
        clock = timer
    }

    override func viewDidDisappear() {
        super.viewDidDisappear()
        clock?.invalidate(); clock = nil
        coverTask?.cancel()
        likeTask?.cancel()
        library?.close()
    }

    // MARK: Content

    func refresh() {
        guard isViewLoaded else { return }
        let player = engine.player, hasSong = !player.title.isEmpty, setup = setupMessage
        playerBox.isHidden = setup != nil
        setupBox.isHidden = setup == nil
        if let setup {
            setupTitle.stringValue = setup.title
            setupText.stringValue = setup.text
            setupButton.title = setup.button
        }

        titleLabel.stringValue = hasSong ? player.title : L("還沒有播放")
        titleLabel.toolTip = titleLabel.stringValue
        let note: String? = switch engine.phase {
        case .resting: L("已休息，按播放恢復")
        case .starting: L("正在啟動…")
        case _ where player.isPlayingElsewhere: L("按播放移到這台 Mac")
        case _ where !hasSong: api.isConnected ? L("按搜尋選一首歌") : L("在手機選一首歌")
        default: player.isActive ? nil : L("這台 Mac 沒在播放")
        }
        artistLabel.stringValue = notice ?? note ?? player.artist
        artistLabel.toolTip = artistLabel.stringValue
        showUnfoldButton()
        markPlaying()
        let playing = player.isPlayingHere
        toggleButton.image = Self.image(playing ? "pause.fill" : "play.fill", playing ? L("暫停") : L("播放"), 14)
        toggleButton.toolTip = playing ? L("暫停") : player.isPlayingElsewhere ? L("在這台 Mac 播放") : L("播放")
        toggleButton.isEnabled = engine.phase != .starting
        let canControl = engine.phase == .ready && hasSong
        previousButton.isEnabled = canControl
        nextButton.isEnabled = canControl
        position.isEnabled = canControl && player.duration > 0
        // Soloist would pass the change on to the device that has the music.
        volume.isEnabled = !player.isPlayingElsewhere
        if !volume.isDragging { volume.value = Double(engine.volume) / 100 }
        showLevel()
        showModes()
        tick()
        showCover(setup == nil ? player.cover : nil)
    }

    private var setupMessage: (title: String, text: String, button: String)? {
        switch engine.phase {
        case .failed(let reason): return (L("無法播放"), reason, L("打開設定"))
        case .installing: return (engine.isSetUp ? L("正在更新") : L("正在下載"), L("正在從 Spotify 取得播放引擎，完成後會自動繼續。"), L("打開設定"))
        case .needsPairing where network.isBlocked: return (L("手機找不到這台 Mac"), L("macOS 還沒允許 %@ 使用區域網路。", appName), L("打開設定"))
        case .needsPairing where engine.store.hasKey: return (L("和手機配對"), L("在手機的 Spotify 點裝置圖示，選「%@」。", engine.deviceName), L("打開設定"))
        default: return engine.isSetUp ? nil : (L("歡迎使用 %@", appName), L("還差幾步就能播放，只要設定一次。"), L("完成設定"))
        }
    }

    private func tick() {
        let player = engine.player, elapsed = player.elapsed()
        if !position.isDragging, Date() > holdPositionUntil { position.value = player.duration > 0 ? elapsed / player.duration : 0 }
        timeline.show(position.isDragging ? position.value * player.duration : elapsed, of: player.duration)
    }

    private func showCover(_ url: URL?) {
        guard url != coverURL || cover.image == nil else { return }
        coverURL = url
        coverTask?.cancel()
        cover.imageScaling = .scaleNone
        cover.contentTintColor = .tertiaryLabelColor
        cover.layer?.backgroundColor = NSColor.gray.withAlphaComponent(0.18).cgColor
        cover.image = Self.image("music.note", "", 16)
        use(nil)
        guard let url else { return }
        coverTask = Task {
            guard let art = await Artwork.load(url, pixels: Int(Self.coverSize) * 2), !Task.isCancelled, coverURL == url else { return }
            cover.imageScaling = .scaleProportionallyUpOrDown
            cover.image = art.image
            use(art.accent)
        }
    }

    private func use(_ color: NSColor?) {
        accent = color
        position.color = color ?? .labelColor
        accentChanged(color)
        markPlaying()
        showModes()
    }

    private func markPlaying() {
        library?.playing = .init(uri: engine.player.uri, isPlaying: engine.player.isPlayingHere, accent: accent)
    }

    // MARK: Actions

    @objc private func tapToggle() { engine.togglePlay() }
    @objc private func tapNext() { engine.next() }
    @objc private func tapPrevious() { engine.previous() }
    @objc private func tapSetup() { openSettings() }
    private func seek(_ value: Double) {
        holdPositionUntil = Date().addingTimeInterval(1)
        engine.seek(to: value * engine.player.duration)
    }

    @objc private func showMenu(_ sender: NSButton) { popUpMenu(at: NSPoint(x: 0, y: sender.bounds.maxY + 4), in: sender) }
    override func rightMouseDown(with event: NSEvent) { popUpMenu(at: view.convert(event.locationInWindow, from: nil), in: view) }

    private func popUpMenu(at place: NSPoint, in source: NSView) {
        let menu = NSMenu()
        menu.addItem(withTitle: L("設定…"), action: #selector(tapSetup), keyEquivalent: ",").target = self
        menu.addItem(.separator())
        menu.addItem(withTitle: L("結束 %@", appName), action: #selector(NSApplication.terminate), keyEquivalent: "q")
        popUp(menu, at: place, in: source)
    }

    private func popUp(_ menu: NSMenu, at place: NSPoint, in source: NSView) {
        let panel = view.window as? GlassPanel
        panel?.isTrackingMenu = true
        menu.popUp(positioning: nil, at: place, in: source)
        panel?.isTrackingMenu = false
    }

    // MARK: Pieces

    private static func label(_ font: NSFont, _ color: NSColor, lines: Int = 1) -> NSTextField {
        let label = lines == 1 ? NSTextField(labelWithString: "") : NSTextField(wrappingLabelWithString: "")
        label.isSelectable = false
        label.font = font
        label.textColor = color
        label.maximumNumberOfLines = lines
        label.lineBreakMode = lines == 1 ? .byTruncatingTail : .byWordWrapping
        label.cell?.truncatesLastVisibleLine = true
        label.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        return label
    }

    private static func row(_ views: [NSView], spacing: CGFloat = 8) -> NSStackView {
        let row = NSStackView(views: views)
        row.spacing = spacing
        return row
    }

    private static func column(_ views: [NSView], spacing: CGFloat) -> NSStackView {
        let column = NSStackView(views: views)
        column.orientation = .vertical
        column.alignment = .leading
        column.spacing = spacing
        return column
    }

    private static func spacer() -> NSView {
        let view = NSView()
        view.setContentHuggingPriority(.init(1), for: .horizontal)
        return view
    }

    private static func image(_ name: String, _ label: String, _ size: CGFloat) -> NSImage? {
        NSImage(systemSymbolName: name, accessibilityDescription: label)?.withSymbolConfiguration(.init(pointSize: size, weight: .semibold))
    }

    private func plain(_ name: String, _ label: String, _ size: CGFloat, _ action: Selector) -> NSButton {
        let button = NSButton(image: Self.image(name, label, size)!, target: self, action: action)
        button.isBordered = false
        button.contentTintColor = .secondaryLabelColor
        button.toolTip = label
        return button
    }
}

/// The capsule's buttons: a solid circle for play, bare ones beside it. Glass on glass would vanish.
@MainActor
private final class RoundButton: NSButton {
    private let solid: Bool
    private var isHovered = false { didSet { needsDisplay = true } }

    init(_ name: String, _ label: String, _ size: CGFloat, side: CGFloat, solid: Bool = false, target: AnyObject, action: Selector) {
        self.solid = solid
        super.init(frame: .zero)
        image = NSImage(systemSymbolName: name, accessibilityDescription: label)?.withSymbolConfiguration(.init(pointSize: size, weight: .semibold))
        self.target = target
        self.action = action
        isBordered = false
        imagePosition = .imageOnly
        toolTip = label
        contentTintColor = solid ? .windowBackgroundColor : .labelColor
        widthAnchor.constraint(equalToConstant: side).isActive = true
        heightAnchor.constraint(equalToConstant: side).isActive = true
        addTrackingArea(NSTrackingArea(rect: .zero, options: [.mouseEnteredAndExited, .activeAlways, .inVisibleRect], owner: self))
    }
    required init?(coder: NSCoder) { nil }

    override var alignmentRectInsets: NSEdgeInsets { NSEdgeInsets() }
    override func mouseEntered(with event: NSEvent) { isHovered = true }
    override func mouseExited(with event: NSEvent) { isHovered = false }
    override func draw(_ dirtyRect: NSRect) {
        let strength = solid ? (isHighlighted ? 0.6 : isHovered ? 0.8 : 0.9) : (isHighlighted ? 0.24 : isHovered ? 0.16 : 0)
        NSColor.labelColor.withAlphaComponent(isEnabled ? strength : strength * 0.4).setFill()
        let side = min(bounds.width, bounds.height)
        NSBezierPath(ovalIn: NSRect(x: bounds.midX - side / 2, y: bounds.midY - side / 2, width: side, height: side)).fill()
        super.draw(dirtyRect)
    }
}

#if MOCK_ENGINE
extension PlayerPanel {
    func tapAll() { tapShuffle(); tapRepeat(); tapRepeat(); tapHeart(); timeline.hover() }
    func deviceTitles() async -> [String] { deviceMenu((try? await api.devices()) ?? []).items.map { "\($0.state == .on ? "✓" : "") \($0.title)" } }
}
#endif
