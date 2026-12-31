import Foundation

/// The last things chosen from search results, newest first. Kept on this Mac only.
@MainActor
public struct SearchHistory {
    public static let limit = 3
    private static let key = "searchHistory"
    private let defaults: UserDefaults
    public init(_ defaults: UserDefaults = .standard) { self.defaults = defaults }

    public var items: [Music] {
        defaults.data(forKey: Self.key).flatMap { try? JSONDecoder().decode([Music].self, from: $0) } ?? []
    }
    public func add(_ music: Music) {
        let new = [music] + items.filter { $0.uri != music.uri }
        defaults.set(try? JSONEncoder().encode(Array(new.prefix(Self.limit))), forKey: Self.key)
    }
    public func clear() { defaults.removeObject(forKey: Self.key) }
}
