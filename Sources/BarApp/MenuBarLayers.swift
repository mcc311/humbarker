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
    private(set) var isBarking = false
    private static func picture(_ image: NSImage) -> CGImage? { (image.representations.last as? NSBitmapImageRep)?.cgImage }

    init() {
        super.init(size: Dog.size, shapeSize: Dog.size)
        shape.contentsGravity = .left   // the quiet picture is narrower
    }
    required init?(coder: NSCoder) { nil }

    func bark() {
        guard !isBarking else { return }
        isBarking = true
        let bark = CAKeyframeAnimation(keyPath: "contents")
        bark.values = Dog.barking.compactMap(Self.picture)
        bark.calculationMode = .discrete
        bark.duration = 0.16 * Double(Dog.barking.count)
        bark.repeatCount = .infinity
        bark.isRemovedOnCompletion = false
        shape.add(bark, forKey: "bark")
        ink.opacity = 1
    }

    /// Grey, unless it asks for attention.
    func rest(isDimmed: Bool) {
        isBarking = false
        shape.removeAnimation(forKey: "bark")
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        shape.contents = Self.picture(Dog.quiet)
        CATransaction.commit()
        ink.opacity = isDimmed ? 0.4 : 1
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

    func appear(after wait: Double) {
        fade(from: 0, to: 1, for: 0.15, after: wait)
        pass(after: wait)
    }
    func disappear(in seconds: Double) { fade(from: 1, to: 0, for: seconds, after: 0) }
    private func fade(from: Double, to: Double, for seconds: Double, after wait: Double) {
        let fade = CABasicAnimation(keyPath: "opacity")
        fade.fromValue = from
        fade.toValue = to
        fade.duration = seconds
        fade.beginTime = CACurrentMediaTime() + wait
        fade.fillMode = .both
        fade.isRemovedOnCompletion = to == 1
        ink.add(fade, forKey: "fade")
    }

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

/// The menu bar item: a quiet dog, or one that barks on the left of the song's title.
///
/// macOS draws the menu bar in a process of its own. When an item changes its width, macOS slides it from its old left end
/// to the new one, and `NSWindow.frame` tells nothing of that. So the dog always stands at the left end and never moves by itself:
/// the slide carries it. Any movement added here would show up as a second one.
@MainActor
final class MenuBarStage {
    private static let side: CGFloat = 8, gap: CGFloat = 6
    /// How long macOS takes for its slide, seen in a screen recording, and how long a title takes to go.
    private static let slide = 0.4, fade = 0.15
    private let item: NSStatusItem
    /// The title beside a barking dog, or nil for the quiet dog: what should be there, and what is.
    private var wanted: String?, shown: String?
    private var isDimmed = false
    private(set) var dog: BarkingDog?
    private(set) var title: ScrollingTitle?
    private var moving: Task<Void, Never>?

    init(_ item: NSStatusItem) { self.item = item }

    /// `song` is nil while nothing plays here, and empty when its title should not show.
    func show(song: String?, isDimmed: Bool) {
        wanted = song
        self.isDimmed = isDimmed
        if NSWorkspace.shared.accessibilityDisplayShouldReduceMotion { return standStill() }
        guard let dog else { return begin() }
        // The dog itself answers at once. What is under way looks at `wanted` again when it ends.
        if song == nil { dog.rest(isDimmed: isDimmed) } else if shown != nil { dog.bark() }
        if moving == nil { settle() }
    }

    /// Something is wrong, so no dog at all.
    func warn() {
        clear()
        item.length = NSStatusItem.variableLength
        item.button?.title = ""
        item.button?.image = NSImage(systemSymbolName: "exclamationmark.triangle", accessibilityDescription: appName)
    }

    private func length(_ song: String?) -> CGFloat {
        guard let song else { return Dog.quiet.size.width + Self.side * 2 }
        return Dog.size.width + Self.side * 2 + (song.isEmpty ? 0 : min(ScrollingTitle.measure(song), ScrollingTitle.width) + Self.gap)
    }

    private func clear() {
        moving?.cancel(); moving = nil
        dog?.removeFromSuperview(); dog = nil
        title?.removeFromSuperview(); title = nil
        shown = nil
    }

    private func begin() {
        guard let button = item.button else { return }
        let dog = BarkingDog()
        self.dog = dog
        button.title = ""
        button.image = Dog.blank(width: 1, describedAs: appName)
        item.length = length(nil)
        button.addSubview(dog)
        dog.rest(isDimmed: isDimmed)
        put(dog, Self.side)
        settle()
    }

    private func put(_ view: NSView, _ x: CGFloat) {
        view.setFrameOrigin(NSPoint(x: x, y: ((item.button?.bounds.midY ?? 11) - view.bounds.height / 2).rounded()))
    }

    private func then(after seconds: Double, _ step: @escaping @MainActor () -> Void) {
        moving = Task {
            try? await Task.sleep(for: .seconds(seconds))
            guard !Task.isCancelled else { return }
            moving = nil
            step()
        }
    }

    /// The next title replaces the old one at once. In a pause the old one goes first, then the width changes. By then another song or pause may have come, and only the last one counts.
    private func settle() {
        guard dog != nil, wanted != shown else { return }
        guard let title, wanted == nil else { return change() }
        title.disappear(in: Self.fade)
        then(after: Self.fade) { [self] in change() }
    }

    private func change() {
        guard let dog, let button = item.button else { return }
        title?.removeFromSuperview(); title = nil
        let song = wanted ?? "", length = length(wanted), growth = length - item.length
        shown = wanted
        if wanted == nil { dog.rest(isDimmed: isDimmed) } else { dog.bark() }
        button.image?.accessibilityDescription = song.isEmpty ? appName : "\(appName), \(song)"
        if growth != 0 { item.length = length }
        if !song.isEmpty {
            let title = ScrollingTitle(song)
            self.title = title
            button.addSubview(title)
            put(title, Self.side + Dog.size.width + Self.gap)
            // A wider item slides in from the right, over its neighbours, so its title waits until little is left of the way.
            title.appear(after: growth > 0 ? Self.slide * 0.4 : 0)
        }
        // Without a slide the next song can follow right away.
        if growth != 0 { then(after: Self.slide) { [self] in settle() } }
    }

    /// For people who asked macOS for less motion.
    private func standStill() {
        clear()
        guard let button = item.button else { return }
        var short = wanted ?? ""
        if ScrollingTitle.isLong(short) { while !short.isEmpty, ScrollingTitle.isLong(short + "…") { short.removeLast() }; short += "…" }
        let image = wanted == nil ? Dog.quiet : Dog.still, text = short.isEmpty ? "" : " " + short
        // A new picture is costly, so only when it differs.
        if button.image !== image { button.image = image }
        if button.title != text { button.title = text }
        if item.length != NSStatusItem.variableLength { item.length = NSStatusItem.variableLength }
        button.appearsDisabled = wanted == nil && isDimmed
    }
}
