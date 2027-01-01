import AppKit

/// The dog that barks a note, drawn in code. Coordinates are 880 x 640 with y pointing down.
@MainActor
enum Dog {
    private static func P(_ x: CGFloat, _ y: CGFloat) -> NSPoint { NSPoint(x: x, y: y) }
    static func line(_ a: NSPoint, _ b: NSPoint) -> NSBezierPath { let p = NSBezierPath(); p.move(to: a); p.line(to: b); return p }
    static func stroke(_ p: NSBezierPath, _ w: CGFloat) { p.lineWidth = w; p.lineCapStyle = .round; p.lineJoinStyle = .round; p.stroke() }
    static func torso(mouth: CGFloat = 1) -> NSBezierPath {
        func jaw(_ shut: NSPoint, _ open: NSPoint) -> NSPoint { P(shut.x + (open.x - shut.x) * mouth, shut.y + (open.y - shut.y) * mouth) }
        let p = NSBezierPath()
        p.move(to: P(262,300))
        p.curve(to: P(104,372), controlPoint1: P(180,300), controlPoint2: P(110,300))
        p.curve(to: P(190,474), controlPoint1: P(98,440), controlPoint2: P(130,474))
        p.line(to: P(340,474))
        p.curve(to: jaw(P(424,290), P(424,322)), controlPoint1: P(410,474), controlPoint2: P(430,400))
        p.line(to: jaw(P(524,266), P(524,322)))
        p.curve(to: jaw(P(588,168), P(540,256)), controlPoint1: jaw(P(570,262), P(566,322)), controlPoint2: jaw(P(600,210), P(576,272)))
        p.line(to: P(466,216))
        p.line(to: P(584,152))
        p.curve(to: P(556,86), controlPoint1: P(620,128), controlPoint2: P(598,76))
        p.line(to: P(464,110))
        p.curve(to: P(352,62), controlPoint1: P(440,76), controlPoint2: P(400,62))
        p.curve(to: P(262,300), controlPoint1: P(220,62), controlPoint2: P(190,220))
        p.close(); return p
    }
    static func ear() -> NSBezierPath { let p = NSBezierPath(); p.move(to: P(330,92)); p.curve(to: P(226,262), controlPoint1: P(250,92), controlPoint2: P(212,180)); p.curve(to: P(300,262), controlPoint1: P(236,306), controlPoint2: P(278,306)); p.curve(to: P(358,130), controlPoint1: P(326,220), controlPoint2: P(356,186)); p.curve(to: P(330,92), controlPoint1: P(360,104), controlPoint2: P(350,92)); p.close(); return p }
    static let legs: [NSBezierPath] = [line(P(172,470), P(138,588)), line(P(366,466), P(372,588))]
    static func barks() -> [NSBezierPath] { [line(P(650,66), P(684,30)), line(P(626,304), P(672,336))] }
    static func note() -> (NSBezierPath, NSBezierPath) {
        let h = NSBezierPath(ovalIn: NSRect(x: -54, y: -42, width: 108, height: 84)); var r = AffineTransform(translationByX: 740, byY: 226); r.rotate(byDegrees: -20); h.transform(using: r)
        let s = NSBezierPath(); s.move(to: P(774,210)); s.line(to: P(774,52)); s.curve(to: P(836,146), controlPoint1: P(788,92), controlPoint2: P(842,96)); return (h, s)
    }

    // MARK: Menu bar

    /// One moment of the dog. Lengths are in drawing units.
    struct Pose {
        var crouch: CGFloat = 0
        /// 0 is closed and 1 is a full bark.
        var mouth: CGFloat = 0
        var noteSize: CGFloat = 0
        var noteShift: CGFloat = 0
        var barks = false
    }

    /// Quiet, with nothing to its right.
    static let quiet = image(Pose(), width: 19)

    /// Ducks, jumps up with a bark, and the note sways away. Played in a circle.
    static let barking: [NSImage] = [
        Pose(crouch: 20, mouth: 0.1, noteSize: 0.95, noteShift: -16),
        Pose(crouch: 52, mouth: 0, noteSize: 0.85, noteShift: 10),
        Pose(crouch: 64, mouth: 0.25, noteSize: 0.85, noteShift: -6),
        Pose(crouch: 0, mouth: 1, noteSize: 1.15, noteShift: 14, barks: true),
        Pose(crouch: -8, mouth: 1, noteSize: 1.3, noteShift: 28, barks: true),
        Pose(crouch: 0, mouth: 0.7, noteSize: 1.35, noteShift: -18),
        Pose(crouch: 6, mouth: 0.4, noteSize: 1.2, noteShift: 16),
        Pose(crouch: 10, mouth: 0.2, noteSize: 1.05, noteShift: -18),
    ].map { image($0, width: size.width) }

    /// For people who asked macOS for less motion.
    static var still: NSImage { barking[4] }

    static let size = NSSize(width: 28, height: 18)

    /// Keeps a place in the button for what moves over it.
    static func blank(width: CGFloat, describedAs text: String) -> NSImage {
        let image = NSImage(size: NSSize(width: width, height: size.height), flipped: false) { _ in true }
        image.isTemplate = true
        image.accessibilityDescription = text
        return image
    }

