// Writes public/assets/share/<language>.png from tools/share.html, with the words of the finished pages. Run from the site's folder, after npx astro build: swift tools/share.swift
import WebKit

// The dog of the site, as a plain script
let dog = try! String(contentsOfFile: "src/shared/dog.js", encoding: .utf8).replacingOccurrences(of: "export const Dog", with: "window.Dog")

final class Camera: NSObject, WKNavigationDelegate {
    let view = WKWebView(frame: NSRect(x: 0, y: 0, width: 1200, height: 630))
    var left = try! FileManager.default.contentsOfDirectory(atPath: "src/text").filter { $0.hasSuffix(".json") }.map { String($0.dropLast(5)) }.sorted()
    func webView(_ view: WKWebView, didFinish navigation: WKNavigation!) { next() }
    func next() {
        guard let language = left.popLast() else { exit(0) }
        let page = try! String(contentsOfFile: "dist/" + (language == "en" ? "" : language + "/") + "index.html", encoding: .utf8)
        func words(_ start: String, _ end: String) -> String { String(page.components(separatedBy: start)[1].components(separatedBy: end)[0]) }
        let values = [language, words("<h1>", "</h1>"), words("</h1>", "</p>").components(separatedBy: "<p>")[1], words("<span class=\"title\">", "</span>")]
        let list = String(decoding: try! JSONEncoder().encode(values), as: UTF8.self)
        view.evaluateJavaScript(dog + "; fill(...\(list))") { _, error in
            if let error { print(language, error); exit(1) }
            DispatchQueue.main.asyncAfter(deadline: .now() + 1) { self.shoot(language) }
        }
    }
    func shoot(_ language: String) {
        view.takeSnapshot(with: nil) { image, error in
            guard let image else { print(error as Any); exit(1) }
            let pixels = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: 1200, pixelsHigh: 630, bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
            NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: pixels)
            NSGraphicsContext.current?.imageInterpolation = .high
            image.draw(in: NSRect(x: 0, y: 0, width: 1200, height: 630))
            try! pixels.representation(using: .png, properties: [:])!.write(to: URL(filePath: "public/assets/share/\(language).png"))
            self.next()
        }
    }
}
try! FileManager.default.createDirectory(atPath: "public/assets/share", withIntermediateDirectories: true)
let folder = URL(filePath: FileManager.default.currentDirectoryPath), camera = Camera()
NSApplication.shared.setActivationPolicy(.prohibited)
camera.view.navigationDelegate = camera
camera.view.loadFileURL(folder.appending(path: "tools/share.html"), allowingReadAccessTo: folder)
NSApplication.shared.run()
