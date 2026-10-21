import Foundation

/// Serves games in passes: a run plays every game once, in random order, before any game plays a
/// second time, then every game a second time before any plays a third, and so on. Each pass is
/// shuffled afresh, and the same game never plays twice in a row, including across passes.
///
/// The order also carries over between runs (`RotationStore`), so a short run doesn't keep showing
/// the same few games: a new run starts with the games the last runs haven't reached yet. That
/// only decides which games come first in a pass; it never lets a game repeat within one.
struct GameSelector {
    let pool: [MiniGameID]
    /// Games already served in the cycle that carries over between runs.
    private(set) var played: Set<MiniGameID>
    private(set) var last: MiniGameID?
    /// Games served in this run's current pass. Not saved: every run starts its first pass fresh.
    private(set) var pass: Set<MiniGameID> = []

    init(pool: [MiniGameID], played: Set<MiniGameID> = [], last: MiniGameID? = nil) {
        precondition(!pool.isEmpty, "GameSelector needs at least one game")
        self.pool = pool
        self.played = played.intersection(pool)
        self.last = last
    }

    mutating func next(using rng: inout SeededRNG) -> MiniGameID {
        if pass.isSuperset(of: pool) { pass = [] }
        if played.isSuperset(of: pool) { played = [] }
        var remaining = pool.filter { !pass.contains($0) }
        // Within the pass, games the carried-over cycle hasn't reached yet go first.
        let unseen = remaining.filter { !played.contains($0) }
        if !unseen.isEmpty { remaining = unseen }
        if remaining.count > 1 { remaining.removeAll { $0 == last } }
        let id = remaining[Int(rng.next() % UInt64(remaining.count))]
        played.insert(id)
        pass.insert(id)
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

    /// A pack's run only knows its own games, so the games outside its pool keep their saved state:
    /// a Puzzle run doesn't reset where the Agility games or an All run's cycle had got to.
    static func save(_ selector: GameSelector) {
        let saved = load(pool: MiniGameID.allCases).played
        let played = saved.subtracting(selector.pool).union(selector.played)
        UserDefaults.standard.set(played.map(\.rawValue).sorted(), forKey: playedKey)
        UserDefaults.standard.set(selector.last?.rawValue, forKey: lastKey)
    }
}
