import Foundation

/// How a mix leans: how much of it is songs the listener has never played.
public enum MixBlend: String, CaseIterable, Sendable {
    case familiar = "Familiar", balanced = "Balanced", discover = "Discover"

    public var newShare: Double {
        switch self {
        case .familiar: 0.2
        case .balanced: 0.5
        case .discover: 0.8
        }
    }

    public var hint: String {
        switch self {
        case .familiar: "Mostly songs you know, with a few new ones"
        case .balanced: "Half songs you know, half you have not heard"
        case .discover: "Mostly new, with a few you know to hold it together"
        }
    }
}

/// A song the listener already has a history with, here or on another device.
public struct KnownSong: Sendable {
    public var song: Song
    public var liked: Bool
    public var playCount: Int
    /// When it last played on this iPad, or nil when that is not known
    public var lastPlayed: Date?

    public init(song: Song, liked: Bool, playCount: Int, lastPlayed: Date?) {
        self.song = song; self.liked = liked; self.playCount = playCount; self.lastPlayed = lastPlayed
    }
}

public struct MixInput: Sendable {
    /// Liked and played songs a mix may reuse
    public var known: [KnownSong]
    /// Heard in the last few days on any device: what the listener is tired of
    public var heardLately: Set<String>
    /// Everything already heard or saved, on any device. A "new" song is in none of it.
    public var knownIds: Set<String>
    /// YouTube's radio for each seed, each in YouTube's own order
    public var radios: [[Song]]
    /// Songs the last few mixes used, so pressing the button again gives something else
    public var recentMixIds: Set<String>
    public var blend: MixBlend
    public var size: Int
    public var now: Date

    public init(known: [KnownSong], heardLately: Set<String>, knownIds: Set<String>, radios: [[Song]],
                recentMixIds: Set<String>, blend: MixBlend, size: Int = MixBuilder.size, now: Date) {
        self.known = known; self.heardLately = heardLately; self.knownIds = knownIds; self.radios = radios
        self.recentMixIds = recentMixIds; self.blend = blend; self.size = size; self.now = now
    }
}

/// [songs] in playing order. [newIds] are the ones the listener has never played, which the
/// sheet labels (desktop marks them on the song itself; here Song stays as it is stored).
public struct Mix: Sendable {
    public let songs: [Song]
    public let newIds: Set<String>
    public var newCount: Int { newIds.count }
}

/// Dice that can be loaded: the tests pass a seed and get the same mix every time (SplitMix64).
public struct SeededRandom: RandomNumberGenerator, Sendable {
    private var state: UInt64
    public init(seed: UInt64) { state = seed }
    public mutating func next() -> UInt64 {
        state &+= 0x9E37_79B9_7F4A_7C15
        var z = state
        z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
        z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
        return z ^ (z >> 31)
    }
}

/// Builds a mix out of what the listener knows and what YouTube's radios suggest. Pure: the songs,
/// the clock and the dice all come in, so the tests can pin every rule. A port of desktop's
/// `mix/MixBuilder.kt`, with the same weights, caps, blends and spacing.
///
/// The complaint this answers is "my playlist is repetitive and I do not know what to play". So
/// the known half is not the most played songs, which is the playlist again. It is weighted toward
/// songs the listener likes and has not heard for a while, and anything heard in the last few days
/// is left out unless there is nothing else.
public enum MixBuilder {
    public static let size = 40

    /// A mix never holds more than this many songs by one artist, known and new together
    static let artistCap = 2

    /// A song that is not liked has to have been played this often to count as one you like
    static let minPlays = 2

    private static let day: TimeInterval = 86_400

    /// First artist of a credit line ("A, B & C", "A feat. B"), for the per-artist cap
    static func primaryArtist(_ artist: String) -> String {
        let lower = artist.lowercased()
        let cut = [",", "&", " feat", " ft.", " x ", ";"].compactMap { lower.range(of: $0)?.lowerBound }.min() ?? lower.endIndex
        return lower[..<cut].trimmingCharacters(in: .whitespaces)
    }

    /// Two uploads of one recording (album track and single, say) share this
    static func recordingKey(_ song: Song) -> String {
        var title = Substring(song.title.lowercased())
        for mark in [" (", " ["] { if let r = title.range(of: mark) { title = title[..<r.lowerBound] } }
        return primaryArtist(song.artist) + "|" + title.trimmingCharacters(in: .whitespaces)
    }

    private static func eligible(_ s: KnownSong) -> Bool { s.liked || s.playCount >= minPlays }

    /// How much a known song wants to be in the mix: how well liked it is, times how long it has
    /// rested. Played yesterday counts for little, a month ago for full, and the bonus stops
    /// growing after two months so a forgotten song does not crowd out everything else.
    static func familiarWeight(_ s: KnownSong, now: Date) -> Double {
        let affinity = (s.liked ? 1.0 : 0.0) + log(1.0 + Double(s.playCount))
        let days = s.lastPlayed.map { now.timeIntervalSince($0) / day } ?? 60.0
        let rest = min(max(days / 30.0, 0.15), 2.0)
        return (0.5 + affinity) * rest
    }

