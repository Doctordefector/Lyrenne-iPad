import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

/// What this iPad remembers hearing: each song finished here (half of it or four minutes, the
/// rule `ListenTracker` keeps), newest first, with when and how often. It starts empty on the
/// day Mix arrived, because before that the app kept no play history at all, and it is capped,
/// so it is a memory of recent listening and not an archive.
///
/// It stays on the iPad. It feeds Mix and nothing else, and it must never be replayed into
/// YouTube: `PlayReporter` reports a listen as it happens or not at all.
public struct HeardLog: Codable, Sendable {
    public struct Entry: Codable, Sendable {
        public var song: Song
        public var last: Date
        public var count: Int
    }

    public private(set) var entries: [Entry] = []

    static let limit = 500

    public init() {}

    public mutating func record(_ song: Song, at now: Date = Date()) {
        var song = song
        song.setVideoId = nil // belongs to the playlist it was played from
        var entry = Entry(song: song, last: now, count: 1)
        if let i = entries.firstIndex(where: { $0.song.id == song.id }) { entry.count += entries.remove(at: i).count }
        entries.insert(entry, at: 0)
        if entries.count > Self.limit { entries.removeLast(entries.count - Self.limit) }
    }

    public static var file: URL { Downloads.folder(.applicationSupportDirectory).appendingPathComponent("heard.json") }

    /// Empty when nothing was saved yet, or the file can't be read
    public static func load(from file: URL = HeardLog.file) -> HeardLog {
        guard let data = try? Data(contentsOf: file), let log = try? JSONDecoder().decode(HeardLog.self, from: data) else { return HeardLog() }
        return log
    }

    public func save(to file: URL = HeardLog.file) {
        try? JSONEncoder().encode(self).write(to: file, options: .atomic)
    }
}

