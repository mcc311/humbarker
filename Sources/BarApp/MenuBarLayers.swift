import AppKit

/// Something that moves in the menu bar, laid over the button. Core Animation plays it, so the app itself does nothing:
/// a new `button.image` for every step took about 15% of a processor core.
@MainActor
class MenuBarLayer: NSView {
    /// Filled with the menu bar's colour and cut out by its mask.
    let ink = CALayer(), shape = CALayer()

    init(size: NSSize, shapeSize: NSSize) {
        super.init(frame: NSRect(origin: .zero, size: size))
        wantsLayer = true
        for part in [ink, shape] { part.frame = NSRect(origin: .zero, size: shapeSize); part.contentsScale = 2 }
        ink.mask = shape
        layer?.addSublayer(ink)
        colour()
    }
    required init?(coder: NSCoder) { nil }

    /// The menu bar is light or dark by the wallpaper behind it, and says so here.
    private func colour() {
        let isDark = effectiveAppearance.bestMatch(from: [.aqua, .darkAqua, .vibrantLight, .vibrantDark]).map { [.darkAqua, .vibrantDark].contains($0) } ?? false
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        ink.backgroundColor = isDark ? .white : .black
        CATransaction.commit()
    }
    override func viewDidChangeEffectiveAppearance() { super.viewDidChangeEffectiveAppearance(); colour() }
    override func viewDidMoveToWindow() { super.viewDidMoveToWindow(); colour() }
    /// Clicks belong to the button.
    override func hitTest(_ point: NSPoint) -> NSView? { nil }
}

final class BarkingDog: MenuBarLayer {
    init() {
        super.init(size: Dog.size, shapeSize: Dog.size)
        let pictures = Dog.barking.compactMap { ($0.representations.last as? NSBitmapImageRep)?.cgImage }
        shape.contents = pictures.first
        let bark = CAKeyframeAnimation(keyPath: "contents")
        bark.values = pictures
        bark.calculationMode = .discrete
        bark.duration = 0.16 * Double(pictures.count)
        bark.repeatCount = .infinity
        bark.isRemovedOnCompletion = false
        shape.add(bark, forKey: "bark")
    }
    required init?(coder: NSCoder) { nil }
}

/// A song title that is too long for its place. It passes by once, and again when the pointer comes over it.
final class ScrollingTitle: MenuBarLayer {
    static let width: CGFloat = 180
    private static let fade: CGFloat = 14, pause = 1.5, speed: CGFloat = 32, back = 0.5
    static var font: NSFont { .menuBarFont(ofSize: 0) }
    let title: String
    private let overflow: CGFloat

    static func measure(_ title: String) -> CGFloat { ceil((title as NSString).size(withAttributes: [.font: font]).width) }
    static func isLong(_ title: String) -> Bool { measure(title) > width }

    /// Where the title is along the way: the times in seconds, and how far it has moved to the left.
    static func path(overflow: CGFloat) -> [(time: Double, moved: CGFloat)] {
        let there = pause + Double(overflow / speed)
        return [(0, 0), (pause, 0), (there, overflow), (there + pause, overflow), (there + pause + back, 0)]
    }

    init(_ title: String) {
        self.title = title
        let text = title as NSString, look: [NSAttributedString.Key: Any] = [.font: Self.font, .foregroundColor: NSColor.black]
        let size = NSSize(width: Self.measure(title), height: ceil(text.size(withAttributes: look).height))
        // Far enough for the last letter to come out of the faded edge.
        overflow = size.width - Self.width + Self.fade
        super.init(size: NSSize(width: Self.width, height: size.height), shapeSize: size)
        shape.contents = Dog.render(Int(size.width * 2), Int(size.height * 2), units: size.width) {
            NSGraphicsContext.current = NSGraphicsContext(cgContext: NSGraphicsContext.current!.cgContext, flipped: true)
            text.draw(at: .zero, withAttributes: look)
        }.cgImage
        let edge = CAGradientLayer()
        edge.frame = bounds
        edge.colors = [CGColor.black, CGColor.black, CGColor.clear]
        edge.locations = [0, NSNumber(value: Double(1 - Self.fade / Self.width)), 1]
        edge.startPoint = CGPoint(x: 0, y: 0.5); edge.endPoint = CGPoint(x: 1, y: 0.5)
        layer?.mask = edge
        addTrackingArea(NSTrackingArea(rect: .zero, options: [.mouseEnteredAndExited, .activeAlways, .inVisibleRect], owner: self))
        pass()
    }
    required init?(coder: NSCoder) { nil }

    override func mouseEntered(with event: NSEvent) { if ink.animation(forKey: "pass") == nil { pass() } }

    private func pass() {
        let path = Self.path(overflow: overflow), whole = path.last!.time, move = CAKeyframeAnimation(keyPath: "transform.translation.x")
        move.values = path.map { -$0.moved }
        move.keyTimes = path.map { NSNumber(value: $0.time / whole) }
        move.timingFunctions = [.init(name: .linear), .init(name: .linear), .init(name: .linear), .init(name: .easeInEaseOut)]
        move.duration = whole
        ink.add(move, forKey: "pass")
    }
}
