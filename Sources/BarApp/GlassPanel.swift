import AppKit

/// A floating panel under the menu bar icon: Liquid Glass on macOS 26 and later, translucent material before that.
@MainActor
final class GlassPanel: NSPanel {
    private static let radius: CGFloat = 26
    /// Clear space around the glass, where it draws its own shadow. The window's shadow would be square.
    private static let margin: CGFloat = 24
    private let content: NSViewController
    private let surface: NSView
    private var outsideClicks: Any?
    var closed: () -> Void = {}

    init(content: NSViewController) {
        self.content = content
        if #available(macOS 26.0, *) {
            let glass = NSGlassEffectView()
            glass.cornerRadius = Self.radius
            glass.contentView = content.view
            surface = glass
        } else {
            let material = NSVisualEffectView()
            material.material = .popover
            material.state = .active
            material.wantsLayer = true
            material.layer?.cornerRadius = Self.radius
            material.layer?.cornerCurve = .continuous
            material.layer?.masksToBounds = true
            content.view.translatesAutoresizingMaskIntoConstraints = false
            material.addSubview(content.view)
            NSLayoutConstraint.activate([
                content.view.leadingAnchor.constraint(equalTo: material.leadingAnchor), content.view.trailingAnchor.constraint(equalTo: material.trailingAnchor),
                content.view.topAnchor.constraint(equalTo: material.topAnchor), content.view.bottomAnchor.constraint(equalTo: material.bottomAnchor),
            ])
            surface = material
        }
        super.init(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: true)
        isOpaque = false
        backgroundColor = .clear
        hasShadow = false
        // Not higher, or it would cover the candidate window of Chinese input.
        level = .statusBar
        collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .transient]
        isReleasedWhenClosed = false
        let root = NSView()
        root.addSubview(surface)
        surface.translatesAutoresizingMaskIntoConstraints = false
        NSLayoutConstraint.activate([
            surface.leadingAnchor.constraint(equalTo: root.leadingAnchor, constant: Self.margin), surface.trailingAnchor.constraint(equalTo: root.trailingAnchor, constant: -Self.margin),
            surface.topAnchor.constraint(equalTo: root.topAnchor, constant: Self.margin), surface.bottomAnchor.constraint(equalTo: root.bottomAnchor, constant: -Self.margin),
        ])
        contentView = root
        setAccessibilityTitle(appName)
    }

    override var canBecomeKey: Bool { true }
    /// The clear margin may reach under the menu bar.
    override func constrainFrameRect(_ frameRect: NSRect, to screen: NSScreen?) -> NSRect { frameRect }

    func open(under button: NSStatusBarButton) {
        content.viewWillAppear()
        fit()
        if let anchor = button.window?.convertToScreen(button.convert(button.bounds, to: nil)) {
            let area = (button.window?.screen ?? NSScreen.main)?.visibleFrame ?? .zero
            let x = min(max(anchor.midX - frame.width / 2, area.minX + 8 - Self.margin), area.maxX - frame.width - 8 + Self.margin)
            setFrameOrigin(NSPoint(x: x, y: anchor.minY - 6 - frame.height + Self.margin))
        }
        makeKeyAndOrderFront(nil)
        content.viewDidAppear()
        outsideClicks = NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown]) { [weak self] _ in
            MainActor.assumeIsolated {
                // A click in the candidate window of an input method is not a click outside.
                if (self?.firstResponder as? NSTextView)?.hasMarkedText() != true { self?.close() }
            }
        }
    }

    /// Follows the content's height and keeps the top edge where it is.
    func fit() {
        let inner = content.view.fittingSize
        let size = NSSize(width: inner.width + Self.margin * 2, height: inner.height + Self.margin * 2)
        guard size != frame.size else { return }
        let top = frame.maxY
        setContentSize(size)
        setFrameOrigin(NSPoint(x: frame.minX, y: top - size.height))
    }

    func tint(_ color: NSColor?) {
        if #available(macOS 26.0, *) { (surface as? NSGlassEffectView)?.tintColor = color }
    }

    override func resignKey() { super.resignKey(); if attachedSheet == nil, !isTrackingMenu { close() } }
    var isTrackingMenu = false
    override func cancelOperation(_ sender: Any?) { close() }

    override func close() {
        guard let monitor = outsideClicks else { return }
        NSEvent.removeMonitor(monitor)
        outsideClicks = nil
        content.viewDidDisappear()
        super.close()
        closed()
    }
}
