import AppKit

/// The moving dog, laid over the menu bar button. Core Animation plays the pictures, so the app itself does nothing:
/// a new `button.image` for every step took about 15% of a processor core.
@MainActor
final class BarkingDog: NSView {
    private let ink = CALayer(), shape = CALayer()

    init() {
        super.init(frame: NSRect(origin: .zero, size: Dog.blank.size))
        wantsLayer = true
        for part in [ink, shape] { part.frame = bounds; part.contentsScale = 2 }
        ink.mask = shape
        layer?.addSublayer(ink)
        let pictures = Dog.barking.compactMap { ($0.representations.last as? NSBitmapImageRep)?.cgImage }
        shape.contents = pictures.first
        let bark = CAKeyframeAnimation(keyPath: "contents")
        bark.values = pictures
        bark.calculationMode = .discrete
        bark.duration = 0.16 * Double(pictures.count)
        bark.repeatCount = .infinity
        bark.isRemovedOnCompletion = false
        shape.add(bark, forKey: "bark")
        colour()
    }
    required init?(coder: NSCoder) { nil }

    /// Over the place that the button keeps for its picture.
    func follow(_ button: NSStatusBarButton) {
        guard let place = (button.cell as? NSButtonCell)?.imageRect(forBounds: button.bounds), place.width > 0 else { return }
        frame = NSRect(x: place.midX - bounds.width / 2, y: place.midY - bounds.height / 2, width: bounds.width, height: bounds.height)
    }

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
