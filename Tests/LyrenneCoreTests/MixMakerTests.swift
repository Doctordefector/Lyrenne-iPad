import XCTest
@testable import LyrenneCore

private actor Counter {
    var count = 0
    func bump() { count += 1 }
}

/// What a mix is made from on the iPad: liked songs, what was heard here, the account's history
/// and radios, with YouTube stood in for.
final class MixMakerTests: XCTestCase {
    private let now = Date(timeIntervalSince1970: 1_800_000_000)

    private func song(_ id: String) -> Song {
        Song(id: id, title: "Song \(id)", artist: "Artist \(id)", thumbnail: nil, duration: "3:00")
    }

    private var liked: [Song] { (1...30).map { song("l\($0)") } }
    /// Ten songs only ever played elsewhere, the five newest likes, and one also finished here
    private var history: [Song] { (1...10).map { song("h\($0)") } + (1...5).map { song("l\($0)") } + [song("both")] }

    private var heard: HeardLog {
        var log = HeardLog()
        log.record(song("once"), at: now.addingTimeInterval(-40 * 86_400))
        log.record(song("both"), at: now.addingTimeInterval(-30 * 86_400))
        log.record(song("twice"), at: now.addingTimeInterval(-50 * 86_400))
        log.record(song("twice"), at: now.addingTimeInterval(-20 * 86_400))
        return log
    }

    /// Each seed's radio: itself, songs the listener already has, then forty strangers
    private func makeMaker(history: [Song]? = nil, reads: Counter = Counter(), radios: Counter = Counter()) -> MixMaker {
        let history = history ?? self.history
        let likes = liked
        return MixMaker(
            radioFor: { seed in
                await radios.bump()
                return [Song(id: seed, title: "Seed", artist: "Seed", thumbnail: nil, duration: nil),
                        Song(id: "h1", title: "Song h1", artist: "Artist h1", thumbnail: nil, duration: nil),
                        Song(id: "l9", title: "Song l9", artist: "Artist l9", thumbnail: nil, duration: nil)]
                    + (1...40).map { Song(id: "r-\(seed)-\($0)", title: "Radio \(seed) \($0)", artist: "Stranger \(seed) \($0)", thumbnail: nil, duration: nil) }
            },
            remoteHistory: { await reads.bump(); return history },
            likedSongs: { likes })
    }

    private func mix(_ outcome: MixMaker.Outcome, file: StaticString = #filePath, line: UInt = #line) -> Mix {
        if case .ready(let mix) = outcome { return mix }
        XCTFail("no mix: \(outcome)", file: file, line: line)
        return Mix(songs: [], newIds: [])
    }

    func testAMixIsKnownSongsThatRestedAndNewOnesFromRadios() async {
        let radios = Counter()
        let made = mix(await makeMaker(radios: radios).make(.balanced, liked: liked, heard: heard, now: now, seed: 1))
        XCTAssertEqual(made.songs.count, 40)
        XCTAssertEqual(made.newCount, 20)

        // New means never liked, never heard here, and not in the account's history
        let have = Set(liked.map(\.id) + history.map(\.id) + heard.entries.map(\.song.id))
        XCTAssertTrue(made.newIds.isDisjoint(with: have))
        XCTAssertTrue(made.newIds.allSatisfy { $0.hasPrefix("r-") })

        // Known means liked, or played twice: twice here, or once here and once anywhere.
        // Once here ("once") or only elsewhere ("h1"...) is not a favourite.
        let favourites = Set(liked.map(\.id) + ["twice", "both"])
        let knownPart = Set(made.songs.map(\.id)).subtracting(made.newIds)
        XCTAssertTrue(knownPart.isSubset(of: favourites), "\(knownPart.subtracting(favourites))")
        // The newest of the account's history is what the listener is tired of: 26 rested
        // favourites cover the 20 wanted, so none of those six is used
        XCTAssertTrue(knownPart.isDisjoint(with: ["l1", "l2", "l3", "l4", "l5", "both"]))

        let asked = await radios.count
        XCTAssertEqual(asked, MixMaker.seedCount(.balanced), "one radio per seed and no more")
    }

