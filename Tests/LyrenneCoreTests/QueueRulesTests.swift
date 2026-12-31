import XCTest
@testable import LyrenneCore

final class QueueRulesTests: XCTestCase {
    private var rng = SystemRandomNumberGenerator()

    func testShuffleTakesTheWholeListNotJustWhatFollows() {
        var second: Set<Int> = []
        for _ in 0..<300 {
            let order = QueueRules.shuffled(count: 10, first: 7, using: &rng)
            XCTAssertEqual(order.first, 7, "the playing song stays the playing song")
            XCTAssertEqual(order.sorted(), Array(0..<10), "every song once")
            second.insert(order[1])
        }
        XCTAssertEqual(second, Set(0..<10).subtracting([7]), "any other song can come next, earlier ones too")
    }

    func testShuffleOnTheLastSongStillHasSongsToPlay() {
        XCTAssertEqual(QueueRules.shuffled(count: 4, first: 3, using: &rng).count, 4)
        XCTAssertEqual(QueueRules.shuffled(count: 1, first: 0, using: &rng), [0])
    }

    func testAutoplayPicksStayBehindTheList() {
        for _ in 0..<50 {
            let order = QueueRules.shuffled(count: 8, first: 2, picks: [5, 6, 7], using: &rng)
            XCTAssertEqual(Array(order.suffix(3)), [5, 6, 7])
        }
        XCTAssertEqual(QueueRules.shuffled(count: 4, first: 3, picks: [2, 3], using: &rng).first, 3, "a pick may be playing")
    }

    func testShuffleOffRestoresTheList() {
        let list = ["a", "b", "c", "d"], shuffled = ["c", "a", "d", "b"]
        XCTAssertEqual(QueueRules.unshuffled(shuffled, original: list).map { shuffled[$0] }, list)
    }

    func testShuffleOffKeepsAddedSongsDropsRemovedAndTellsTwinsApart() {
        let now = ["c", "new", "a", "a"] // "b" was removed, "new" queued
        XCTAssertEqual(QueueRules.unshuffled(now, original: ["a", "b", "c", "a"]), [2, 0, 3, 1])
    }
}
