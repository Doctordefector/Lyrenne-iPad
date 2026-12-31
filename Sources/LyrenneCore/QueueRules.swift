/// The queue's order under shuffle, pure so it is unit tested. Both answers are positions in the
/// queue they were asked about, in the order it should play, so a song queued twice stays two songs.
public enum QueueRules {
    /// Shuffle: the song at [first] plays first, then every other one at random, the ones before
    /// it in the list included. Autoplay's [picks] stay behind the list's own songs.
    public static func shuffled(count: Int, first: Int, picks: Set<Int> = [],
                                using rng: inout some RandomNumberGenerator) -> [Int] {
        let rest = (0..<count).filter { $0 != first }
        return [first] + rest.filter { !picks.contains($0) }.shuffled(using: &rng) + rest.filter { picks.contains($0) }
    }

    /// Shuffle off: [ids] back in the order of [original], the list as it was. Songs queued since
    /// follow in their present order, and songs removed since stay gone.
    public static func unshuffled(_ ids: [String], original: [String]) -> [Int] {
        var places = Dictionary(grouping: ids.indices, by: { ids[$0] })
        let known = original.compactMap { id -> Int? in
            guard let place = places[id]?.first else { return nil }
            places[id]?.removeFirst()
            return place
        }
        let taken = Set(known)
        return known + ids.indices.filter { !taken.contains($0) }
    }
}
