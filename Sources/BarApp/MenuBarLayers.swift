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

    func run(_ way: Way) { ink.add(way.animation("transform.translation.x"), forKey: "run") }
}

/// From one place to another, counted from where the view stands.
struct Way {
    var from: CGFloat = 0, to: CGFloat = 0
    /// Points per second.
    var speed: CGFloat = 120
    var time: Double { max(0.2, Double(abs(from - to) / speed)) }

    @MainActor func animation(_ key: String) -> CABasicAnimation {
        let move = CABasicAnimation(keyPath: key)
        move.fromValue = from
        move.toValue = to
        move.duration = time
        move.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
        move.fillMode = .forwards
        move.isRemovedOnCompletion = to == 0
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

    func fade(in appears: Bool) {
        let fade = CABasicAnimation(keyPath: "opacity")
        fade.fromValue = appears ? 0 : 1
        fade.toValue = appears ? 1 : 0
        fade.duration = appears ? 0.3 : 0.15
        if !appears { fade.fillMode = .forwards; fade.isRemovedOnCompletion = false }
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

    /// Uncovered from the right as the dog comes along, or covered again as it goes.
    func run(_ way: Way) {
        edge.add(way.animation("transform.translation.x"), forKey: "run")
        if way.to == 0 { pass(after: way.time) }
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

/// The menu bar item: a quiet dog on the right, or one that barks on the left of the song's title.
@MainActor
final class MenuBarStage {
    private static let side: CGFloat = 8, gap: CGFloat = 6
    private let item: NSStatusItem
    /// The title beside a barking dog, or nil for the quiet dog: what should be there, and what is.
    private var wanted: String?, shown: String?
    private var isDimmed = false
    private(set) var dog: BarkingDog?
    private(set) var title: ScrollingTitle?
    private var moving: Task<Void, Never>?
    private var moved: (any NSObjectProtocol)?

    init(_ item: NSStatusItem) { self.item = item }

    /// `song` is nil while nothing plays here, and empty when its title should not show.
    func show(song: String?, isDimmed: Bool) {
        wanted = song
        self.isDimmed = isDimmed
        if NSWorkspace.shared.accessibilityDisplayShouldReduceMotion { return standStill() }
        guard let dog else { return begin() }
        // The dog itself answers at once.
        if shown == nil { if moving == nil { dog.rest(isDimmed: isDimmed) } }
        else if song == nil { if dog.isBarking { dog.rest(isDimmed: isDimmed) } }
        else if moving == nil || isPatient { dog.bark() }
        // What is under way looks at `wanted` again when it ends.
        guard moving == nil, wanted != shown else { return }
        if shown == nil { return settle() }
        // Songs and pauses can follow each other quickly, so wait for the last word before anything moves.
        isPatient = true
        then(after: song == nil ? 0.5 : 0.2) { [self] in isPatient = false; settle() }
    }
    private var isPatient = false

    /// Something is wrong, so no dog at all.
    func warn() {
        clear()
        item.length = NSStatusItem.variableLength
        item.button?.title = ""
        item.button?.image = NSImage(systemSymbolName: "exclamationmark.triangle", accessibilityDescription: appName)
    }

    private var quietLength: CGFloat { Dog.quiet.size.width + Self.side * 2 }
    private var right: CGFloat { item.length - Self.side }
    private func space(_ song: String) -> CGFloat { song.isEmpty ? 0 : min(ScrollingTitle.measure(song), ScrollingTitle.width) + Self.gap }
    private func place(_ song: String?) -> CGFloat { right - (song.map { space($0) + Dog.size.width } ?? Dog.quiet.size.width) }

    private func clear() {
        moving?.cancel(); moving = nil; isPatient = false
        moved.map(NotificationCenter.default.removeObserver); moved = nil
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
        item.length = quietLength
        button.addSubview(dog)
        dog.rest(isDimmed: isDimmed)
        put(dog, place(nil))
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

    /// macOS changes the width with the left end in place, and moves the item back to its right end some 60 ms later.
    /// Goes on in that very moment, so that nothing shows up in the wrong place in between.
    private func resize(to length: CGFloat, _ step: @escaping @MainActor () -> Void) {
        let window = item.button?.window, end = window?.frame.maxX ?? 0
        let go = { @MainActor [self] in
            moved.map(NotificationCenter.default.removeObserver); moved = nil
            moving?.cancel(); moving = nil
            step()
        }
        item.length = length
        moved = NotificationCenter.default.addObserver(forName: NSWindow.didMoveNotification, object: window, queue: nil) { _ in
            MainActor.assumeIsolated { if let window, abs(window.frame.maxX - end) < 1 { go() } }
        }
        // In case it never moves.
        then(after: 0.3, go)
    }

    private func settle() {
        guard dog != nil, wanted != shown else { return }
        guard let song = wanted else { return leave() }
        // Room is only given back in a pause: every change of width shows.
        let needed = space(song) + Dog.size.width + Self.side * 2
        needed > item.length ? resize(to: needed) { [self] in sing() } : sing()
    }

    /// The dog runs to its place beside the title, which shows up behind it. For the next song it takes only the steps it needs.
    private func sing() {
        // It may have changed in the meantime.
        guard let dog, let button = item.button, let song = wanted else { return settle() }
        guard space(song) + Dog.size.width + Self.side * 2 <= item.length else { return settle() }
        let old = title, from = place(shown), to = place(song), way = Way(from: from - to)
        old?.fade(in: false)
        title = song.isEmpty ? nil : ScrollingTitle(song)
        if let title {
            button.addSubview(title)
            put(title, right - title.bounds.width)
            if old != nil { title.fade(in: true) }
            title.run(from > to ? way : Way())
        }
        button.image?.accessibilityDescription = song.isEmpty ? appName : "\(appName)，\(song)"
        shown = song
        dog.bark()
        put(dog, to)
        dog.run(way)
        then(after: way.time) { [self] in old?.removeFromSuperview(); settle() }
    }

    /// Already grey, the dog goes back to the right and the title goes with it.
    private func leave() {
        guard let dog else { return }
        let from = place(shown), to = place(nil), way = Way(from: from - to, speed: 190)
        title?.run(Way(to: to - from, speed: 190))
        put(dog, to)
        dog.run(way)
        shown = nil
        item.button?.image?.accessibilityDescription = appName
        then(after: way.time) { [self] in
            title?.removeFromSuperview(); title = nil
            guard wanted == nil else { return settle() }
            dog.isHidden = true
            resize(to: quietLength) { [self] in
                put(dog, place(nil))
                dog.isHidden = false
                settle()
            }
        }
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
