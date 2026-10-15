import Foundation

struct PictureSelectPuzzle {
    enum Goal: Equatable {
        /// Tile indices that match the rule (tap all of them, in any order).
        case filter(matches: Set<Int>)
        /// Tile indices in the order they must be tapped.
        case order([Int])
    }

    let rule: PictureSelectRule
    let tiles: [PictureSelectItem]
    let columns: Int
    let goal: Goal
}

enum PictureSelectGenerator {
    struct Parameters {
        /// Filter rounds: 3 columns x 3 rows, or 3 columns x 4 rows at higher tiers.
        let filterRows: Int
        /// Share of filter-round distractors drawn from the rule's "tempting" pool.
        let temptingShare: Double
        /// Order rounds: 4 or 5 items.
        let orderCount: Int
        /// Minimum ratio between consecutive values in an order round. Never below 3.
        let orderRatio: Double
        /// Chance a round uses an order rule rather than a filter rule.
        let orderChance: Double
        /// Share of filter rounds that use a two-attribute ("combined") rule.
        let combinedShare: Double

        // MARK: Tier table (tune here)
        //
        // Grid is rows × columns (always 3 columns).
        // | Tier | Grid | Tricky decoys | Order rounds           | Combined rules     |
        // |------|------|---------------|------------------------|--------------------|
        // | 1    | 3×3  | 0.33          | 4 items, ≥4× apart     | none               |
        // | 2    | 3×3  | 0.5           | 4 items, ≥4× apart     | none               |
        // | 3    | 4×3  | 0.6           | 5 items, ≥3.5× apart   | none               |
        // | 4    | 4×3  | 0.75          | 5 items, ≥3× apart     | 40% of filter rounds |
        init(difficulty: Double) {
            let tier = Tier(difficulty: difficulty)
            filterRows = tier.pick(3, 3, 4, 4)
            temptingShare = tier.pick(0.33, 0.5, 0.6, 0.75)
            orderCount = tier.pick(4, 4, 5, 5)
            orderRatio = tier.pick(4, 4, 3.5, 3)
            orderChance = 0.3
            combinedShare = tier.pick(0, 0, 0, 0.4)
        }
    }

    static let filterColumns = 3
    static let minMatches = 2
    static let maxMatches = 4

    static func make(difficulty: Double, rng: inout SeededRNG) -> PictureSelectPuzzle {
        let params = Parameters(difficulty: difficulty)
        let pool: [PictureSelectRule]
        if rng.chance(params.orderChance) {
            pool = PictureSelectRules.all.filter(\.isOrder)
        } else {
            let combined = rng.chance(params.combinedShare)
            pool = PictureSelectRules.all.filter { !$0.isOrder && $0.isCombined == combined }
        }
        let rule = pool[Int.random(in: 0..<pool.count, using: &rng)]
        return make(rule: rule, difficulty: difficulty, rng: &rng)
    }

    static func make(rule: PictureSelectRule, difficulty: Double, rng: inout SeededRNG) -> PictureSelectPuzzle {
        let params = Parameters(difficulty: difficulty)
        switch rule.kind {
        case .filter(let matches, let tempting):
            return makeFilter(rule: rule, matches: matches, tempting: tempting, params: params, rng: &rng)
        case .order(let value, let ascending):
            return makeOrder(rule: rule, value: value, ascending: ascending, params: params, rng: &rng)
        }
    }

    // MARK: Filter

    private static func makeFilter(
        rule: PictureSelectRule,
        matches: (PictureSelectItem) -> Bool?,
        tempting: ((PictureSelectItem) -> Bool)?,
        params: Parameters,
        rng: inout SeededRNG
    ) -> PictureSelectPuzzle {
        let catalog = PictureSelectCatalog.all
        let matchPool = catalog.filter { matches($0) == true }
        let nonMatches = catalog.filter { matches($0) == false }
        precondition(matchPool.count >= minMatches, "Rule \(rule.id) has too few matches")

        let tileCount = filterColumns * params.filterRows
        let matchCount = Int.random(in: minMatches...min(maxMatches, matchPool.count), using: &rng)
        let distractorCount = tileCount - matchCount

        let chosenMatches = Array(matchPool.shuffled(using: &rng).prefix(matchCount))

        let isTempting = tempting ?? defaultTempting(for: chosenMatches)
        var temptingPool = nonMatches.filter(isTempting).shuffled(using: &rng)
        if !rule.decoyHalves.isEmpty {
            temptingPool = interleaved(temptingPool, by: rule.decoyHalves)
        }
        let plainPool = nonMatches.filter { !isTempting($0) }.shuffled(using: &rng)
        let temptingCount = min(temptingPool.count, Int((params.temptingShare * Double(distractorCount)).rounded()))

        var distractors = Array(temptingPool.prefix(temptingCount))
        distractors += plainPool.prefix(distractorCount - distractors.count)
        if distractors.count < distractorCount {
            distractors += temptingPool.dropFirst(temptingCount).prefix(distractorCount - distractors.count)
        }

        let tiles = (chosenMatches + distractors).shuffled(using: &rng)
        let matchNames = Set(chosenMatches.map(\.name))
        let matchIndices = Set(tiles.indices.filter { matchNames.contains(tiles[$0].name) })
        return PictureSelectPuzzle(rule: rule, tiles: tiles, columns: filterColumns, goal: .filter(matches: matchIndices))
    }

