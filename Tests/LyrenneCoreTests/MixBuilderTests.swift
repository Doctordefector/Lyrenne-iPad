import XCTest
@testable import LyrenneCore

/// The rules of a mix, the same ones desktop's MixBuilderTest pins.
final class MixBuilderTests: XCTestCase {
    private let now = Date(timeIntervalSince1970: 1_800_000_000)
    private let day: TimeInterval = 86_400

    private func song(_ id: String, artist: String? = nil, title: String? = nil) -> Song {
        Song(id: id, title: title ?? "Song \(id)", artist: artist ?? "Artist \(id)", thumbnail: nil, duration: nil)
    }

    private func known(_ id: String, liked: Bool = true, plays: Int = 3, daysAgo: Int? = 40, artist: String? = nil, title: String? = nil) -> KnownSong {
        KnownSong(song: song(id, artist: artist, title: title), liked: liked, playCount: plays,
                  lastPlayed: daysAgo.map { now.addingTimeInterval(-Double($0) * day) })
    }

    private func input(_ known: [KnownSong], _ radios: [[Song]], blend: MixBlend = .balanced, size: Int = 20,
                       heardLately: Set<String> = [], recent: Set<String> = []) -> MixInput {
        MixInput(known: known, heardLately: heardLately, knownIds: Set(known.map(\.song.id)), radios: radios,
                 recentMixIds: recent, blend: blend, size: size, now: now)
    }

    private func build(_ input: MixInput, seed: UInt64) -> Mix {
        var rng = SeededRandom(seed: seed)
        return MixBuilder.build(input, using: &rng)
    }

    private var library: [KnownSong] { (1...60).map { known("k\($0)") } }
    private var radios: [[Song]] { [(1...50).map { song("a\($0)") }, (1...50).map { song("b\($0)") }] }

    func testABlendSetsHowMuchOfTheMixIsNew() {
        for blend in MixBlend.allCases {
            let mix = build(input(library, radios, blend: blend), seed: 1)
            XCTAssertEqual(mix.songs.count, 20)
            XCTAssertEqual(mix.newCount, Int((20 * blend.newShare).rounded()))
            XCTAssertEqual(mix.songs.filter { mix.newIds.contains($0.id) }.count, mix.newCount)
        }
        // The real size: 8, 20 and 32 of 40
        XCTAssertEqual(MixBlend.allCases.map { build(input(library, radios, blend: $0, size: 40), seed: 1).newCount }, [8, 20, 32])
    }

    func testNewSongsAreNeverOnesAlreadyHeardSavedOrJustMixed() {
        let radio = [[song("k1"), song("k2"), song("used"), song("n1"), song("n2")]]
        let mix = build(input(library, radio, blend: .discover, size: 10, recent: ["used"]), seed: 2)
        XCTAssertEqual(mix.newIds, ["n1", "n2"])
    }

    func testSongsHeardLatelyWaitUntilNothingRestedIsLeft() {
        let lately = Set((1...30).map { "k\($0)" })
        let mix = build(input(library, [], blend: .familiar, size: 20, heardLately: lately), seed: 3)
        XCTAssertEqual(mix.songs.count, 20)
        XCTAssertTrue(mix.songs.allSatisfy { !lately.contains($0.id) }, "rested songs fill the mix first")

        // A library smaller than the mix still fills it, lately heard or not
        let small = build(input(Array(library.prefix(10)), [], size: 10, heardLately: lately), seed: 3)
        XCTAssertEqual(small.songs.count, 10)
    }

    func testASongPlayedOnceAndNotLikedIsNotAFavourite() {
        let once = [known("once", liked: false, plays: 1), known("twice", liked: false, plays: 2), known("liked", plays: 0)]
        let mix = build(input(once, [], size: 10), seed: 4)
        XCTAssertEqual(Set(mix.songs.map(\.id)), ["twice", "liked"])
    }

    func testNoArtistTakesMoreThanTwoPlacesAndOneRecordingAppearsOnce() {
        let sameArtist = (1...20).map { known("k\($0)", artist: "One Band") }
        let radio = [(1...20).map { song("n\($0)", artist: "One Band feat. Guest \($0)") }]
        let mix = build(input(sameArtist, radio, size: 10), seed: 5)
        XCTAssertEqual(mix.songs.count, MixBuilder.artistCap)

        let twins = [known("album", artist: "Band", title: "Hit")]
        let single = [[song("single", artist: "Band", title: "Hit (Remastered 2011)")]]
        XCTAssertEqual(build(input(twins, single, size: 10), seed: 5).songs.count, 1)
    }

