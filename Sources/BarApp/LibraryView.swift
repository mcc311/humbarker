import AppKit
import BarCore

/// Search, liked songs and playlists, above the capsule. Lives as long as the panel is unfolded.
@MainActor
final class LibraryView: NSView, NSTableViewDataSource, NSTableViewDelegate, NSSearchFieldDelegate {
    private static let height: CGFloat = 358, inset: CGFloat = 16
    private enum Row: Equatable { case header(String, clears: Bool = false), music(Music) }
    private static var titles: [Music.Kind: String] { [.track: L("歌曲"), .album: L("專輯"), .artist: L("藝人"), .playlist: L("歌單")] }

    private let api: WebAPI
    private let play: (Music, MusicSource?) -> Void
    private let openSettings: () -> Void
    private let dismiss: () -> Void
    private let thumbnails = Thumbnails()

    let search = NSSearchField()
    /// Only during a search.
    private let kinds = PillMenu([L("全部")] + Music.Kind.allCases.map { LibraryView.titles[$0]! })
    private let backButton = NSButton()
    private let openedTitle = NSTextField(labelWithString: "")
    private let playButton = NSButton(title: L("播放"), target: nil, action: nil)
    private let openedRow = NSStackView()
    private let table = NSTableView()
    private let scroll = NSScrollView()
    private let message = NSTextField(wrappingLabelWithString: "")
    private let messageButton = NSButton(title: "", target: nil, action: nil)
    private let spinner = NSProgressIndicator()

    /// Stands for the liked songs, first in the list of playlists.
    private static var liked: Music { Music(kind: .playlist, id: "liked", uri: "liked", title: L("喜歡的歌曲"), subtitle: "", cover: nil) }

    private let history = SearchHistory()
    private var rows: [Row] = []
    private var next: Int?
    /// A playlist or album that is open, on top of the search or the playlists.
    private var opened: Music?
    private var task: Task<Void, Never>?
    private var isLoadingMore = false
    private var needsLogin = false
    /// The song in the player, and the colour of its cover.
    var playing = Playing() { didSet { if playing != oldValue { markPlaying() } } }
    struct Playing: Equatable { var uri = "", isPlaying = false, accent: NSColor? }

    init(api: WebAPI, closeButton: NSView, play: @escaping (Music, MusicSource?) -> Void, openSettings: @escaping () -> Void, dismiss: @escaping () -> Void) {
        self.api = api
        self.play = play
        self.openSettings = openSettings
        self.dismiss = dismiss
        super.init(frame: .zero)
        build(closeButton)
        reload()
    }
    required init?(coder: NSCoder) { nil }

    func close() { task?.cancel(); thumbnails.close() }