    func testAnotherGivesAnother() async {
        let maker = makeMaker()
        let first = mix(await maker.make(.discover, liked: liked, heard: heard, now: now, seed: 2))
        let second = mix(await maker.make(.discover, liked: liked, heard: heard, now: now, seed: 2))
        XCTAssertEqual(first.newCount, 32)
        XCTAssertTrue(first.newIds.isDisjoint(with: second.newIds), "the last mixes' songs are not suggested again")
    }

    func testTheAccountHistoryIsReadOnceInTenMinutes() async {
        let reads = Counter()
        let maker = makeMaker(reads: reads)
        _ = await maker.make(.familiar, liked: liked, heard: heard, now: now, seed: 3)
        _ = await maker.make(.familiar, liked: liked, heard: heard, now: now.addingTimeInterval(60), seed: 3)
        var count = await reads.count
        XCTAssertEqual(count, 1)
        _ = await maker.make(.familiar, liked: liked, heard: heard, now: now.addingTimeInterval(11 * 60), seed: 3)
        count = await reads.count
        XCTAssertEqual(count, 2)
    }

    func testNothingLikedOrHeardMeansNoMixAndNoRadios() async {
        let radios = Counter()
        let outcome = await makeMaker(history: [song("h1")], radios: radios).make(.balanced, liked: [], heard: HeardLog(), now: now, seed: 4)
        guard case .failed(let why) = outcome else { return XCTFail("a mix from nothing") }
        XCTAssertTrue(why.contains("Like a few songs"))
        let asked = await radios.count
        XCTAssertEqual(asked, 0)
    }

    func testLikedSongsAreFetchedWhenTheLibraryHasNotLoadedThem() async {
        let made = mix(await makeMaker().make(.familiar, liked: nil, heard: HeardLog(), now: now, seed: 5))
        XCTAssertEqual(made.songs.count, 40)
        // Familiar wants 32 known songs and there are 30 likes: new ones make up the rest
        XCTAssertEqual(made.newCount, 10)
        XCTAssertTrue(Set(made.songs.map(\.id)).subtracting(made.newIds).isSubset(of: Set(liked.map(\.id))))
    }

    func testMixNamesAndSeedCounts() {
        XCTAssertNotNil(MixMaker.defaultName(now).range(of: #"^Mix \d{1,2} [A-Z][a-z]{2}$"#, options: .regularExpression))
        XCTAssertTrue(MixBlend.allCases.allSatisfy { (1...MixMaker.maxSeeds).contains(MixMaker.seedCount($0)) })
    }

    func testTheHeardLogCountsKeepsTheNewestFirstAndStaysSmall() throws {
        var log = HeardLog()
        var fromPlaylist = song("a")
        fromPlaylist.setVideoId = "entry"
        log.record(fromPlaylist, at: now)
        log.record(song("b"), at: now.addingTimeInterval(10))
        log.record(song("a"), at: now.addingTimeInterval(20))
        XCTAssertEqual(log.entries.map(\.song.id), ["a", "b"])
        XCTAssertEqual(log.entries[0].count, 2)
        XCTAssertEqual(log.entries[0].last, now.addingTimeInterval(20))
        XCTAssertNil(log.entries[0].song.setVideoId)

        for i in 0..<(HeardLog.limit + 50) { log.record(song("n\(i)"), at: now.addingTimeInterval(Double(100 + i))) }
        XCTAssertEqual(log.entries.count, HeardLog.limit)
        XCTAssertEqual(log.entries.first?.song.id, "n\(HeardLog.limit + 49)")
        XCTAssertFalse(log.entries.contains { $0.song.id == "a" }, "the oldest fall off")

        let file = FileManager.default.temporaryDirectory.appendingPathComponent("heard-\(UUID().uuidString).json")
        defer { try? FileManager.default.removeItem(at: file) }
        XCTAssertTrue(HeardLog.load(from: file).entries.isEmpty, "nothing saved yet")
        log.save(to: file)
        let back = HeardLog.load(from: file)
        XCTAssertEqual(back.entries.map(\.song), log.entries.map(\.song))
        XCTAssertEqual(back.entries.map(\.count), log.entries.map(\.count))
    }
}
