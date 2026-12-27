import XCTest
@testable import LyrenneCore

/// The same rules desktop's LyricsSourceTest and LyricsCacheTest pin
final class LyricsSourceTests: XCTestCase {
    let plain = Lyrics.plain("Hello darkness my old friend\nI've come to talk with you again")
    let timed = Lyrics.parse("[00:01.00]Hello darkness my old friend\n[00:05.00]I've come to talk with you again")
    let words = [LyricLine(time: 1, text: "Hello darkness",
                           words: [LyricWord(time: 1, end: 1.5, text: "Hello", spaceAfter: true, background: false)])]
    let otherSong = Lyrics.parse("[00:01.00]Never gonna give you up\n[00:05.00]Never gonna let you down")

    private func find(_ answers: [LyricsSource: [LyricLine]], _ sources: [LyricsSource] = LyricsSource.allCases) async -> (FoundLyrics?, [LyricsSource]) {
        var asked: [LyricsSource] = []
        let best = await LyricsPick.best(of: sources, onFound: { _ in }) { source in
            asked.append(source)
            return answers[source]
        }
        return (best, asked)
    }

    func testPlainGivesWayToTimed() async {
        let (best, asked) = await find([.lrcLib: plain, .kuGou: timed])
        XCTAssertEqual(best, FoundLyrics(source: .kuGou, lines: timed))
        XCTAssertEqual(asked, [.betterLyrics, .lrcLib, .kuGou])
    }

    func testWordTimingWinsWhateverTheOrder() async {
        let (first, asked) = await find([.betterLyrics: words, .lrcLib: timed])
        XCTAssertEqual(first?.source, .betterLyrics)
        XCTAssertEqual(asked, [.betterLyrics])
        let (last, _) = await find([.betterLyrics: words, .lrcLib: timed], [.lrcLib, .betterLyrics])
        XCTAssertEqual(last?.source, .betterLyrics)
    }

    func testAnotherSongsTimingDoesNotReplaceTheRightWords() async {
        let (best, _) = await find([.lrcLib: plain, .kuGou: otherSong])
        XCTAssertEqual(best?.source, .lrcLib)
    }

    func testScriptsWithoutSpacesAndWithCombiningMarks() {
        func same(_ a: String, _ b: String) -> Bool { LyricsPick.sameWords(Lyrics.plain(a), Lyrics.parse(b)) }
        XCTAssertTrue(same("夜に駆ける 沈むように", "[00:01.00]沈むように\n[00:03.00]夜に駆ける"))
        XCTAssertFalse(same("夜に駆ける", "[00:01.00]月亮代表我的心"))
        XCTAssertTrue(same("तुम ही हो", "[00:01.00]तुम ही हो"))
        XCTAssertFalse(same("तुम ही हो", "[00:01.00]केसरिया तेरा इश्क"))
    }

    func testInstrumentalNotice() {
        XCTAssertTrue(Lyrics.isNotice(Lyrics.parse("[00:00.00]纯音乐，请欣赏")))
        XCTAssertFalse(Lyrics.isNotice(timed))
        XCTAssertFalse(Lyrics.isNotice([]))
    }

    func testSwitches() {
        let off = LyricsSource.kuGou.switched(on: false, in: "")
        XCTAssertEqual(LyricsSource.on(without: off), [.betterLyrics, .lrcLib, .youTube])
        XCTAssertEqual(LyricsSource.on(without: LyricsSource.youTube.switched(on: false, in: off)), [.betterLyrics, .lrcLib])
        XCTAssertEqual(LyricsSource.kuGou.switched(on: true, in: off), "")
    }

    func testCacheKeepsTimedLongerThanPlain() throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: folder) }
        let cache = LyricsCache(folder: folder), now = Date()
        XCTAssertNil(cache.get("timed"))
        cache.put("timed", FoundLyrics(source: .betterLyrics, lines: words))
        cache.put("plain", FoundLyrics(source: .lrcLib, lines: plain))
        XCTAssertEqual(cache.get("timed")?.lines, words)
        XCTAssertNotNil(cache.get("plain", now: now + 6 * LyricsCache.day))
        XCTAssertNil(cache.get("plain", now: now + 8 * LyricsCache.day))
        XCTAssertNotNil(cache.get("timed", now: now + 80 * LyricsCache.day))
        XCTAssertNil(cache.get("timed", now: now + 91 * LyricsCache.day))
        cache.prune(now: now + 91 * LyricsCache.day)
        XCTAssertEqual(try FileManager.default.contentsOfDirectory(atPath: folder.path), [])
    }
}