    private func build(_ closeButton: NSView) {
        search.placeholderAttributedString = NSAttributedString(string: L("搜尋 Spotify…"), attributes: [.font: NSFont.systemFont(ofSize: 15), .foregroundColor: NSColor.secondaryLabelColor])
        search.font = .systemFont(ofSize: 15)
        search.isBezeled = false
        search.isBordered = false
        search.drawsBackground = false
        (search.cell as? NSSearchFieldCell)?.searchButtonCell = nil
        let glass = NSImageView(image: NSImage(systemSymbolName: "magnifyingglass", accessibilityDescription: nil)!.withSymbolConfiguration(.init(pointSize: 14, weight: .medium))!)
        glass.contentTintColor = .secondaryLabelColor
        glass.setContentHuggingPriority(.required, for: .horizontal)
        search.delegate = self
        search.focusRingType = .none
        let top = NSStackView(views: [glass, search, kinds, closeButton])
        top.spacing = 8
        top.edgeInsets = NSEdgeInsets(top: 0, left: Self.inset, bottom: 0, right: 12)
        kinds.setContentHuggingPriority(.required, for: .horizontal)
        kinds.setContentCompressionResistancePriority(.required, for: .horizontal)
        kinds.target = self; kinds.action = #selector(changeKind)

        backButton.image = NSImage(systemSymbolName: "chevron.left", accessibilityDescription: L("返回"))
        backButton.isBordered = false
        backButton.toolTip = L("返回")
        backButton.target = self; backButton.action = #selector(goBack)
        openedTitle.font = .systemFont(ofSize: 13, weight: .semibold)
        openedTitle.lineBreakMode = .byTruncatingTail
        openedTitle.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        openedTitle.setContentHuggingPriority(.init(1), for: .horizontal)
        playButton.bezelStyle = .rounded
        playButton.controlSize = .small
        playButton.target = self; playButton.action = #selector(playOpened)
        openedRow.setViews([backButton, openedTitle, playButton], in: .leading)
        openedRow.edgeInsets = NSEdgeInsets(top: 0, left: Self.inset, bottom: 0, right: Self.inset)

        let column = NSTableColumn()
        column.resizingMask = .autoresizingMask
        table.addTableColumn(column)
        table.headerView = nil
        table.style = .plain
        table.backgroundColor = .clear
        table.selectionHighlightStyle = .none
        table.intercellSpacing = .zero
        table.columnAutoresizingStyle = .uniformColumnAutoresizingStyle
        table.dataSource = self
        table.delegate = self
        table.target = self
        table.action = #selector(clickRow)
        table.refusesFirstResponder = true
        table.setAccessibilityLabel(L("清單"))
        scroll.documentView = table
        scroll.drawsBackground = false
        scroll.hasVerticalScroller = true
        scroll.scrollerStyle = .overlay
        scroll.automaticallyAdjustsContentInsets = false

        message.alignment = .center
        message.isSelectable = false
        message.font = .systemFont(ofSize: 12)
        message.textColor = .secondaryLabelColor
        messageButton.target = self; messageButton.action = #selector(tapMessage)
        spinner.style = .spinning
        spinner.controlSize = .small
        spinner.isDisplayedWhenStopped = false
        let notice = NSStackView(views: [spinner, message, messageButton])
        notice.orientation = .vertical
        notice.spacing = 10

        let line = Divider()
        let stack = NSStackView(views: [top, line, openedRow, scroll])
        stack.orientation = .vertical
        stack.spacing = 6
        stack.setCustomSpacing(0, after: top)
        for view in [stack, notice] as [NSView] { view.translatesAutoresizingMaskIntoConstraints = false; addSubview(view) }
        NSLayoutConstraint.activate([
            stack.leadingAnchor.constraint(equalTo: leadingAnchor), stack.trailingAnchor.constraint(equalTo: trailingAnchor),
            stack.topAnchor.constraint(equalTo: topAnchor), stack.bottomAnchor.constraint(equalTo: bottomAnchor),
            // The whole view keeps its height, so the panel does not jump between lists.
            heightAnchor.constraint(equalToConstant: Self.height),
            notice.centerXAnchor.constraint(equalTo: scroll.centerXAnchor), notice.centerYAnchor.constraint(equalTo: scroll.centerYAnchor),
            notice.widthAnchor.constraint(lessThanOrEqualTo: scroll.widthAnchor, constant: -40),
            top.heightAnchor.constraint(equalToConstant: 54), openedRow.heightAnchor.constraint(equalToConstant: 28),
        ] + ([top, line, openedRow, scroll] as [NSView]).map { $0.widthAnchor.constraint(equalTo: stack.widthAnchor) })
    }

    // MARK: What to show

    private var query: String { search.stringValue.trimmingCharacters(in: .whitespacesAndNewlines) }
    /// nil searches all kinds.
    private var kind: Music.Kind? { kinds.indexOfSelectedItem > 0 ? Music.Kind.allCases[kinds.indexOfSelectedItem - 1] : nil }
    private var source: MusicSource? {
        if opened == Self.liked { return .liked }
        if let opened { return opened.kind == .album ? .album(opened.id) : .playlist(opened.id) }
        return query.isEmpty ? .playlists : nil
    }

