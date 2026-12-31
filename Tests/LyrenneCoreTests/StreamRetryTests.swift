import XCTest
@testable import LyrenneCore

/// Which visitor streams are asked for as, with YouTube stood in for
final class StreamRetryTests: XCTestCase {
    private let burned: [String: Any] = ["error": ["code": 400, "message": "Precondition check failed.", "status": "FAILED_PRECONDITION"]]
    private let ageLimit: [String: Any] = ["playabilityStatus": ["status": "LOGIN_REQUIRED", "reason": "Sign in to confirm your age"]]
    private func plays(_ url: String) -> [String: Any] {
        ["playabilityStatus": ["status": "OK"],
         "streamingData": ["adaptiveFormats": [["mimeType": "audio/mp4", "url": url, "contentLength": "10", "bitrate": 1]]]]
    }

    func testARefusedVisitorIsReplacedAndTheSongPlays() async throws {
        var asked: [String] = []
        let url = try await InnerTube.streamURL(
            visitor: { $0 == nil ? "old" : "new" },
            ask: { client, id in
                asked.append("\(client.name) \(id ?? "-")")
                return id == "old" ? self.burned : self.plays("https://a/\(client.name)")
            },
            served: { _, _ in true })
        XCTAssertEqual(url.absoluteString, "https://a/VISIONOS")
        XCTAssertEqual(asked, ["VISIONOS old", "VISIONOS new"], "no time lost on the other clients")
    }

    func testRefusedStreamsAreAskedForAgainAsSomeoneNew() async throws {
        let url = try await InnerTube.streamURL(
            visitor: { $0 == nil ? "old" : "new" },
            ask: { _, id in self.plays("https://a/\(id ?? "-")") },
            served: { url, _ in url.lastPathComponent == "new" })
        XCTAssertEqual(url.absoluteString, "https://a/new")
    }

    func testAnAgeLimitIsSaidWithoutASecondRound() async {
        var visitors = 0, asked = 0
        do {
            _ = try await InnerTube.streamURL(visitor: { _ in visitors += 1; return "v" },
                                              ask: { _, _ in asked += 1; return self.ageLimit }, served: { _, _ in true })
            XCTFail("nothing to play")
        } catch { XCTAssertTrue(error.localizedDescription.contains("confirm your age"), error.localizedDescription) }
        XCTAssertEqual([visitors, asked], [1, InnerTube.streamClients.count])
    }

    func testRefusedAsAnyoneStopsAfterTwoRounds() async {
        var visitors = 0, asked = 0
        do {
            _ = try await InnerTube.streamURL(visitor: { _ in visitors += 1; return "v\(visitors)" },
                                              ask: { _, _ in asked += 1; return self.burned }, served: { _, _ in true })
            XCTFail("nothing to play")
        } catch {}
        XCTAssertEqual([visitors, asked], [2, 1 + InnerTube.streamClients.count])
    }
}
