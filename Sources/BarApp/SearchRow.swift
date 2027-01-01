import AppKit
import BarCore

/// The field at the top of the unfolded panel, the same with and without a connection to search.
@MainActor
final class SearchField: NSSearchField {
    init() {
        super.init(frame: .zero)
        placeholderAttributedString = NSAttributedString(string: L("搜尋 Spotify…"), attributes: [.font: NSFont.systemFont(ofSize: 15), .foregroundColor: NSColor.secondaryLabelColor])
        font = .systemFont(ofSize: 15)
        isBezeled = false
        isBordered = false
        drawsBackground = false
        focusRingType = .none
        (cell as? NSSearchFieldCell)?.searchButtonCell = nil
    }
    required init?(coder: NSCoder) { nil }

    func row(with others: [NSView]) -> NSStackView {
        let glass = NSImageView(image: NSImage(systemSymbolName: "magnifyingglass", accessibilityDescription: nil)!.withSymbolConfiguration(.init(pointSize: 14, weight: .medium))!)
        glass.contentTintColor = .secondaryLabelColor
        glass.setContentHuggingPriority(.required, for: .horizontal)
        let row = NSStackView(views: [glass, self] + others)
        row.spacing = 8
        row.edgeInsets = NSEdgeInsets(top: 0, left: 16, bottom: 0, right: 12)
        row.heightAnchor.constraint(equalToConstant: 54).isActive = true
        return row
    }
}

/// Search before it is set up: people can type, and get the way to set it up where the results would be.
@MainActor
final class SearchOffer: NSStackView, NSSearchFieldDelegate {
    let search = SearchField()
    private let prompt = NSStackView()
    private let setUp: () -> Void, hide: () -> Void, dismiss: () -> Void, resized: () -> Void

    init(closeButton: NSView, setUp: @escaping () -> Void, hide: @escaping () -> Void, dismiss: @escaping () -> Void, resized: @escaping () -> Void) {
        self.setUp = setUp; self.hide = hide; self.dismiss = dismiss; self.resized = resized
        super.init(frame: .zero)
        search.delegate = self
        let text = NSTextField(wrappingLabelWithString: L("連結你的 Spotify，就能搜尋和看歌單。"))
        text.font = .systemFont(ofSize: 12.5)
        text.textColor = .secondaryLabelColor
        text.alignment = .center
        text.isSelectable = false
        let button = NSButton(title: L("設定搜尋"), target: self, action: #selector(tapSetUp))
        button.controlSize = .large
        button.bezelColor = .controlAccentColor
        let never = NSButton(title: L("不再顯示"), target: self, action: #selector(tapHide))
        never.isBordered = false
        never.font = .systemFont(ofSize: 11.5)
        never.contentTintColor = .secondaryLabelColor
        prompt.setViews([text, button, never], in: .top)
        prompt.orientation = .vertical
        prompt.spacing = 10
        prompt.edgeInsets = NSEdgeInsets(top: 12, left: 24, bottom: 18, right: 24)
        prompt.isHidden = true
        let row = search.row(with: [closeButton])
        orientation = .vertical
        spacing = 0
        setViews([row, prompt], in: .top)
        text.widthAnchor.constraint(lessThanOrEqualToConstant: 280).isActive = true
        for view in [row, prompt] { view.widthAnchor.constraint(equalTo: widthAnchor).isActive = true }
    }
    required init?(coder: NSCoder) { nil }

    func controlTextDidChange(_ notification: Notification) { update() }

    private func update() {
        let isEmpty = (search.currentEditor()?.string ?? search.stringValue).isEmpty
        guard prompt.isHidden != isEmpty else { return }
        prompt.isHidden = isEmpty
        resized()
    }

    func control(_ control: NSControl, textView: NSTextView, doCommandBy command: Selector) -> Bool {
        switch command {
        case #selector(insertNewline): if !prompt.isHidden { setUp() }
        case #selector(cancelOperation):
            if search.stringValue.isEmpty { dismiss() } else { search.stringValue = ""; update() }
        default: return false
        }
        return true
    }

    @objc private func tapSetUp() { setUp() }
    @objc private func tapHide() { hide() }

    #if MOCK_ENGINE
    func type(_ text: String) { search.stringValue = text; update() }
    #endif
}
