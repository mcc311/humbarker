import AppKit
import ImageIO

/// Album covers, decoded at the size they are shown and never kept on disk.
struct Artwork: @unchecked Sendable {
    let image: NSImage
    /// The cover's strongest colour, readable on the current background. nil for grey covers.
    let accent: NSColor?

    static func load(_ url: URL, pixels: Int) async -> Artwork? {
        let session = URLSession(configuration: .ephemeral)
        defer { session.finishTasksAndInvalidate() }
        guard let image = await picture(url, pixels: pixels, session) else { return nil }
        return Artwork(image: NSImage(cgImage: image, size: NSSize(width: image.width / 2, height: image.height / 2)), accent: accent(of: image))
    }

    static func picture(_ url: URL, pixels: Int, _ session: URLSession) async -> CGImage? {
        #if MOCK_ENGINE
        let allowed = url.isFileURL
        #else
        let allowed = url.scheme == "https" && ["scdn.co", "spotifycdn.com"].contains { url.host() == $0 || url.host()?.hasSuffix("." + $0) == true }
        #endif
        guard allowed else { return nil }
        guard let (data, _) = try? await session.data(from: url),
              let source = CGImageSourceCreateWithData(data as CFData, [kCGImageSourceShouldCache: false] as CFDictionary)
        else { return nil }
        return CGImageSourceCreateThumbnailAtIndex(source, 0, [
                  kCGImageSourceCreateThumbnailFromImageAlways: true, kCGImageSourceThumbnailMaxPixelSize: pixels,
                  kCGImageSourceShouldCacheImmediately: true,
              ] as CFDictionary)
    }

    /// Shrinks the cover to 12 × 12, groups the vivid pixels by hue, and takes the strongest group.
    private static func accent(of image: CGImage) -> NSColor? {
        let side = 12
        var pixels = [UInt8](repeating: 0, count: side * side * 4)
        guard let context = CGContext(data: &pixels, width: side, height: side, bitsPerComponent: 8, bytesPerRow: side * 4,
                                      space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
        else { return nil }
        context.interpolationQuality = .medium
        context.draw(image, in: CGRect(x: 0, y: 0, width: side, height: side))
        var weights = [CGFloat](repeating: 0, count: 12), hues = weights, saturations = weights
        for index in stride(from: 0, to: pixels.count, by: 4) {
            let color = NSColor(srgbRed: CGFloat(pixels[index]) / 255, green: CGFloat(pixels[index + 1]) / 255, blue: CGFloat(pixels[index + 2]) / 255, alpha: 1)
            let hue = color.hueComponent, saturation = color.saturationComponent, brightness = color.brightnessComponent
            guard saturation > 0.2, brightness > 0.15 else { continue }
            let group = min(11, Int(hue * 12)), weight = saturation * brightness
            weights[group] += weight; hues[group] += hue * weight; saturations[group] += saturation * weight
        }
        guard let best = weights.indices.max(by: { weights[$0] < weights[$1] }), weights[best] > 2 else { return nil }
        let hue = hues[best] / weights[best], saturation = saturations[best] / weights[best]
        return NSColor(name: nil) { appearance in
            appearance.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua
                ? NSColor(hue: hue, saturation: min(0.6, saturation), brightness: 1, alpha: 1)
                : NSColor(hue: hue, saturation: min(1, max(0.7, saturation)), brightness: 0.62, alpha: 1)
        }
    }
}
