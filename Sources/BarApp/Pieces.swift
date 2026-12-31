import AppKit

/// A hairline between the parts of the panel.
final class Divider: NSView {
    override var intrinsicContentSize: NSSize { NSSize(width: NSView.noIntrinsicMetric, height: 1) }
    override func draw(_ dirtyRect: NSRect) { NSColor.labelColor.withAlphaComponent(0.1).setFill(); bounds.fill() }
}

/// The position bar. The times beside it show only under the pointer or during a drag.
final class Timeline: NSStackView {
    let bar: LevelBar
    private let elapsed = NSTextField(labelWithString: "0:00"), total = NSTextField(labelWithString: "0:00")
    private var isHovered = false

    init(_ bar: LevelBar) {
        self.bar = bar
        super.init(frame: .zero)
        spacing = 8
        for label in [elapsed, total] {
            label.font = .monospacedDigitSystemFont(ofSize: 10.5, weight: .regular)
            label.textColor = .secondaryLabelColor
            label.setContentHuggingPriority(.required, for: .horizontal)
            label.setContentCompressionResistancePriority(.required, for: .horizontal)
            label.isHidden = true
        }
        setViews([elapsed, bar, total], in: .leading)
        addTrackingArea(NSTrackingArea(rect: .zero, options: [.mouseEnteredAndExited, .activeAlways, .enabledDuringMouseDrag, .inVisibleRect], owner: self))
    }
    required init?(coder: NSCoder) { nil }

    func show(_ now: TimeInterval, of length: TimeInterval) {
        elapsed.stringValue = Self.text(now)
        total.stringValue = Self.text(length)
        let hides = length <= 0 || !(isHovered || bar.isDragging)
        for label in [elapsed, total] where label.isHidden != hides { label.isHidden = hides }
    }
    var changed: () -> Void = {}
    override func mouseEntered(with event: NSEvent) { isHovered = true; changed() }
    override func mouseExited(with event: NSEvent) { isHovered = false; changed() }
    private static func text(_ seconds: TimeInterval) -> String { String(format: "%d:%02d", Int(seconds) / 60, Int(seconds) % 60) }
    #if MOCK_ENGINE
    func hover() { isHovered = true; changed() }
    #endif
}

/// Four still bars beside the song that plays. They shrink to dots while it is paused.
final class PlayingBars: NSView {
    var color = NSColor.labelColor { didSet { needsDisplay = true } }
    var isPlaying = true { didSet { needsDisplay = true } }
    override var intrinsicContentSize: NSSize { NSSize(width: 14, height: 16) }
    override func draw(_ dirtyRect: NSRect) {
        color.setFill()
        for (index, tall) in [7.0, 14, 10, 5].enumerated() {
            let height = isPlaying ? tall : 2.5
            NSBezierPath(roundedRect: NSRect(x: Double(index) * 4, y: bounds.midY - height / 2, width: 2, height: height), xRadius: 1, yRadius: 1).fill()
        }
    }
}

/// A quiet pop-up button. While its menu is open the panel must not close.
final class PillMenu: NSPopUpButton {
    private var isHovered = false { didSet { needsDisplay = true } }
    init(_ titles: [String]) {
        super.init(frame: .zero, pullsDown: false)
        addItems(withTitles: titles)
        isBordered = false
        font = .systemFont(ofSize: 12, weight: .medium)
        refusesFirstResponder = true
        addTrackingArea(NSTrackingArea(rect: .zero, options: [.mouseEnteredAndExited, .activeAlways, .inVisibleRect], owner: self))
    }
    required init?(coder: NSCoder) { nil }
    override var intrinsicContentSize: NSSize { let size = super.intrinsicContentSize; return NSSize(width: size.width + 12, height: 26) }
    override func mouseEntered(with event: NSEvent) { isHovered = true }
    override func mouseExited(with event: NSEvent) { isHovered = false }
    override func willOpenMenu(_ menu: NSMenu, with event: NSEvent) { (window as? GlassPanel)?.isTrackingMenu = true; super.willOpenMenu(menu, with: event) }
    override func didCloseMenu(_ menu: NSMenu, with event: NSEvent?) { super.didCloseMenu(menu, with: event); (window as? GlassPanel)?.isTrackingMenu = false }
    override func draw(_ dirtyRect: NSRect) {
        NSColor.labelColor.withAlphaComponent(isHovered ? 0.13 : 0.08).setFill()
        NSBezierPath(roundedRect: bounds, xRadius: 8, yRadius: 8).fill()
        super.draw(dirtyRect)
    }
}