/// Gathers what `MixBuilder` needs and hands back a mix: the liked songs, what this iPad
/// remembers hearing, YouTube's history for the account (which is where plays on the phone and
/// the computer show up), and YouTube's radio for a handful of the listener's own songs.
/// A port of desktop's `mix/MixMaker.kt`.
///
/// Every request here is one the YouTube Music web player makes itself, and a mix costs a fixed,
/// small number of them: one history page (kept for ten minutes) and at most `maxSeeds` radios,
/// three at a time. Nothing runs unless the Mix button is pressed.
public actor MixMaker {
    public static let shared = MixMaker()

    public enum Outcome: Sendable {
        case ready(Mix)
        case failed(String)
    }

    public struct Saved: Sendable {
        public let playlistId: String
        public let name: String
        /// Songs YouTube refused or that never got there
        public let failures: Int
    }

    static let maxSeeds = 6
    private static let historyLife: TimeInterval = 10 * 60
    /// How far down YouTube's history counts as "heard lately". It lists plays, newest first.
    private static let heardLatelyRemote = 40
    private static let heardLatelyLocal: TimeInterval = 3 * 86_400
    private static let rememberedMixes = 3

    private let radioFor: @Sendable (String) async -> [Song]
    private let remoteHistory: @Sendable () async throws -> [Song]
    private let likedSongs: @Sendable () async throws -> [Song]

    private var historyCache: (account: String, at: Date, songs: [Song])?
    private var recentMixes: [Set<String>] = []

    /// The defaults are the real thing; the tests swap all three out.
    init(radioFor: @escaping @Sendable (String) async -> [Song] = { (try? await InnerTube.radio(after: $0)) ?? [] },
         remoteHistory: @escaping @Sendable () async throws -> [Song] = { try await InnerTube.history() },
         likedSongs: @escaping @Sendable () async throws -> [Song] = {
             InnerTube.cookie == nil ? [] : try await InnerTube.playlistSongs(Playlist.likedSongs.id)
         }) {
        self.radioFor = radioFor
        self.remoteHistory = remoteHistory
        self.likedSongs = likedSongs
    }

    private func accountHistory(now: Date) async -> [Song] {
        let account = InnerTube.dataSyncId ?? ""
        if let cache = historyCache, cache.account == account, now.timeIntervalSince(cache.at) < Self.historyLife { return cache.songs }
        let songs = (try? await remoteHistory()) ?? []
        // An empty answer is not kept: it is more often a failed read than an empty history
        if !songs.isEmpty { historyCache = (account, now, songs) }
        return songs
    }

    /// How many radios a blend needs: each gives a few dozen songs, most of them already known
    static func seedCount(_ blend: MixBlend) -> Int {
        switch blend {
        case .familiar: 3
        case .balanced: 5
        case .discover: maxSeeds
        }
    }

    /// Builds a mix. [liked] is the library's liked songs when the caller has them loaded, else
    /// they are fetched here; [heard] is what this iPad remembers hearing. A [seed] loads the
    /// dice, for the tests.
    public func make(_ blend: MixBlend, liked: [Song]?, heard: HeardLog, now: Date = Date(), seed: UInt64? = nil) async -> Outcome {
        var rng = SeededRandom(seed: seed ?? UInt64.random(in: .min ... .max))
        var likes = liked ?? []
        if liked == nil {
            do { likes = try await likedSongs() } catch { return .failed("Couldn't read your liked songs: \(error.localizedDescription)") }
        }
        let history = await accountHistory(now: now)

        // Which songs count as known, without play counts from the past.
        //
        // Desktop reads years of plays from its database: a song there is a favourite when it is
        // liked or was played twice. The iPad kept no play history before Mix, and old plays
        // cannot be recovered, so here the count is put together from what there is:
        //   - a liked song is a favourite outright, as on desktop;
        //   - every listen finished on this iPad since `HeardLog` began counts one play, and it
        //     is also the only source of "when it last played here", which is what lets a rested
        //     song outweigh one from yesterday. A song never finished here has no date and
        //     counts as rested, like a song liked on another device does on desktop;
        //   - YouTube's history lists each song once, at its latest play, so being in it adds one
        //     play: enough to keep the song out of "new", and a favourite only together with a
        //     like or a listen here.
        // So on a fresh install the known half of a mix is the liked songs, and it widens to
        // unliked songs as they are played here twice, or once here and once anywhere else.
        var known: [KnownSong] = []
        var at: [String: Int] = [:]
        let heardById = Dictionary(heard.entries.map { ($0.song.id, $0) }) { first, _ in first }
        for song in likes where at[song.id] == nil {
            at[song.id] = known.count
            known.append(KnownSong(song: song, liked: true, playCount: heardById[song.id]?.count ?? 0, lastPlayed: heardById[song.id]?.last))
        }
        for entry in heard.entries where at[entry.song.id] == nil {
            at[entry.song.id] = known.count
            known.append(KnownSong(song: entry.song, liked: false, playCount: entry.count, lastPlayed: entry.last))
        }
        for song in history {
            if let i = at[song.id] { known[i].playCount += 1 } else {
                at[song.id] = known.count
                known.append(KnownSong(song: song, liked: false, playCount: 1, lastPlayed: nil))
            }
        }

        var heardLately = Set(history.prefix(Self.heardLatelyRemote).map(\.id))
        for entry in heard.entries where now.timeIntervalSince(entry.last) < Self.heardLatelyLocal { heardLately.insert(entry.song.id) }

        let seeds = MixBuilder.pickSeeds(known, count: Self.seedCount(blend), now: now, using: &rng)
        if seeds.isEmpty {
            return .failed("Like a few songs, or play a couple here to the end, so there is something to build a mix from.")
        }
        var radios: [[Song]] = []
        let fetch = radioFor
        for start in stride(from: 0, to: seeds.count, by: 3) {
            let batch = Array(seeds[start..<min(start + 3, seeds.count)])
            radios += await withTaskGroup(of: (Int, [Song]).self) { group in
                for (i, seed) in batch.enumerated() { group.addTask { (i, await fetch(seed.id)) } }
                var answers = Array(repeating: [Song](), count: batch.count)
                for await (i, songs) in group { answers[i] = songs }
                return answers
            }
        }

        let input = MixInput(known: known, heardLately: heardLately, knownIds: Set(at.keys), radios: radios,
                             recentMixIds: recentMixes.reduce(into: Set<String>()) { $0.formUnion($1) }, blend: blend, now: now)
        let mix = MixBuilder.build(input, using: &rng)
        if mix.songs.isEmpty { return .failed("Couldn't find enough songs for a mix. Try again in a moment.") }
        recentMixes.append(Set(mix.songs.map(\.id)))
        if recentMixes.count > Self.rememberedMixes { recentMixes.removeFirst(recentMixes.count - Self.rememberedMixes) }
        return .ready(mix)
    }

    /// Saves a mix as a private playlist on YouTube, which is how it reaches the phone and the
    /// computer. Songs go up one at a time and in order, like desktop's playlist import; one
    /// that fails is counted and not retried. Throws when the playlist itself can't be made.
    public static func save(_ mix: Mix, name: String, progress: @Sendable (Int) async -> Void = { _ in }) async throws -> Saved {
        let id = try await InnerTube.createPlaylist(name)
        var failures = 0
        for (i, song) in mix.songs.enumerated() {
            do { try await InnerTube.addToPlaylist(id, song.id) } catch { failures += 1 }
            await progress(i + 1)
            try? await Task.sleep(for: .milliseconds(200))
        }
        return Saved(playlistId: id, name: name, failures: failures)
    }

    /// "Mix 28 Nov": short, and sorts by date among the playlists
    public static func defaultName(_ now: Date = Date()) -> String {
        let format = DateFormatter()
        format.locale = Locale(identifier: "en_US_POSIX")
        format.dateFormat = "d MMM"
        return "Mix " + format.string(from: now)
    }
}
