import XCTest
@testable import LyrenneCore

/// The account's history page (browse FEmusic_history), in the shape desktop's HistoryPage.kt reads.
final class HistoryTests: XCTestCase {
    private func run(_ text: String, browse id: String? = nil, page: String? = nil, watch: String? = nil) -> [String: Any] {
        var out: [String: Any] = ["text": text]
        if let id {
            var endpoint: [String: Any] = ["browseId": id]
            if let page { endpoint["browseEndpointContextSupportedConfigs"] = ["browseEndpointContextMusicConfig": ["pageType": page]] }
            out["navigationEndpoint"] = ["browseEndpoint": endpoint]
        }
        if let watch { out["navigationEndpoint"] = ["watchEndpoint": ["videoId": watch]] }
        return out
    }

    private func column(_ runs: [[String: Any]]) -> [String: Any] {
        ["musicResponsiveListItemFlexColumnRenderer": ["text": ["runs": runs]]]
    }

    private func row(_ id: String?, title: [String: Any], byline: [[String: Any]], length: String? = "3:45") -> [String: Any] {
        var r: [String: Any] = [
            "flexColumns": [column([title]), column(byline)],
            "thumbnail": ["musicThumbnailRenderer": ["thumbnail": ["thumbnails": [["url": "https://lh3.googleusercontent.com/x=w60-h60-l90-rj"]]]]],
        ]
        if let id { r["playlistItemData"] = ["videoId": id] }
        if let length { r["fixedColumns"] = [["musicResponsiveListItemFixedColumnRenderer": ["text": ["runs": [["text": length]]]]]] }
        return ["musicResponsiveListItemRenderer": r]
    }

    private func page(_ sections: [[[String: Any]]]) -> [String: Any] {
        let shelves: [[String: Any]] = sections.enumerated().map { i, rows in
            let shelf: [String: Any] = ["title": ["runs": [["text": i == 0 ? "Today" : "Yesterday"]]], "contents": rows]
            return ["musicShelfRenderer": shelf]
        }
        let list: [String: Any] = ["sectionListRenderer": ["contents": shelves]]
        let tab: [String: Any] = ["tabRenderer": ["content": list]]
        return ["contents": ["singleColumnBrowseResultsRenderer": ["tabs": [tab]]]]
    }

    func testSongRowsComeOutNewestFirstAcrossSections() {
        let artist = run("Daft Punk", browse: "UCartist", page: "MUSIC_PAGE_TYPE_ARTIST")
        let album = run("Random Access Memories", browse: "MPREb_album", page: "MUSIC_PAGE_TYPE_ALBUM")
        let json = page([
            [row("today1", title: run("Get Lucky"), byline: [artist, run(" • "), album]),
             row("today2", title: run("A video"), byline: [run("Somebody"), run(" • "), run("1.2M views")], length: nil)],
            [row("yesterday1", title: run("Older"), byline: [run("A"), run(" & "), run("B")])],
        ])
        let songs = InnerTube.historySongs(in: json)
        XCTAssertEqual(songs.map(\.id), ["today1", "today2", "yesterday1"])
        XCTAssertEqual(songs[0].title, "Get Lucky")
        XCTAssertEqual(songs[0].artist, "Daft Punk")
        XCTAssertEqual(songs[0].duration, "3:45")
        XCTAssertEqual(songs[0].artistId, "UCartist")
        XCTAssertEqual(songs[0].albumId, "MPREb_album")
        XCTAssertNotNil(songs[0].thumbnail)
        XCTAssertEqual(songs[1].artist, "Somebody")
        XCTAssertNil(songs[1].duration)
        XCTAssertEqual(songs[2].artist, "A & B")
    }

    func testEpisodesAreLeftOutAndARowWithoutPlaylistDataStillCounts() {
        let show = run("A podcast", browse: "MPSPshow", page: "MUSIC_PAGE_TYPE_PODCAST_SHOW_DETAIL_PAGE")
        let json = page([[
            row("episode1", title: run("An episode"), byline: [run("Nov 2"), run(" • "), show]),
            row("episode2", title: run("Another"), byline: [run("Episode"), run(" • "), run("A podcast")]),
            row(nil, title: run("Named on its title", watch: "fromTitle"), byline: [run("Someone")]),
            row(nil, title: run("No video at all"), byline: [run("Nobody")]),
        ]])
        let songs = InnerTube.historySongs(in: json)
        XCTAssertEqual(songs.map(\.id), ["fromTitle"])
        XCTAssertEqual(songs[0].title, "Named on its title")
        XCTAssertEqual(songs[0].artist, "Someone")
    }

    func testAnAnswerThatIsNotAHistoryPageIsEmpty() {
        XCTAssertTrue(InnerTube.historySongs(in: [:]).isEmpty)
        XCTAssertTrue(InnerTube.historySongs(in: ["error": ["code": 401]]).isEmpty)
    }
}
