import AppKit

/// A slim bar for the position and the volume. It grows a little under the pointer.
@MainActor
final class LevelBar: NSView {
    /// 0 to 1. Ignored while the person is dragging.
    var value: Double = 0 { didSet { if value != oldValue { needsDisplay = true } } }
    var color = NSColor.labelColor { didSet { needsDisplay = true } }
    /// Applied while drawing: a colour made with an alpha beforehand would not follow light and dark.
    var strength: CGFloat = 1
    var isEnabled = true { didSet { needsDisplay = true } }
    /// Called while dragging when `isContinuous`, and always on release.
    var changed: (Double) -> Void = { _ in }
    /// Called at every step of a drag.
    var dragged: () -> Void = {}
    var isContinuous = false
    var step = 0.05
    private(set) var isDragging = false
    private var isHovered = false { didSet { needsDisplay = true } }

    init(label: String) {
        super.init(frame: .zero)
        setAccessibilityElement(true)
        setAccessibilityRole(.slider)
        setAccessibilityLabel(label)
        heightAnchor.constraint(equalToConstant: 16).isActive = true
        setContentHuggingPriority(.init(1), for: .horizontal)
        addTrackingArea(NSTrackingArea(rect: .zero, options: [.mouseEnteredAndExited, .activeAlways, .inVisibleRect], owner: self))
    }
    required init?(coder: NSCoder) { nil }

    override func draw(_ dirtyRect: NSRect) {
        let height: CGFloat = isEnabled && (isHovered || isDragging) ? 8 : 5
        let track = NSRect(x: 0, y: (bounds.height - height) / 2, width: bounds.width, height: height)
        NSColor.labelColor.withAlphaComponent(0.16).setFill()
        let shape = NSBezierPath(roundedRect: track, xRadius: height / 2, yRadius: height / 2)
        shape.fill()
        guard value > 0 else { return }
        NSGraphicsContext.saveGraphicsState()
        shape.addClip()
        color.withAlphaComponent(isEnabled ? strength : strength * 0.4).setFill()
        let width = max(height, track.width * min(1, value))
        NSBezierPath(roundedRect: NSRect(x: 0, y: track.minY, width: width, height: height), xRadius: height / 2, yRadius: height / 2).fill()
        NSGraphicsContext.restoreGraphicsState()
    }

    override func mouseEntered(with event: NSEvent) { isHovered = true }
    override func mouseExited(with event: NSEvent) { isHovered = false }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
    override func mouseDown(with event: NSEvent) { if isEnabled { isDragging = true; follow(event) } }
    override func mouseDragged(with event: NSEvent) { if isDragging { follow(event) } }
    override func mouseUp(with event: NSEvent) {
        guard isDragging else { return }
        follow(event)
        isDragging = false
        needsDisplay = true
        changed(value)
    }

    private func follow(_ event: NSEvent) {
        value = min(1, max(0, convert(event.locationInWindow, from: nil).x / max(1, bounds.width)))
        if isContinuous { changed(value) }
        dragged()
    }

    override func accessibilityValue() -> Any? { "\(Int(value * 100))%" }
    override func accessibilityPerformIncrement() -> Bool { nudge(step) }
    override func accessibilityPerformDecrement() -> Bool { nudge(-step) }
    private func nudge(_ amount: Double) -> Bool {
        guard isEnabled else { return false }
        value = min(1, max(0, value + amount))
        changed(value)
        return true
    }
}
