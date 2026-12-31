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

    func run(_ way: Way) { ink.add(way.animation("transform.translation.x"), forKey: "run") }
}

/// From the quiet dog's place on the right to the left end, or back. The title shows up behind the dog.
struct Way {
    let distance: CGFloat
    var isLeaving = false
    var time: Double { max(0.25, Double(distance) / (isLeaving ? 190 : 120)) }

    @MainActor func animation(_ key: String) -> CABasicAnimation {
        let move = CABasicAnimation(keyPath: key)
        move.fromValue = isLeaving ? 0 : distance
        move.toValue = isLeaving ? distance : 0
        move.duration = time
        move.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
        // Stays gone until the button has its new width.
        if isLeaving { move.fillMode = .forwards; move.isRemovedOnCompletion = false }
        return move
    }
}

/// A song title. One that is too long passes by once, and again when the pointer comes over it.
final class ScrollingTitle: MenuBarLayer {
    static let width: CGFloat = 120
    private static let fade: CGFloat = 14, pause = 1.5, speed: CGFloat = 32, back = 0.5
    static var font: NSFont { .menuBarFont(ofSize: 0) }
    let title: String
    private let overflow: CGFloat
    private let edge = CAGradientLayer()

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
        let isLong = Self.isLong(title), size = NSSize(width: Self.measure(title), height: ceil(text.size(withAttributes: look).height))
        // Far enough for the last letter to come out of the faded edge.
        overflow = isLong ? size.width - Self.width + Self.fade : 0
        super.init(size: NSSize(width: min(size.width, Self.width), height: size.height), shapeSize: size)
        shape.contents = Dog.render(Int(size.width * 2), Int(size.height * 2), units: size.width) {
            NSGraphicsContext.current = NSGraphicsContext(cgContext: NSGraphicsContext.current!.cgContext, flipped: true)
            text.draw(at: .zero, withAttributes: look)
        }.cgImage
        edge.frame = bounds
        edge.colors = [CGColor.black, CGColor.black, isLong ? CGColor.clear : CGColor.black]
        edge.locations = [0, NSNumber(value: Double(1 - Self.fade / Self.width)), 1]
        edge.startPoint = CGPoint(x: 0, y: 0.5); edge.endPoint = CGPoint(x: 1, y: 0.5)
        layer?.mask = edge
        addTrackingArea(NSTrackingArea(rect: .zero, options: [.mouseEnteredAndExited, .activeAlways, .inVisibleRect], owner: self))
    }
    required init?(coder: NSCoder) { nil }

    override func mouseEntered(with event: NSEvent) { if ink.animation(forKey: "pass") == nil { pass(after: 0) } }

    /// Uncovered from the right as the dog comes along, or covered again as it goes.
    func run(_ way: Way) {
        edge.add(way.animation("transform.translation.x"), forKey: "run")
        if !way.isLeaving { pass(after: way.time) }
    }

    private func pass(after wait: Double) {
        guard overflow > 0 else { return }
        let path = Self.path(overflow: overflow), whole = path.last!.time, move = CAKeyframeAnimation(keyPath: "transform.translation.x")
        move.values = path.map { -$0.moved }
        move.keyTimes = path.map { NSNumber(value: $0.time / whole) }
        move.timingFunctions = [.init(name: .linear), .init(name: .linear), .init(name: .linear), .init(name: .easeInEaseOut)]
        move.duration = whole
        move.beginTime = CACurrentMediaTime() + wait
        ink.add(move, forKey: "pass")
    }
}

/// The menu bar item: a quiet dog, or one that barks beside the song's title.
@MainActor
final class MenuBarStage {
    private static let side: CGFloat = 8, gap: CGFloat = 6
    private let item: NSStatusItem
    /// What should be there. nil is the quiet dog.
    private var wanted: String?
    private(set) var dog: BarkingDog?
    private(set) var title: ScrollingTitle?
    private var leaving: Task<Void, Never>?

    init(_ item: NSStatusItem) { self.item = item }

    /// `song` is nil while nothing plays here, and empty when its title should not show.
    func show(song: String?, isDimmed: Bool) {
        wanted = song
        if NSWorkspace.shared.accessibilityDisplayShouldReduceMotion { return standStill(isDimmed) }
        if let dog {
            guard leaving == nil, song != (title?.title ?? "") else { return }
            // Out to the right first, so that nothing jumps when the width changes.
            let way = Way(distance: distance, isLeaving: true)
            dog.run(way); title?.run(way)
            leaving = Task {
                try? await Task.sleep(for: .seconds(way.time))
                guard !Task.isCancelled else { return }
                clear()
                wanted == nil ? standQuiet(isDimmed: true) : enter()
            }
        } else if song != nil { enter() } else { standQuiet(isDimmed: isDimmed) }
    }

    /// Something is wrong, so no dog at all.
    func warn() {
        clear()
        item.length = NSStatusItem.variableLength
        item.button?.title = ""
        item.button?.appearsDisabled = false
        item.button?.image = NSImage(systemSymbolName: "exclamationmark.triangle", accessibilityDescription: appName)
    }

    private var titleSpace: CGFloat { title.map { $0.bounds.width + Self.gap } ?? 0 }
    /// To where the quiet dog stands, which has no note beside it.
    private var distance: CGFloat { titleSpace + Dog.size.width - Dog.quiet.size.width }

    private func clear() {
        leaving?.cancel(); leaving = nil
        dog?.removeFromSuperview(); dog = nil
        title?.removeFromSuperview(); title = nil
    }

    private func set(_ image: NSImage, _ text: String, isDimmed: Bool) {
        guard let button = item.button else { return }
        // A new picture or width is costly, so only when it differs.
        if button.image !== image { button.image = image }
        if button.title != text { button.title = text }
        if button.appearsDisabled != isDimmed { button.appearsDisabled = isDimmed }
        let length = text.isEmpty ? image.size.width + Self.side * 2 : NSStatusItem.variableLength
        if item.length != length { item.length = length }
    }

    private func standQuiet(isDimmed: Bool) { set(Dog.quiet, "", isDimmed: isDimmed) }

    private func enter() {
        guard let button = item.button, let song = wanted else { return }
        let dog = BarkingDog()
        self.dog = dog
        title = song.isEmpty ? nil : ScrollingTitle(song)
        set(Dog.blank(width: Dog.size.width + titleSpace, describedAs: song.isEmpty ? appName : "\(appName)，\(song)"), "", isDimmed: false)
        let middle = button.bounds.midY
        dog.setFrameOrigin(NSPoint(x: Self.side, y: middle - Dog.size.height / 2))
        title?.setFrameOrigin(NSPoint(x: Self.side + Dog.size.width + Self.gap, y: (middle - title!.bounds.height / 2).rounded()))
        let way = Way(distance: distance)
        for view in [dog, title].compactMap({ $0 as NSView? }) { button.addSubview(view) }
        dog.run(way); title?.run(way)
    }

    /// For people who asked macOS for less motion.
    private func standStill(_ isDimmed: Bool) {
        clear()
        guard let song = wanted else { return standQuiet(isDimmed: isDimmed) }
        var short = song
        if ScrollingTitle.isLong(song) { while !short.isEmpty, ScrollingTitle.isLong(short + "…") { short.removeLast() }; short += "…" }
        set(Dog.still, short.isEmpty ? "" : " " + short, isDimmed: false)
    }
}