    /// Reorders a shuffled pool so it alternates between groups (first group's first item, second
    /// group's first item, ...). Keeps each group's shuffled order; no item appears twice.
    private static func interleaved(
        _ pool: [PictureSelectItem], by groups: [(PictureSelectItem) -> Bool]
    ) -> [PictureSelectItem] {
        let lists = groups.map { group in pool.filter(group) }
        var result: [PictureSelectItem] = []
        var seen = Set<String>()
        for i in 0..<(lists.map(\.count).max() ?? 0) {
            for list in lists where i < list.count {
                if seen.insert(list[i].name).inserted { result.append(list[i]) }
            }
        }
        // Anything tempting that fits no group keeps its place at the end.
        result += pool.filter { seen.insert($0.name).inserted }
        return result
    }

    /// Without a rule-specific notion, items of the same broad kind as a match are the tempting ones.
    private static func defaultTempting(for matches: [PictureSelectItem]) -> (PictureSelectItem) -> Bool {
        let kinds = Set(matches.map(broadKind))
        return { kinds.contains(broadKind($0)) }
    }

    private static func broadKind(_ item: PictureSelectItem) -> Int {
        if item.is(.animal) { return 0 }
        if item.is(.plant) { return 1 }
        if item.is(.food) { return 2 }
        return 3
    }

    // MARK: Order

    private static func makeOrder(
        rule: PictureSelectRule,
        value: (PictureSelectItem) -> Double?,
        ascending: Bool,
        params: Parameters,
        rng: inout SeededRNG
    ) -> PictureSelectPuzzle {
        let ratio = params.orderRatio
        let count = params.orderCount
        let eligible = PictureSelectCatalog.all
            .compactMap { item in value(item).map { (item: item, value: $0) } }
            .sorted { $0.value < $1.value }

        // chain[i] = longest chain (each value >= ratio x the previous) starting at eligible[i].
        // Because values are sorted, the best next step is always the first item far enough above.
        var chain = Array(repeating: 1, count: eligible.count)
        for i in eligible.indices.reversed() {
            if let next = eligible.indices.first(where: { $0 > i && eligible[$0].value >= eligible[i].value * ratio }) {
                chain[i] = 1 + chain[next]
            }
        }

        // Build a random chain of `count` items, only stepping to items that can still complete it.
        var picked: [Int] = []
        var candidates = eligible.indices.filter { chain[$0] >= count }
        precondition(!candidates.isEmpty, "Rule \(rule.id) can't build an order of \(count)")
        while picked.count < count {
            let index = candidates[Int.random(in: 0..<candidates.count, using: &rng)]
            picked.append(index)
            let remaining = count - picked.count
            let floor = eligible[index].value * ratio
            candidates = eligible.indices.filter { $0 > index && eligible[$0].value >= floor && chain[$0] >= remaining }
        }

        let items = picked.map { eligible[$0].item }
        let tiles = items.shuffled(using: &rng)
        let sortedNames = (ascending ? items : items.reversed()).map(\.name)
        let order = sortedNames.map { name in tiles.firstIndex { $0.name == name }! }
        let columns = count == 4 ? 2 : 3
        return PictureSelectPuzzle(rule: rule, tiles: tiles, columns: columns, goal: .order(order))
    }
}

struct PictureSelectModel {
    enum Outcome: Equatable { case playing, won, lost }

    let puzzle: PictureSelectPuzzle
    /// Tile indices tapped correctly, in tap order.
    private(set) var selected: [Int] = []
    /// The tile that ended the round, if it was a wrong tap.
    private(set) var wrongTile: Int?
    private(set) var outcome: Outcome = .playing

    init(puzzle: PictureSelectPuzzle) {
        self.puzzle = puzzle
    }

    /// 1-based position for order rounds, nil if not yet tapped.
    func orderNumber(of tile: Int) -> Int? {
        selected.firstIndex(of: tile).map { $0 + 1 }
    }

    mutating func tap(_ tile: Int) {
        guard outcome == .playing, puzzle.tiles.indices.contains(tile), !selected.contains(tile) else { return }
        switch puzzle.goal {
        case .filter(let matches):
            if matches.contains(tile) {
                selected.append(tile)
                if selected.count == matches.count { outcome = .won }
            } else {
                wrongTile = tile
                outcome = .lost
            }
        case .order(let order):
            if order[selected.count] == tile {
                selected.append(tile)
                if selected.count == order.count { outcome = .won }
            } else {
                wrongTile = tile
                outcome = .lost
            }
        }
    }
}