    private func reload(after delay: Double = 0) {
        task?.cancel()
        isLoadingMore = false
        next = nil
        if query.isEmpty { kinds.selectItem(at: 0) }
        let source = source, query = query, kind = kind
        kinds.isHidden = opened != nil || query.isEmpty
        openedRow.isHidden = opened == nil
        openedTitle.stringValue = opened?.title ?? ""
        let known = source.flatMap(api.recentPage)
        // While someone types, the last results stay until the new ones are here.
        if let known { show(list(known.items)) } else if source != nil || rows.isEmpty || delay == 0 { show([]) }
        say(nil)
        if rows.isEmpty { spinner.startAnimation(nil) }
        task = Task {
            do {
                if delay > 0 { try await Task.sleep(for: .seconds(delay)) }
                if let source {
                    // Together, so that nothing moves under the pointer a moment later.
                    async let songs: Void? = source == .playlists ? try? api.updateLastSongs() : nil
                    let page = try await api.page(source)
                    _ = await songs
                    guard !Task.isCancelled else { return }
                    next = page.next
                    let new = list(page.items)
                    if new != rows { show(new, keepsPlace: known != nil) }
                    say(rows.isEmpty ? L("這裡還沒有東西") : nil)
                } else if let kind {
                    let page = try await api.search(query, only: kind)
                    guard !Task.isCancelled else { return }
                    next = page.next
                    show(page.items.map(Row.music))
                    selectFirst()
                    say(page.items.isEmpty ? L("找不到「%@」", query) : nil)
                } else {
                    let found = try await api.search(query)
                    guard !Task.isCancelled else { return }
                    show((found.best.map { [.header(L("最佳結果")), .music($0)] } ?? []) + Music.Kind.allCases.flatMap { kind -> [Row] in
                        let some = found.items.filter { $0.kind == kind }
                        return some.isEmpty ? [] : [.header(Self.titles[kind]!)] + some.map(Row.music)
                    })
                    selectFirst()
                    say(rows.isEmpty ? L("找不到「%@」", query) : nil)
                }
            } catch {
                guard !Task.isCancelled else { return }
                if known == nil { show([]); say(error) } else { spinner.stopAnimation(nil) }
            }
        }
    }

    /// With nothing typed: what was searched and played last, then the playlists.
    private func list(_ items: [Music]) -> [Row] {
        guard opened == nil else { return items.map(Row.music) }
        let chosen = history.items, songs = api.lastSongs, lists = ([Self.liked] + items).map(Row.music)
        if chosen.isEmpty, songs.isEmpty { return lists }
        return (chosen.isEmpty ? [] : [.header(L("最近搜尋"), clears: true)] + chosen.map(Row.music))
            + (songs.isEmpty ? [] : [.header(L("最近播放"))] + songs.map(Row.music)) + [.header(L("歌單"))] + lists
    }

    private func loadMore() {
        guard let start = next, !isLoadingMore else { return }
        let source = source, query = query, kind = kind
        isLoadingMore = true
        task = Task {
            defer { if !Task.isCancelled { isLoadingMore = false } }
            let more = if let source { try? await api.page(source, from: start) } else if let kind { try? await api.search(query, only: kind, from: start) } else { MusicPage?.none }
            guard let page = more, !Task.isCancelled else { return }
            next = page.next
            let old = rows.count
            rows += page.items.map(Row.music)
            table.insertRows(at: IndexSet(old..<rows.count))
        }
    }

    private func show(_ new: [Row], keepsPlace: Bool = false) {
        rows = new
        let place = scroll.contentView.bounds.origin
        table.reloadData()
        scroll.contentView.scroll(to: keepsPlace ? place : .zero)
        scroll.reflectScrolledClipView(scroll.contentView)
    }

    private func say(_ text: String?) {
        spinner.stopAnimation(nil)
        message.stringValue = text ?? ""
        message.isHidden = text == nil
        messageButton.isHidden = true
    }

