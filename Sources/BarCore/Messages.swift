import Foundation

/// What Soloist sends over its WebSocket. Every field is optional: one event type fills a few.
struct ServerEvent: Decodable {
    let type: String
    var logged_in: Bool?
    var is_active: Bool?
    var volume: Double?
    var status: String?
    var item: Entity?
    var context: Entity?
    var position: Position?
    var message: String?
    var options: Options?

    struct Options: Decodable { var shuffle: Bool?; var `repeat`: String? }

    struct Position: Decodable {
        var position_ms: Double?
        var timestamp_ms: Double?
        var speed: Double?
    }

    final class Entity: Decodable {
        let uri: String?
        let decorations: Decorations?

        struct Decorations: Decodable {
            var identity: Identity?
            var parent: Link?
            var creators: [Link]?
            var playback: Playback?
            var visual_identity: Visual?
        }
        struct Visual: Decodable { var cover: [Cover]? }
        struct Cover: Decodable { var url: String?; var size: String? }
        struct Identity: Decodable { var name: String? }
        struct Link: Decodable { var entity: Entity? }
        struct Playback: Decodable { var duration_ms: Double? }

        var name: String? { decorations?.identity?.name }
        /// About 300 px when Soloist offers it: sharp enough for the panel, and small to download.
        var cover: URL? {
            let covers = decorations?.visual_identity?.cover ?? []
            return (covers.first { $0.size == "default" } ?? covers.first)?.url.flatMap(URL.init(string:))
        }
    }
}

public struct Player: Equatable, Sendable {
    public enum Status: String, Sendable { case idle, playing, paused, buffering }
    public enum Repeat: String, Sendable { case off, context, track }

    public var status = Status.idle
    /// Whether this Mac is the device that Spotify plays on.
    public var isActive = false
    public var volume = 100
    public var shuffles = false
    public var repeats = Repeat.off
    public var uri = ""
    public var title = ""
    public var artist = ""
    public var album = ""
    public var contextURI = ""
    public var cover: URL?
    public var duration: TimeInterval = 0
    public var position: TimeInterval = 0
    public var positionDate = Date.distantPast
    public var speed: Double = 0

    public init() {}

    /// Another device, such as a phone or the web player, has the music.
    public var isPlayingElsewhere: Bool { !isActive && (status == .playing || status == .buffering) }
    public var isPlayingHere: Bool { isActive && (status == .playing || status == .buffering) }

    public func elapsed(at now: Date = Date()) -> TimeInterval {
        let moved = status == .playing ? now.timeIntervalSince(positionDate) * speed : 0
        let value = max(0, position + max(0, moved))
        return duration > 0 ? min(value, duration) : value
    }

    mutating func apply(_ event: ServerEvent) {
        if let value = event.is_active { isActive = value }
        if let value = event.volume { volume = min(100, max(0, Int(value))) }
        if let value = event.status { status = Status(rawValue: value) ?? .idle }
        if let value = event.options?.shuffle { shuffles = value }
        if let value = event.options?.repeat { repeats = Repeat(rawValue: value) ?? .off }
        if let value = event.context { contextURI = value.uri ?? "" }
        if let item = event.item {
            uri = item.uri ?? ""
            title = item.name ?? ""
            artist = (item.decorations?.creators ?? []).compactMap { $0.entity?.name }.joined(separator: ", ")
            album = item.decorations?.parent?.entity?.name ?? ""
            if artist.isEmpty { artist = album }
            cover = item.cover ?? item.decorations?.parent?.entity?.cover
            duration = (item.decorations?.playback?.duration_ms ?? 0) / 1000
        }
        if let value = event.position {
            position = (value.position_ms ?? 0) / 1000
            speed = value.speed ?? 0
            positionDate = value.timestamp_ms.map { Date(timeIntervalSince1970: $0 / 1000) } ?? Date()
        }
    }
}