    func testWhicheverSideRunsShortTheOtherFillsTheMix() {
        let mix = build(input(library, [[song("n1")]], blend: .discover), seed: 6)
        XCTAssertEqual(mix.songs.count, 20)
        XCTAssertEqual(mix.newCount, 1)
    }

    func testARestedFavouriteOutweighsOnePlayedYesterday() {
        let rested = known("rested", plays: 10, daysAgo: 45)
        let yesterday = known("yesterday", plays: 10, daysAgo: 1)
        XCTAssertGreaterThan(MixBuilder.familiarWeight(rested, now: now), 4 * MixBuilder.familiarWeight(yesterday, now: now))
        // Liked on another device and never played here counts as rested, not as unknown
        XCTAssertGreaterThan(MixBuilder.familiarWeight(known("phone", plays: 0, daysAgo: nil), now: now),
                             MixBuilder.familiarWeight(known("yesterday", plays: 0, daysAgo: 1), now: now))
    }

    func testTheMixOpensOnAKnownSongAndSpacesTheNewOnes() {
        let knowns = (1...5).map { song("k\($0)") }
        let news = (1...5).map { song("n\($0)") }
        let order = MixBuilder.spread(knowns, news)
        let isNew = { (s: Song) in s.id.hasPrefix("n") }
        XCTAssertEqual(order.count, 10)
        XCTAssertFalse(isNew(order[0]))
        XCTAssertFalse(zip(order, order.dropFirst()).contains { isNew($0) && isNew($1) }, "no two new songs in a row at half and half")
        // Each side keeps its own order
        XCTAssertEqual(order.filter { !isNew($0) } + order.filter(isNew), knowns + news)
        // One side empty: the other as it is
        XCTAssertEqual(MixBuilder.spread([], news), news)
        XCTAssertEqual(MixBuilder.spread(knowns, []), knowns)
    }

    func testSeedsAreOnePerArtistDifferBetweenPressesAndNeedAHistory() {
        let pool = (1...40).map { known("k\($0)", daysAgo: $0 <= 10 ? 2 : 60, artist: "Artist \($0 % 20)") }
        var seven = SeededRandom(seed: 7), eight = SeededRandom(seed: 8)
        let first = MixBuilder.pickSeeds(pool, count: 6, now: now, using: &seven)
        let second = MixBuilder.pickSeeds(pool, count: 6, now: now, using: &eight)
        XCTAssertEqual(first.count, 6)
        XCTAssertEqual(Set(first.map { MixBuilder.primaryArtist($0.artist) }).count, 6)
        XCTAssertNotEqual(first.map(\.id), second.map(\.id))
        XCTAssertTrue(MixBuilder.pickSeeds([], count: 6, now: now, using: &seven).isEmpty)
        // Half of them follow what has been playing in the last three weeks
        let current = Set((1...10).map { "k\($0)" })
        XCTAssertGreaterThanOrEqual(first.filter { current.contains($0.id) }.count, 3)
    }

    func testTheSameDiceGiveTheSameMix() {
        let a = build(input(library, radios), seed: 9).songs.map(\.id)
        let b = build(input(library, radios), seed: 9).songs.map(\.id)
        let c = build(input(library, radios), seed: 10).songs.map(\.id)
        XCTAssertEqual(a, b)
        XCTAssertNotEqual(a, c)
    }

    func testCreditLinesAndRecordings() {
        XCTAssertEqual(MixBuilder.primaryArtist("Daft Punk, Pharrell Williams & Nile Rodgers"), "daft punk")
        XCTAssertEqual(MixBuilder.primaryArtist("A feat. B"), "a")
        XCTAssertEqual(MixBuilder.primaryArtist("Simon & Garfunkel"), "simon")
        XCTAssertEqual(MixBuilder.recordingKey(song("x", artist: "Band", title: "Hit [Live] (2011)")), "band|hit")
    }
}