    private func say(_ error: Error) {
        say(error.localizedDescription)
        needsLogin = [.expired, .notConnected].contains(error as? WebAPIError)
        messageButton.title = needsLogin ? L("打開設定") : L("再試一次")
        messageButton.isHidden = error as? WebAPIError == .missing
    }

    // MARK: Actions

    @objc private func clearHistory() { history.clear(); reload(); window?.makeFirstResponder(search) }
    @objc private func changeKind() { reload(); window?.makeFirstResponder(search) }
    @objc private func goBack() { opened = nil; reload(); window?.makeFirstResponder(search) }
    @objc private func playOpened() {
        // Soloist has no address for the liked songs, so they start at the first one.
        if opened == Self.liked { choose(0) } else if let opened { play(opened, nil) }
    }
    @objc private func tapMessage() { needsLogin ? openSettings() : reload() }
    @objc private func clickRow() { choose(table.clickedRow) }

    private func choose(_ row: Int) {
        guard rows.indices.contains(row), case .music(let music) = rows[row] else { return }
        if opened == nil, !query.isEmpty || history.items.contains(music) { history.add(music) }
        switch music.kind {
        case .track: play(music, opened == nil ? nil : source)
        case .artist: play(music, nil)
        case .playlist, .album: opened = music; reload()
        }
    }

    func controlTextDidChange(_ notification: Notification) {
        // Half-typed Zhuyin or Pinyin is not a search yet.
        guard (search.currentEditor() as? NSTextView)?.hasMarkedText() != true else { return }
        opened = nil
        reload(after: query.isEmpty ? 0 : 0.3)
    }

    func control(_ control: NSControl, textView: NSTextView, doCommandBy command: Selector) -> Bool {
        switch command {
        case #selector(moveDown): move(1)
        case #selector(moveUp): move(-1)
        case #selector(insertNewline): choose(table.selectedRow)
        case #selector(cancelOperation):
            if opened != nil { goBack() }
            else if !search.stringValue.isEmpty { search.stringValue = ""; reload() }
            else { dismiss() }
        default: return false
        }
        return true
    }

    private func move(_ step: Int) {
        var row = table.selectedRow + step
        if table.selectedRow < 0 { row = 0 }
        while rows.indices.contains(row) {
            if canSelect(row) {
                table.selectRowIndexes([row], byExtendingSelection: false)
                // Keep the section's title in view above its first row.
                if row == 1, case .header = rows[0] { table.scrollRowToVisible(0) }
                return table.scrollRowToVisible(row)
            }
            row += step
        }
    }
    private func canSelect(_ row: Int) -> Bool { if case .header = rows[row] { false } else { true } }
    private func selectFirst() { table.deselectAll(nil); if !rows.isEmpty { move(1) } }

    // MARK: Table

    func numberOfRows(in tableView: NSTableView) -> Int { rows.count }
    func tableView(_ tableView: NSTableView, heightOfRow row: Int) -> CGFloat {
        switch rows[row] { case .header: 26; case .music: 48 }
    }
    func tableView(_ tableView: NSTableView, shouldSelectRow row: Int) -> Bool { canSelect(row) }
    func tableView(_ tableView: NSTableView, rowViewForRow row: Int) -> NSTableRowView? {
        canSelect(row) ? MusicRow() : NSTableRowView()
    }
    func tableView(_ tableView: NSTableView, viewFor column: NSTableColumn?, row: Int) -> NSView? {
        if row >= rows.count - 8 { DispatchQueue.main.async { [weak self] in self?.loadMore() } }
        switch rows[row] {
        case .header(let title, let clears):
            return header(title, clears)
        case .music(let music):
            let id = NSUserInterfaceItemIdentifier("music")
            let cell = tableView.makeView(withIdentifier: id, owner: nil) as? MusicCell ?? MusicCell()
            cell.identifier = id
            // Spotify lists an album's songs without a picture.
            cell.show(music, cover: music.cover ?? opened?.cover, playing, thumbnails)
            return cell
        }
    }

