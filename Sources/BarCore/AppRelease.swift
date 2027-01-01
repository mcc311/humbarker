import Foundation

/// Asks GitHub for the newest version of this app. Installing it is up to the user.
public enum AppRelease {
    public static let page = URL(string: "https://github.com/mcc311/humbarker/releases/latest")!
    static let feed = URL(string: "https://api.github.com/repos/mcc311/humbarker/releases/latest")!

    public struct Failure: LocalizedError { public var errorDescription: String? { L("現在查不到新版，請晚點再試。") } }
    private struct Answer: Decodable { let tag_name: String }

    /// The newest version, if it is newer than this one.
    public static func newer(than current: String, send: WebAPI.Send? = nil) async throws -> String? {
        let (data, response) = try await (send ?? { try await URLSession(configuration: .ephemeral).data(for: $0) })(URLRequest(url: feed, timeoutInterval: 20))
        let status = (response as? HTTPURLResponse)?.statusCode
        if status == 404 { return nil }   // nothing is released yet
        guard status == 200, let tag = try? JSONDecoder().decode(Answer.self, from: data).tag_name else { throw Failure() }
        let version = tag.hasPrefix("v") ? String(tag.dropFirst()) : tag
        guard version.wholeMatch(of: /\d+(\.\d+)*/) != nil else { throw Failure() }
        return version.compare(current, options: .numeric) == .orderedDescending ? version : nil
    }
}
