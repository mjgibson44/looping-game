import Foundation

/// Serves games in random order: every game plays once before any repeats, then the cycle starts
/// again. The same game never plays twice in a row, including across cycles.
///
/// The cycle can carry over between runs (`RotationStore`), so a short run doesn't keep showing the
/// same few games: the next run picks up with the games not seen yet.
struct GameSelector {
    let pool: [MiniGameID]
    /// Games already served in this cycle.
    private(set) var played: Set<MiniGameID>
    private(set) var last: MiniGameID?

    init(pool: [MiniGameID], played: Set<MiniGameID> = [], last: MiniGameID? = nil) {
        precondition(!pool.isEmpty, "GameSelector needs at least one game")
        self.pool = pool
        self.played = played.intersection(pool)
        self.last = last
    }

    mutating func next(using rng: inout SeededRNG) -> MiniGameID {
        var remaining = pool.filter { !played.contains($0) }
        if remaining.isEmpty {
            played = []
            remaining = pool
        }
        if remaining.count > 1 { remaining.removeAll { $0 == last } }
        let id = remaining[Int(rng.next() % UInt64(remaining.count))]
        played.insert(id)
        last = id
        return id
    }
}

/// Saves the game cycle between runs.
enum RotationStore {
    private static let playedKey = "rotation.played"
    private static let lastKey = "rotation.last"

    static func load(pool: [MiniGameID]) -> GameSelector {
        let played = (UserDefaults.standard.stringArray(forKey: playedKey) ?? []).compactMap(MiniGameID.init(rawValue:))
        let last = UserDefaults.standard.string(forKey: lastKey).flatMap(MiniGameID.init(rawValue:))
        return GameSelector(pool: pool, played: Set(played), last: last)
    }

    static func save(_ selector: GameSelector) {
        UserDefaults.standard.set(selector.played.map(\.rawValue).sorted(), forKey: playedKey)
        UserDefaults.standard.set(selector.last?.rawValue, forKey: lastKey)
    }
}
