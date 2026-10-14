import Foundation

/// Serves games from a shuffled bag: every game plays once before any repeats,
/// and the same game never plays twice in a row (including across bag refills).
struct GameSelector {
    let pool: [MiniGameID]
    private var bag: [MiniGameID] = []
    private var last: MiniGameID?

    init(pool: [MiniGameID]) {
        precondition(!pool.isEmpty, "GameSelector needs at least one game")
        self.pool = pool
    }

    mutating func next(using rng: inout SeededRNG) -> MiniGameID {
        if bag.isEmpty {
            bag = pool.shuffled(using: &rng)
            if pool.count > 1, bag.last == last {
                bag.swapAt(0, bag.count - 1)
            }
        }
        let id = bag.removeLast()
        last = id
        return id
    }
}
