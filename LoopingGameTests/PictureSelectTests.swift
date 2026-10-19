import Testing
@testable import LoopingGame

struct PictureSelectTests {
    nonisolated private static let difficulties: [Double] = [0.2, 0.36, 0.52, 0.68, 0.84, 1.0]

    private func rng(_ seed: Int) -> SeededRNG {
        SeededRNG(seed: UInt64(seed) &* 0x9E37 &+ 101)
    }

    /// Checks every invariant of one generated puzzle.
    private func validate(_ puzzle: PictureSelectPuzzle, difficulty: Double) {
        let params = PictureSelectGenerator.Parameters(difficulty: difficulty)
        let tiles = puzzle.tiles
        #expect(Set(tiles.map(\.name)).count == tiles.count, "duplicate item in \(puzzle.rule.id)")
        #expect(Set(tiles.map(\.emoji)).count == tiles.count, "duplicate emoji in \(puzzle.rule.id)")

        switch (puzzle.rule.kind, puzzle.goal) {
        case (.filter, .filter(let matches)):
            #expect(tiles.count == PictureSelectGenerator.filterColumns * params.filterRows)
            let pool = PictureSelectCatalog.all.filter { puzzle.rule.matches($0) == true }.count
            let range = PictureSelectGenerator.matchRange(params.matches, poolSize: pool)
            #expect(matches.count >= 2)
            #expect(range.contains(matches.count), "\(puzzle.rule.id) has \(matches.count) matches")
            for (index, item) in tiles.enumerated() {
                let verdict = puzzle.rule.matches(item)
                #expect(verdict != nil, "\(item.name) is debatable for \(puzzle.rule.id)")
                #expect((verdict == true) == matches.contains(index), "\(item.name) mismatch for \(puzzle.rule.id)")
            }
        case (.order(_, let ascending), .order(let order)):
            #expect(tiles.count == params.orderCount)
            #expect(Set(order) == Set(tiles.indices))
            let values = order.map { puzzle.rule.value(tiles[$0]) }
            #expect(values.allSatisfy { $0 != nil }, "missing value in \(puzzle.rule.id)")
            let numbers = values.compactMap { $0 }
            let sorted = ascending ? numbers : numbers.reversed()
            for i in 1..<sorted.count {
                #expect(sorted[i] >= sorted[i - 1] * 3, "\(puzzle.rule.id): \(sorted) not 3x apart")
                #expect(sorted[i] >= sorted[i - 1] * params.orderRatio - 1e-9)
            }
        default:
            Issue.record("Goal kind does not match rule kind for \(puzzle.rule.id)")
        }
    }

