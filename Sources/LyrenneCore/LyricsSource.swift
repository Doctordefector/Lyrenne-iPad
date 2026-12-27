import Foundation

/// How well lyrics can follow the song, worst first
public enum LyricsQuality: Int, Comparable, Sendable {
    case plain, lines, words

    public static func < (a: Self, b: Self) -> Bool { a.rawValue < b.rawValue }

    public init(_ lines: [LyricLine]) {
        self = lines.contains { !$0.words.isEmpty } ? .words : lines.contains { $0.time > 0 } ? .lines : .plain
    }
}

/// Where lyrics come from, in the order they are asked. The raw values are desktop's names; they
/// are stored in settings and in the cache, so they never change.
public enum LyricsSource: String, CaseIterable, Codable, Sendable {
    case betterLyrics = "BETTER_LYRICS", lrcLib = "LRCLIB", kuGou = "KUGOU", youTube = "YOUTUBE"

    public var label: String {
        switch self {
        case .betterLyrics: "BetterLyrics"
        case .lrcLib: "LrcLib"
        case .kuGou: "KuGou"
        case .youTube: "YouTube"
        }
    }

    /// The most it can send, so the lookup knows when asking on is pointless. Only YouTube's plain
    /// text is read here; desktop also reads its timed lyrics.
    var best: LyricsQuality {
        switch self {
        case .betterLyrics: .words
        case .lrcLib, .kuGou: .lines
        case .youTube: .plain
        }
    }

    /// The sources left on, given the ones switched off as stored: names, comma separated. Stored
    /// as "off" so a new source starts on.
    public static func on(without off: String) -> [LyricsSource] {
        let names = off.split(separator: ",").map(String.init)
        return allCases.filter { !names.contains($0.rawValue) }
    }

    /// [off] with this source switched on or off
    public func switched(on: Bool, in off: String) -> String {
        let others = Set(Self.allCases).subtracting(Self.on(without: off)).subtracting([self])
        return Self.allCases.filter { others.contains($0) || ($0 == self && !on) }.map(\.rawValue).joined(separator: ",")
    }
}

/// Lyrics and who sent them
public struct FoundLyrics: Codable, Equatable, Sendable {
    public let source: LyricsSource
    public let lines: [LyricLine]
}

/// Desktop's findBestLyrics: the best timed answer, not merely the first (Lyrenne issue #39)
enum LyricsPick {
    /// Asks [sources] in order, skipping any that could not beat what is already found
    static func best(of sources: [LyricsSource], onFound: @MainActor @Sendable ([LyricLine]) -> Void,
                     ask: (LyricsSource) async -> [LyricLine]?) async -> FoundLyrics? {
        var best: FoundLyrics?
        for source in sources {
            if let best, source.best <= LyricsQuality(best.lines) { continue }
            guard let lines = await ask(source) else { continue }
            if Task.isCancelled { break }
            if let best {
                // Better timing is no improvement if it belongs to another song
                guard LyricsQuality(lines) > LyricsQuality(best.lines), sameWords(best.lines, lines) else { continue }
            }
            best = FoundLyrics(source: source, lines: lines)
            await onFound(lines)
        }
        return best
    }

    /// Lyrics to the same song: at least half of the shorter one's words are in both
    static func sameWords(_ a: [LyricLine], _ b: [LyricLine]) -> Bool {
        let first = vocabulary(a), second = vocabulary(b)
        let smaller = min(first.count, second.count)
        return smaller > 0 && first.intersection(second).count * 2 >= smaller
    }

    /// Words by Unicode scalar, combining marks included: Hindi and Bengali vowels are written with
    /// them. Chinese and Japanese put no spaces between words, so they count by character.
    private static func vocabulary(_ lines: [LyricLine]) -> Set<String> {
        var words = Set<String>(), word = String.UnicodeScalarView()
        func end() {
            if !word.isEmpty { words.insert(String(word)); word = .init() }
        }
        for line in lines {
            for scalar in line.text.lowercased().unicodeScalars {
                if unspaced(scalar) {
                    end()
                    words.insert(String(scalar))
                } else if inWord(scalar) {
                    word.append(scalar)
                } else { end() }
            }
            end()
        }
        return words
    }

    private static func inWord(_ s: Unicode.Scalar) -> Bool {
        switch s.properties.generalCategory {
        case .uppercaseLetter, .lowercaseLetter, .titlecaseLetter, .modifierLetter, .otherLetter,
             .nonspacingMark, .spacingMark, .enclosingMark, .decimalNumber, .letterNumber, .otherNumber: true
        default: false
        }
    }

    /// Kana and Han
    private static func unspaced(_ s: Unicode.Scalar) -> Bool {
        switch s.value {
        case 0x3041...0x309F, 0x30A1...0x30FA, 0x3400...0x4DBF, 0x4E00...0x9FFF, 0xF900...0xFAFF, 0x20000...0x3FFFF: true
        default: false
        }
    }
}

/// Lyrics the lookup found, so playing a song again asks nobody. One small file per song in the
/// caches folder, which iOS may empty. Misses are not kept: a source that was down would otherwise
/// leave a song without lyrics. Lyrics somebody wrote are in LyricsTweaks, not here.
public struct LyricsCache: Sendable {
    let folder: URL
    static let day: TimeInterval = 24 * 60 * 60
    /// Plain lyrics are kept a shorter time, because a timed version may turn up
    static let timedKept = 90 * day, plainKept = 7 * day

    public static let shared = LyricsCache(folder: FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0]
        .appendingPathComponent("lyrics"))

    func get(_ id: String, now: Date = Date()) -> FoundLyrics? {
        guard let data = try? Data(contentsOf: file(id)), let age = age(file(id), now),
              let found = try? JSONDecoder().decode(FoundLyrics.self, from: data) else { return nil }
        return age <= (LyricsQuality(found.lines) > .plain ? Self.timedKept : Self.plainKept) ? found : nil
    }

    func put(_ id: String, _ found: FoundLyrics) {
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        try? JSONEncoder().encode(found).write(to: file(id), options: .atomic)
    }

    /// Deletes what is too old to be used, so songs played once do not pile up
    public func prune(now: Date = Date()) {
        for file in (try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)) ?? []
        where (age(file, now) ?? 0) > Self.timedKept { try? FileManager.default.removeItem(at: file) }
    }

    private func file(_ id: String) -> URL { folder.appendingPathComponent(sha1Hex(id) + ".json") }

    private func age(_ file: URL, _ now: Date) -> TimeInterval? {
        ((try? FileManager.default.attributesOfItem(atPath: file.path))?[.modificationDate] as? Date).map { now.timeIntervalSince($0) }
    }
}