    private func header(_ title: String, _ clears: Bool) -> NSView {
        let label = NSTextField(labelWithString: title), box = NSView()
        label.font = .systemFont(ofSize: 11, weight: .semibold)
        label.textColor = .secondaryLabelColor
        label.translatesAutoresizingMaskIntoConstraints = false
        box.addSubview(label)
        NSLayoutConstraint.activate([label.leadingAnchor.constraint(equalTo: box.leadingAnchor, constant: 16), label.bottomAnchor.constraint(equalTo: box.bottomAnchor, constant: -4)])
        guard clears else { return box }
        let button = NSButton(title: L("清除"), target: self, action: #selector(clearHistory))
        button.isBordered = false
        button.font = .systemFont(ofSize: 11)
        button.contentTintColor = .secondaryLabelColor
        button.toolTip = L("清除搜尋紀錄")
        button.translatesAutoresizingMaskIntoConstraints = false
        box.addSubview(button)
        NSLayoutConstraint.activate([button.trailingAnchor.constraint(equalTo: box.trailingAnchor, constant: -18), button.firstBaselineAnchor.constraint(equalTo: label.firstBaselineAnchor)])
        return box
    }

    private func markPlaying() {
        table.enumerateAvailableRowViews { _, row in
            guard rows.indices.contains(row), case .music(let music) = rows[row] else { return }
            (table.view(atColumn: 0, row: row, makeIfNecessary: false) as? MusicCell)?.mark(music, playing)
        }
    }
}

private final class MusicRow: NSTableRowView {
    private var isHovered = false { didSet { needsDisplay = true } }
    override var isSelected: Bool { didSet { needsDisplay = true } }
    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        trackingAreas.forEach(removeTrackingArea)
        addTrackingArea(NSTrackingArea(rect: .zero, options: [.mouseEnteredAndExited, .activeAlways, .inVisibleRect], owner: self))
    }
    override func mouseEntered(with event: NSEvent) { isHovered = true }
    override func mouseExited(with event: NSEvent) { isHovered = false }
    override func drawBackground(in dirtyRect: NSRect) {
        guard isSelected || isHovered else { return }
        NSColor.labelColor.withAlphaComponent(isSelected ? 0.1 : 0.05).setFill()
        NSBezierPath(roundedRect: bounds.insetBy(dx: 8, dy: 1), xRadius: 9, yRadius: 9).fill()
    }
}

@MainActor
private final class MusicCell: NSTableCellView {
    private let cover = NSImageView()
    private let title = NSTextField(labelWithString: ""), subtitle = NSTextField(labelWithString: "")
    private let arrow = NSImageView(image: NSImage(systemSymbolName: "chevron.right", accessibilityDescription: nil)!.withSymbolConfiguration(.init(pointSize: 10, weight: .semibold))!)
    private let length = NSTextField(labelWithString: ""), bars = PlayingBars()
    private var load: Task<Void, Never>?

