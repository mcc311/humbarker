import Foundation
import XCTest
@testable import BarCore

final class AppReleaseTests: XCTestCase {
    private func newest(_ body: String, _ status: Int = 200, than current: String = "0.2.0") async throws -> String? {
        try await AppRelease.newer(than: current) { request in
            XCTAssertEqual(request.url, AppRelease.feed)
            return (Data(body.utf8), HTTPURLResponse(url: request.url!, statusCode: status, httpVersion: nil, headerFields: nil)!)
        }
    }

    func testOnlyANewerVersionIsOffered() async throws {
        for (tag, expected) in [("v0.3.0", "0.3.0"), ("0.10.0", "0.10.0"), ("v0.2.0", nil), ("v0.1.9", nil)] as [(String, String?)] {
            let version = try await newest("{\"tag_name\":\"\(tag)\"}")
            XCTAssertEqual(version, expected, tag)
        }
    }

    func testNothingReleasedYetIsNotAnError() async throws {
        let version = try await newest("{}", 404)
        XCTAssertNil(version)
    }

    func testStrangeAnswersAreErrors() async {
        for (body, status) in [("{}", 200), ("{\"tag_name\":\"<b>9\"}", 200), ("{\"tag_name\":\"v9.0\"}", 403)] {
            do { _ = try await newest(body, status); XCTFail(body) } catch {}
        }
    }
}