    /// Black on clear, so that macOS can colour it.
    private static func image(_ pose: Pose, width: CGFloat) -> NSImage {
        let size = NSSize(width: width, height: 18), image = NSImage(size: size)
        for scale in [1, 2] {
            let picture = render(Int(width) * scale, 18 * scale, units: width * 35.2) { glyph(pose) }
            picture.size = size
            image.addRepresentation(picture)
        }
        image.isTemplate = true
        image.accessibilityDescription = appName
        return image
    }

    static func glyph(_ pose: Pose) {
        let context = NSGraphicsContext.current!, move = NSAffineTransform()
        move.translateX(by: 14, yBy: 6); move.scale(by: 0.97); move.concat()
        NSColor.black.set()
        // The feet stay where they are, and the knees go out when it ducks.
        let down = pose.crouch, knee = max(0, down) * 0.7
        for (top, foot, out) in [(P(172, 470 + down), P(138, 588), -knee), (P(366, 466 + down), P(372, 588), knee)] {
            let leg = NSBezierPath()
            leg.move(to: top); leg.line(to: P((top.x + foot.x) / 2 + out, (top.y + foot.y) / 2)); leg.line(to: foot)
            stroke(leg, 46)
        }
        NSGraphicsContext.saveGraphicsState()
        let lower = NSAffineTransform(); lower.translateX(by: 0, yBy: down); lower.concat()
        let tail = NSBezierPath()
        tail.move(to: P(112, 352)); tail.curve(to: P(84, 196), controlPoint1: P(16, 330), controlPoint2: P(4, 214))
        let body = torso(mouth: pose.mouth)
        stroke(tail, 46); stroke(body, 76)
        // The outline keeps its outer half only.
        context.compositingOperation = .clear; body.fill(); context.compositingOperation = .sourceOver
        NSColor.black.set()
        if pose.mouth < 0.35 { stroke(line(P(484, 212), P(580, 176)), 26) }
        stroke(ear(), 40); ear().fill()
        NSBezierPath(ovalIn: NSRect(x: 548, y: 62, width: 74, height: 66)).fill()
        NSBezierPath(ovalIn: NSRect(x: 412, y: 160, width: 48, height: 48)).fill()
        stroke(line(P(404, 116), P(456, 138)), 24)
        NSGraphicsContext.restoreGraphicsState()
        if pose.barks { barks().forEach { stroke($0, 42) } }
        guard pose.noteSize > 0 else { return }
        let grow = NSAffineTransform()
        grow.translateX(by: 812 + pose.noteShift, yBy: 185); grow.scale(by: pose.noteSize); grow.translateX(by: -766, yBy: -160); grow.concat()
        let n = note(); n.0.fill(); stroke(n.0, 10); stroke(n.1, 50)
    }

    static func render(_ width: Int, _ height: Int, units: CGFloat, _ draw: @MainActor () -> Void) -> NSBitmapImageRep {
        let picture = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: width, pixelsHigh: height, bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: picture)
        let flip = NSAffineTransform(), scale = CGFloat(width) / units
        flip.translateX(by: 0, yBy: CGFloat(height)); flip.scaleX(by: scale, yBy: -scale); flip.concat()
        draw()
        NSGraphicsContext.restoreGraphicsState()
        return picture
    }

    #if ICON_TOOL
    static func rgb(_ h: Int) -> NSColor { NSColor(srgbRed: CGFloat(h>>16&255)/255, green: CGFloat(h>>8&255)/255, blue: CGFloat(h&255)/255, alpha: 1) }
    static func tail() -> NSBezierPath { let p = NSBezierPath(); p.move(to: P(118,346)); p.curve(to: P(52,214), controlPoint1: P(70,320), controlPoint2: P(48,270)); return p }
    static func icon() {
        let tile = NSBezierPath(roundedRect: NSRect(x: 100, y: 100, width: 824, height: 824), xRadius: 186, yRadius: 186)
        NSGraphicsContext.saveGraphicsState()
        // A shadow does not follow the scale of the drawing, so it gets its own.
        let scale = NSGraphicsContext.current!.cgContext.ctm.a
        let sh = NSShadow(); sh.shadowColor = .black.withAlphaComponent(0.28); sh.shadowBlurRadius = 24 * scale; sh.shadowOffset = NSSize(width: 0, height: -10 * scale); sh.set(); rgb(0xFFE03A).setFill(); tile.fill()
        NSGraphicsContext.restoreGraphicsState(); NSGraphicsContext.saveGraphicsState(); tile.addClip()
        let t = NSAffineTransform(); t.translateX(by: 140, yBy: 232); t.scale(by: 0.85); t.concat()
        let ink = rgb(0x111114), fur = NSColor.white
        // Every outline first and every filling after it, so the parts join without a line between them.
        ink.set(); legs.forEach { stroke($0, 94) }; stroke(tail(), 82); stroke(torso(), 52)
        fur.set(); legs.forEach { stroke($0, 42) }; stroke(tail(), 30); torso().fill()
        ink.set(); stroke(ear(), 50); ear().fill()
        ink.set(); NSBezierPath(ovalIn: NSRect(x: 548, y: 66, width: 70, height: 60)).fill()
        NSBezierPath(ovalIn: NSRect(x: 418, y: 154, width: 42, height: 42)).fill()
        stroke(line(P(410,120), P(452,136)), 17)
        barks().forEach { stroke($0, 36) }; let n = note(); n.0.fill(); stroke(n.1, 34)
        NSGraphicsContext.restoreGraphicsState()
    }
    #endif
}