    /// Weighted order without replacement: heavier songs tend to come first, never always
    private static func weightedOrder<T, R: RandomNumberGenerator>(_ items: [T], using rng: inout R, weight: (T) -> Double) -> [T] {
        var keyed: [(item: T, key: Double)] = []
        for item in items {
            keyed.append((item, -log(1.0 - Double.random(in: 0..<1, using: &rng)) / max(weight(item), 1e-6)))
        }
        return keyed.sorted { $0.key < $1.key }.map(\.item)
    }

    /// Songs to ask YouTube for radios of. Half come from what has been playing in the last three
    /// weeks, so the mix follows the listener's current taste; the rest from the whole collection,
    /// so it is not only that. One per artist, and different on every press.
    public static func pickSeeds<R: RandomNumberGenerator>(_ known: [KnownSong], count: Int, now: Date, using rng: inout R) -> [Song] {
        let pool = known.filter(eligible)
        let current = pool.filter { s in s.lastPlayed.map { now.timeIntervalSince($0) < 21 * day } ?? false }
        var picked: [Song] = []
        var artists: Set<String> = []
        func take(_ from: [KnownSong], _ n: Int, _ rng: inout R) {
            var left = n
            for s in weightedOrder(from, using: &rng, weight: { 1.0 + log(1.0 + Double($0.playCount)) + ($0.liked ? 1.0 : 0.0) }) {
                if left <= 0 { break }
                if artists.insert(primaryArtist(s.song.artist)).inserted {
                    picked.append(s.song)
                    left -= 1
                }
            }
        }
        take(current, count / 2, &rng)
        take(pool, count - picked.count, &rng)
        return picked
    }

    public static func build<R: RandomNumberGenerator>(_ input: MixInput, using rng: inout R) -> Mix {
        let wantNew = min(max(Int((Double(input.size) * input.blend.newShare).rounded()), 0), input.size)
        let wantKnown = input.size - wantNew

        var perArtist: [String: Int] = [:]
        var usedIds: Set<String> = []
        var usedRecordings: Set<String> = []
        func admit(_ song: Song) -> Bool {
            let artist = primaryArtist(song.artist), recording = recordingKey(song)
            if usedIds.contains(song.id) || usedRecordings.contains(recording) { return false }
            if perArtist[artist, default: 0] >= artistCap { return false }
            usedIds.insert(song.id)
            usedRecordings.insert(recording)
            perArtist[artist, default: 0] += 1
            return true
        }

        // Known songs: rested ones first, by weight. The ones heard lately, or used by the last
        // mixes, only fill what is left, so a small library still gets a full mix.
        let pool = input.known.filter(eligible)
        let isTired = { (s: KnownSong) in input.heardLately.contains(s.song.id) || input.recentMixIds.contains(s.song.id) }
        let weight = { (s: KnownSong) in familiarWeight(s, now: input.now) }
        let knownOrder = weightedOrder(pool.filter { !isTired($0) }, using: &rng, weight: weight)
            + weightedOrder(pool.filter(isTired), using: &rng, weight: weight)

        // New songs: one from each radio in turn, so no seed decides the whole mix. Sampled from
        // a window three times the need rather than the top, because the top of every radio is
        // the same handful of hits.
        var fresh: [Song] = []
        var seen: Set<String> = []
        for i in 0..<(input.radios.map(\.count).max() ?? 0) {
            for radio in input.radios where i < radio.count {
                let song = radio[i]
                if input.knownIds.contains(song.id) || input.recentMixIds.contains(song.id) { continue }
                if seen.insert(song.id).inserted { fresh.append(song) }
            }
        }
        let freshOrder = fresh.prefix(wantNew * 3).shuffled(using: &rng) + fresh.dropFirst(wantNew * 3)

        var news: [Song] = []
        var knowns: [Song] = []
        var freshIt = freshOrder.makeIterator()
        var knownIt = knownOrder.makeIterator()
        while news.count < wantNew, let song = freshIt.next() { if admit(song) { news.append(song) } }
        while knowns.count < wantKnown, let known = knownIt.next() { if admit(known.song) { knowns.append(known.song) } }
        // Whichever side ran short, the other makes up
        while news.count + knowns.count < input.size, let known = knownIt.next() { if admit(known.song) { knowns.append(known.song) } }
        while news.count + knowns.count < input.size, let song = freshIt.next() { if admit(song) { news.append(song) } }

        return Mix(songs: spread(knowns, news), newIds: Set(news.map(\.id)))
    }

    /// New songs spaced evenly through the known ones, opening on a known song when there is one:
    /// a run of strangers is where people give up on a mix.
    static func spread(_ knowns: [Song], _ news: [Song]) -> [Song] {
        let total = knowns.count + news.count
        if news.isEmpty || knowns.isEmpty { return knowns + news }
        var k = knowns.makeIterator()
        var n = news.makeIterator()
        var out: [Song] = []
        for i in 0..<total {
            let newDue = (i + 1) * news.count / total > i * news.count / total
            if newDue, let song = n.next() { out.append(song) }
            else if let song = k.next() { out.append(song) }
            else if let song = n.next() { out.append(song) }
        }
        return out
    }
}
