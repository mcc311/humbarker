import AppKit
// What is behind the icons in the DMG: a note that hops from the app to the folder. Points, with y pointing down.
let appName = ""
let size = NSSize(width: 640, height: 400)
func text(_ words: String, _ font: NSFont, _ y: CGFloat, _ color: NSColor) {
    let line = NSAttributedString(string: words, attributes: [.font: font, .foregroundColor: color])
    line.draw(at: NSPoint(x: (size.width - line.size().width) / 2, y: y))
}
@MainActor func note(_ x: CGFloat, _ y: CGFloat, _ scale: CGFloat, _ turn: CGFloat) {
    NSGraphicsContext.saveGraphicsState()
    let move = NSAffineTransform()
    move.translateX(by: x, yBy: y); move.rotate(byDegrees: turn); move.scale(by: scale); move.translateX(by: -766, yBy: -150); move.concat()
    let (head, stem) = Dog.note(); head.fill(); Dog.stroke(stem, 34)
    NSGraphicsContext.restoreGraphicsState()
}
@MainActor func draw() {
    let ink = Dog.rgb(0x111114)
    Dog.rgb(0xFFF3B8).setFill(); NSRect(origin: .zero, size: size).fill()
    Dog.rgb(0xFFE03A).setFill(); NSBezierPath(ovalIn: NSRect(x: -120, y: 318, width: 880, height: 300)).fill()
    text("把小汪拖進「應用程式」", NSFont(name: "PingFangTC-Semibold", size: 24)!, 34, ink)
    text("Drag HumBarker into Applications", .systemFont(ofSize: 14, weight: .medium), 70, ink.withAlphaComponent(0.6))
    // Two hops, then the arrow's head.
    ink.set()
    let hops = NSBezierPath()
    hops.move(to: NSPoint(x: 246, y: 232))
    hops.curve(to: NSPoint(x: 318, y: 232), controlPoint1: NSPoint(x: 262, y: 176), controlPoint2: NSPoint(x: 302, y: 176))
    hops.curve(to: NSPoint(x: 392, y: 230), controlPoint1: NSPoint(x: 334, y: 176), controlPoint2: NSPoint(x: 376, y: 176))
    hops.setLineDash([1, 10], count: 2, phase: 0)
    Dog.stroke(hops, 5)
    let head = NSBezierPath(); head.move(to: NSPoint(x: 376, y: 220)); head.line(to: NSPoint(x: 393, y: 233)); head.line(to: NSPoint(x: 399, y: 212))
    Dog.stroke(head, 5)
    note(284, 160, 0.16, -10); note(356, 152, 0.2, 10)
}
for scale in [1, 2] {
    let picture = Dog.render(640 * scale, 400 * scale, units: 640) {
        NSGraphicsContext.current = NSGraphicsContext(cgContext: NSGraphicsContext.current!.cgContext, flipped: true)
        draw()
    }
    picture.size = size
    try picture.representation(using: .png, properties: [:])!.write(to: URL(filePath: CommandLine.arguments[1]).appending(path: scale == 2 ? "back@2x.png" : "back.png"))
}
