import XCTest
@testable import BarCore

final class LocalizationTests: XCTestCase {
    private let root = URL(filePath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()

    /// Every key in the code, without the test-only scenes.
    private func keys() throws -> Set<String> {
        let files = FileManager.default.enumerator(at: root.appending(path: "Sources"), includingPropertiesForKeys: nil)!.compactMap { $0 as? URL }
        return try files.filter { $0.pathExtension == "swift" && $0.lastPathComponent != "Scenes.swift" }.reduce(into: []) { keys, file in
            for match in try String(contentsOf: file, encoding: .utf8).matches(of: /\bL\("([^"]+)"/) { keys.insert(String(match.1)) }
        }
    }

    private func placeholders(_ text: String) -> [String] { text.matches(of: /%(\d\$)?@|%%|%/).map { String($0.0) }.sorted() }

    func testEveryLanguageIsComplete() throws {
        let keys = try keys()
        XCTAssertGreaterThan(keys.count, 100)
        for (language, _) in Localization.names {
            let folder = root.appending(path: "lang/\(language).lproj")
            let texts = try XCTUnwrap(NSDictionary(contentsOf: folder.appending(path: "Localizable.strings")) as? [String: String], language)
            XCTAssertEqual(keys.subtracting(texts.keys), [], "\(language) lacks these")
            XCTAssertEqual(Set(texts.keys).subtracting(keys), [], "\(language) has these for nothing")
            for (key, text) in texts {
                XCTAssertFalse(text.isEmpty, "\(language): \(key)")
                XCTAssertEqual(placeholders(text), placeholders(key), "\(language): \(key)")
            }
            XCTAssertNotNil(NSDictionary(contentsOf: folder.appending(path: "InfoPlist.strings"))?["NSLocalNetworkUsageDescription"], language)
        }
        XCTAssertEqual(try FileManager.default.contentsOfDirectory(atPath: root.appending(path: "lang").path).filter { $0.hasSuffix(".lproj") }.count, Localization.names.count)
    }
}