    init() {
        super.init(frame: .zero)
        cover.wantsLayer = true
        cover.layer?.masksToBounds = true
        cover.layer?.cornerCurve = .continuous
        cover.setAccessibilityElement(false)
        cover.contentTintColor = .tertiaryLabelColor
        subtitle.font = .systemFont(ofSize: 11.5)
        length.font = .monospacedSystemFont(ofSize: 10.5, weight: .regular)
        length.textColor = .secondaryLabelColor
        for view in [length, bars] as [NSView] {
            view.setContentHuggingPriority(.required, for: .horizontal)
            view.setContentCompressionResistancePriority(.required, for: .horizontal)
        }
        subtitle.textColor = .secondaryLabelColor
        arrow.contentTintColor = .tertiaryLabelColor
        arrow.setContentHuggingPriority(.required, for: .horizontal)
        for label in [title, subtitle] {
            label.lineBreakMode = .byTruncatingTail
            label.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        }
        let words = NSStackView(views: [title, subtitle])
        words.orientation = .vertical
        words.alignment = .leading
        words.spacing = 1
        words.setHuggingPriority(.init(1), for: .horizontal)
        let row = NSStackView(views: [cover, words, length, bars, arrow])
        row.spacing = 12
        row.translatesAutoresizingMaskIntoConstraints = false
        addSubview(row)
        NSLayoutConstraint.activate([
            row.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 16), row.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -18),
            row.centerYAnchor.constraint(equalTo: centerYAnchor),
            cover.widthAnchor.constraint(equalToConstant: 32), cover.heightAnchor.constraint(equalToConstant: 32),
        ])
    }
    required init?(coder: NSCoder) { nil }

    func show(_ music: Music, cover url: URL?, _ playing: LibraryView.Playing, _ thumbnails: Thumbnails) {
        title.stringValue = music.title
        let detail = music.kind == .artist ? L("藝人#one") : music.subtitle
        subtitle.stringValue = detail
        subtitle.isHidden = detail.isEmpty
        toolTip = detail.isEmpty ? music.title : "\(music.title) — \(detail)"
        arrow.isHidden = music.kind == .track || music.kind == .artist
        cover.layer?.cornerRadius = music.kind == .artist ? 16 : 6
        length.stringValue = music.duration.map { String(format: "%d:%02d", Int($0) / 60, Int($0) % 60) } ?? ""
        mark(music, playing)
        load?.cancel()
        if let url, let image = thumbnails.known(url) { return put(image) }
        cover.imageScaling = .scaleNone
        cover.layer?.backgroundColor = NSColor.gray.withAlphaComponent(0.18).cgColor
        cover.image = NSImage(systemSymbolName: music.uri == "liked" ? "heart.fill" : music.kind == .artist ? "person.fill" : "music.note", accessibilityDescription: nil)
        guard let url else { return }
        load = Task {
            guard let image = await thumbnails.load(url), !Task.isCancelled else { return }
            put(image)
        }
    }

    func mark(_ music: Music, _ playing: LibraryView.Playing) {
        let isCurrent = music.uri == playing.uri
        title.font = .systemFont(ofSize: 13.5, weight: isCurrent ? .semibold : .regular)
        title.textColor = isCurrent ? playing.accent ?? .labelColor : .labelColor
        bars.isHidden = !isCurrent
        bars.isPlaying = playing.isPlaying
        bars.color = playing.accent ?? .labelColor
        length.isHidden = isCurrent || music.duration == nil
    }

    private func put(_ image: NSImage) {
        cover.imageScaling = .scaleProportionallyUpOrDown
        cover.image = image
    }
}

#if MOCK_ENGINE
extension LibraryView {
    func pick(_ kind: Int) { kinds.selectItem(at: kind); changeKind() }
    func type(_ text: String) { search.stringValue = text; controlTextDidChange(Notification(name: NSControl.textDidChangeNotification)) }
    func press(_ command: Selector) { _ = control(search, textView: NSTextView(), doCommandBy: command) }
}
#endif

/// Small covers for the rows. Dropped with the panel.
@MainActor
private final class Thumbnails {
    private let cache = NSCache<NSURL, NSImage>()
    private let session = URLSession(configuration: .ephemeral)
    init() { cache.countLimit = 120 }
    func known(_ url: URL) -> NSImage? { cache.object(forKey: url as NSURL) }
    func load(_ url: URL) async -> NSImage? {
        guard let image = await Artwork.picture(url, pixels: 64, session) else { return nil }
        let new = NSImage(cgImage: image, size: NSSize(width: image.width / 2, height: image.height / 2))
        cache.setObject(new, forKey: url as NSURL)
        return new
    }
    func close() { session.invalidateAndCancel(); cache.removeAllObjects() }
}