    @Test func catalogIsLargeAndUnique() {
        let items = PictureSelectCatalog.all
        #expect(items.count >= 100)
        #expect(Set(items.map(\.name)).count == items.count)
        #expect(Set(items.map(\.emoji)).count == items.count)
        for item in items {
            #expect(item.tags.isDisjoint(with: item.unsure), "\(item.name) is both sure and unsure")
            for value in [item.size, item.weight, item.speed].compactMap({ $0 }) {
                #expect(value > 0)
            }
            if !item.is(.animal) { #expect(item.legs == nil, "\(item.name) has legs") }
        }
    }

    @Test func thereAreEnoughRuleTemplates() {
        let rules = PictureSelectRules.all
        #expect(rules.count >= 20)
        #expect(Set(rules.map(\.id)).count == rules.count)
        #expect(rules.filter(\.isOrder).count >= 4)
        #expect(rules.filter { !$0.isOrder }.count >= 15)
        let combined = rules.filter(\.isCombined)
        #expect(combined.count >= 6)
        #expect(combined.allSatisfy { !$0.isOrder })
        let negated = rules.filter(\.isNegated)
        #expect(negated.count >= 4)
        #expect(negated.allSatisfy { $0.isCombined })
    }

    @Test func everyRuleCanGenerateAtEveryDifficulty() {
        for rule in PictureSelectRules.all {
            let matchCount = PictureSelectCatalog.all.filter { rule.matches($0) == true }.count
            let nonMatchCount = PictureSelectCatalog.all.filter { rule.matches($0) == false }.count
            if !rule.isOrder {
                #expect(matchCount >= 2, "\(rule.id) only has \(matchCount) matches")
                #expect(nonMatchCount >= 10, "\(rule.id) only has \(nonMatchCount) distractors")
            }
            for difficulty in Self.difficulties {
                for seed in 0..<20 {
                    var generator = rng(seed)
                    let puzzle = PictureSelectGenerator.make(rule: rule, difficulty: difficulty, rng: &generator)
                    #expect(puzzle.rule.id == rule.id)
                    validate(puzzle, difficulty: difficulty)
                }
            }
        }
    }

    @Test(arguments: difficulties)
    func randomPuzzlesSatisfyInvariants(difficulty: Double) {
        var ruleIDs = Set<String>()
        for seed in 0..<600 {
            var generator = rng(seed)
            let puzzle = PictureSelectGenerator.make(difficulty: difficulty, rng: &generator)
            ruleIDs.insert(puzzle.rule.id)
            validate(puzzle, difficulty: difficulty)
        }
        // "Not" rules only appear from tier 3; everything else at every tier.
        let expected = PictureSelectRules.all.filter { Tier(difficulty: difficulty) >= .three || !$0.isNegated }
        #expect(ruleIDs == Set(expected.map(\.id)), "not every eligible rule was picked")
    }

    @Test func combinedRulesAreAboutSeventyPercentOfTopTierFilterRounds() {
        var filters = 0, combined = 0, negated = 0
        for seed in 0..<1000 {
            var generator = rng(seed)
            let puzzle = PictureSelectGenerator.make(difficulty: 1, rng: &generator)
            guard !puzzle.rule.isOrder else { continue }
            filters += 1
            if puzzle.rule.isCombined { combined += 1 }
            if puzzle.rule.isNegated { negated += 1 }
        }
        let share = Double(combined) / Double(filters)
        #expect(share > 0.62 && share < 0.78, "combined share \(share)")
        let negatedShare = Double(negated) / Double(combined)
        #expect(negatedShare > 0.4 && negatedShare < 0.6, "negated share \(negatedShare)")
    }

    @Test func negatedRuleMatchesTheOpposite() {
        let rule = PictureSelectRules.all.first { $0.id == "animals-noFly" }!
        let dog = PictureSelectCatalog.all.first { $0.name == "dog" }!
        let eagle = PictureSelectCatalog.all.first { $0.name == "eagle" }!
        let plane = PictureSelectCatalog.all.first { $0.name == "plane" }!
        let chicken = PictureSelectCatalog.all.first { $0.name == "chicken" }!
        #expect(rule.matches(dog) == true)
        #expect(rule.matches(eagle) == false)
        #expect(rule.matches(plane) == false)
        #expect(rule.matches(chicken) == nil)  // whether it flies is debatable
    }

    @Test func combinedRuleDecoysSatisfyOneHalf() {
        let rule = PictureSelectRules.all.first { $0.id == "animals-fly" }!
        // A plane flies but isn't an animal; a dog is an animal that can't fly: both are clear non-matches.
        let plane = PictureSelectCatalog.all.first { $0.name == "plane" }!
        let dog = PictureSelectCatalog.all.first { $0.name == "dog" }!
        let chicken = PictureSelectCatalog.all.first { $0.name == "chicken" }!
        let eagle = PictureSelectCatalog.all.first { $0.name == "eagle" }!
        #expect(rule.matches(plane) == false)
        #expect(rule.matches(dog) == false)
        #expect(rule.matches(chicken) == nil)  // debatable: never a match or decoy
        #expect(rule.matches(eagle) == true)

        // At the top tier, decoys are drawn from both halves: flying non-animals and non-flying animals.
        var bothHalvesShown = 0
        for seed in 0..<200 {
            var generator = rng(seed)
            let puzzle = PictureSelectGenerator.make(rule: rule, difficulty: 1, rng: &generator)
            let flyingNonAnimal = puzzle.tiles.contains { !$0.is(.animal) && $0.is(.canFly) }
            let groundedAnimal = puzzle.tiles.contains { $0.is(.animal) && $0.has(.canFly) == false }
            if flyingNonAnimal && groundedAnimal { bothHalvesShown += 1 }
        }
        #expect(bothHalvesShown > 180)
    }

    @Test func generationIsDeterministic() {
        var a = rng(77)
        var b = rng(77)
        let first = PictureSelectGenerator.make(difficulty: 0.5, rng: &a)
        let second = PictureSelectGenerator.make(difficulty: 0.5, rng: &b)
        #expect(first.tiles == second.tiles)
        #expect(first.goal == second.goal)
    }

    @Test func hardSixLegRoundsIncludeTemptingDistractors() {
        let rule = PictureSelectRules.all.first { $0.id == "legs6" }!
        var eightLegged = 0
        for seed in 0..<200 {
            var generator = rng(seed)
            let puzzle = PictureSelectGenerator.make(rule: rule, difficulty: 1, rng: &generator)
            if puzzle.tiles.contains(where: { $0.legs == 8 }) { eightLegged += 1 }
        }
        #expect(eightLegged > 150)
    }

    @Test func tierTableMatchesSpec() {
        let tiers = Tier.allCases.map { PictureSelectGenerator.Parameters(difficulty: $0.difficulty) }
        // Tier 1 is the old top tier; every tier above is at least as hard on every axis.
        #expect(tiers.map(\.filterRows) == [4, 4, 5, 5, 6, 6])
        #expect(tiers.map(\.matches) == [2...4, 3...4, 3...5, 3...5, 4...6, 4...6])
        #expect(tiers.map(\.temptingShare) == [0.75, 0.85, 0.85, 0.9, 0.95, 1.0])
        #expect(tiers.map(\.orderCount) == [5, 5, 6, 6, 6, 7])
        #expect(tiers.allSatisfy { $0.orderRatio == 3 })
        #expect(tiers.map(\.combinedShare) == [0.4, 0.5, 0.5, 0.6, 0.6, 0.7])
        #expect(tiers.map(\.negatedShare) == [0, 0, 0.3, 0.4, 0.5, 0.5])
        for (lower, upper) in zip(tiers, tiers.dropFirst()) {
            #expect(upper.filterRows >= lower.filterRows)
            #expect(upper.matches.lowerBound >= lower.matches.lowerBound)
            #expect(upper.temptingShare >= lower.temptingShare)
            #expect(upper.orderCount >= lower.orderCount)
            #expect(upper.combinedShare >= lower.combinedShare)
        }
    }

    // MARK: Model

    private func puzzle(ruleID: String, seed: Int = 1, difficulty: Double = 0.35) -> PictureSelectPuzzle {
        let rule = PictureSelectRules.all.first { $0.id == ruleID }!
        var generator = rng(seed)
        return PictureSelectGenerator.make(rule: rule, difficulty: difficulty, rng: &generator)
    }

    @Test func tappingAllMatchesWins() {
        let p = puzzle(ruleID: "insects")
        guard case .filter(let matches) = p.goal else { Issue.record("wrong goal"); return }
        var model = PictureSelectModel(puzzle: p)
        for (i, tile) in matches.sorted().enumerated() {
            #expect(model.outcome == .playing)
            model.tap(tile)
            model.tap(tile)  // a repeat tap on a selected tile is ignored
            #expect(model.selected.count == i + 1)
        }
        #expect(model.outcome == .won)
    }

    @Test func tappingANonMatchLoses() {
        let p = puzzle(ruleID: "fruits")
        guard case .filter(let matches) = p.goal else { Issue.record("wrong goal"); return }
        var model = PictureSelectModel(puzzle: p)
        model.tap(matches.first!)
        let wrong = p.tiles.indices.first { !matches.contains($0) }!
        model.tap(wrong)
        #expect(model.outcome == .lost)
        #expect(model.wrongTile == wrong)
        model.tap(matches.sorted().last!)
        #expect(model.outcome == .lost)
    }

    @Test func tappingInOrderWins() {
        let p = puzzle(ruleID: "weight-up", difficulty: 1)
        guard case .order(let order) = p.goal else { Issue.record("wrong goal"); return }
        var model = PictureSelectModel(puzzle: p)
        for (i, tile) in order.enumerated() {
            model.tap(tile)
            #expect(model.orderNumber(of: tile) == i + 1)
        }
        #expect(model.outcome == .won)
    }

    @Test func tappingOutOfOrderLoses() {
        let p = puzzle(ruleID: "speed-down")
        guard case .order(let order) = p.goal else { Issue.record("wrong goal"); return }
        var model = PictureSelectModel(puzzle: p)
        model.tap(order[0])
        model.tap(order[0])  // ignored, already tapped
        #expect(model.outcome == .playing)
        model.tap(order[2])
        #expect(model.outcome == .lost)
        #expect(model.wrongTile == order[2])
    }
}
