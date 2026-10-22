import Testing
@testable import LoopingGame

struct SandwichTests {
    nonisolated static let difficulties: [Double] = [0.2, 0.36, 0.52, 0.68, 0.84, 1.0]

    private func puzzle(seed: UInt64, difficulty: Double) -> SandwichPuzzle {
        var rng = SeededRNG(seed: seed)
        return SandwichGenerator.make(difficulty: difficulty, rng: &rng)
    }

    private func building(seed: UInt64 = 3, difficulty: Double = 0.35) -> SandwichModel {
        var model = SandwichModel(puzzle: puzzle(seed: seed, difficulty: difficulty))
        while model.phase == .studying { model.step(dt: 1.0 / 120) }
        return model
    }

    // MARK: - Generator

    @Test func generatorIsDeterministic() {
        #expect(puzzle(seed: 7, difficulty: 1) == puzzle(seed: 7, difficulty: 1))
        #expect(puzzle(seed: 7, difficulty: 1) != puzzle(seed: 8, difficulty: 1))
    }

    @Test func tierTableMatchesSpec() {
        let rows = Tier.allCases.map { SandwichGenerator.settings(for: $0) }
        #expect(rows.map(\.layers) == [4, 5, 5, 6, 6, 6])
        #expect(rows.map(\.gridSize) == [6, 6, 9, 9, 9, 9])
        #expect(rows.map(\.repeats) == [false, false, true, true, true, true])
        #expect(rows.map(\.studyDuration) == [4.5, 4.5, 5, 5.5, 5, 4.5])
        #expect(Self.difficulties.map { Tier(difficulty: $0) } == Tier.allCases)
    }

    /// Each tier asks for more: more fillings, a bigger grid, repeats, or less time to study.
    @Test func tiersGetHarder() {
        let rows = Tier.allCases.map { SandwichGenerator.settings(for: $0) }
        for (easier, harder) in zip(rows, rows.dropFirst()) {
            #expect(harder.layers >= easier.layers)
            #expect(harder.gridSize >= easier.gridSize)
            #expect(harder.layers > easier.layers || harder.gridSize > easier.gridSize
                || (harder.repeats && !easier.repeats) || harder.studyDuration < easier.studyDuration)
        }
    }

    /// The study phase runs on the game's clock (it can be cut short), so it must leave 3s of the
    /// reward; with a brisk 0.6s per tap the whole win still comes in under the reward.
    @Test func winFitsInTheReward() {
        let reward = SandwichGame.descriptor.reward
        for tier in Tier.allCases {
            let settings = SandwichGenerator.settings(for: tier)
            #expect(settings.studyDuration <= reward - 3)
            #expect(settings.studyDuration + Double(settings.layers) * 0.6 <= reward - 1)
        }
    }

    @Test(arguments: difficulties)
    func generatorInvariants(difficulty: Double) {
        let settings = SandwichGenerator.settings(difficulty: difficulty)
        for seed in UInt64(0)..<500 {
            let p = puzzle(seed: seed, difficulty: difficulty)
            #expect(p.layers.count == settings.layers)
            #expect(p.grid.count == settings.gridSize)
            #expect(p.grid.count % SandwichPuzzle.columns == 0)
            #expect(Set(p.grid).count == p.grid.count, "each ingredient appears once in the grid")
            #expect(p.layers.allSatisfy { p.grid.contains($0) }, "every filling can be tapped")
            for i in 1..<p.layers.count {
                #expect(p.layers[i] != p.layers[i - 1], "never the same filling twice in a row")
            }
            if !settings.repeats {
                #expect(Set(p.layers).count == p.layers.count)
            }
        }
    }

    @Test func gridSizesFitTheIngredientList() {
        for tier in Tier.allCases {
            #expect(SandwichGenerator.settings(for: tier).gridSize <= SandwichIngredient.allCases.count)
        }
    }

    // MARK: - Model

    @Test func studyPhaseEndsOnItsOwnOrEarly() {
        var model = SandwichModel(puzzle: puzzle(seed: 1, difficulty: 0.35))
        model.tap(model.puzzle.layers[0])
        #expect(model.built.isEmpty, "taps are ignored while studying")
        model.step(dt: model.puzzle.studyDuration / 2)
        #expect(model.phase == .studying)
        #expect(abs(model.studyRemainingFraction - 0.5) < 0.01)
        model.startEarly()
        #expect(model.phase == .building)
        #expect(building().phase == .building)
    }

    @Test(arguments: difficulties)
    func buildingInOrderWins(difficulty: Double) {
        var model = building(difficulty: difficulty)
        for layer in model.puzzle.layers {
            #expect(model.outcome == .playing)
            model.tap(layer)
        }
        #expect(model.outcome == .won)
        #expect(model.built == model.puzzle.layers)
    }

    @Test func wrongIngredientLoses() {
        var model = building()
        model.tap(model.puzzle.layers[0])
        let wrong = model.puzzle.grid.first { $0 != model.puzzle.layers[1] }!
        model.tap(wrong)
        #expect(model.outcome == .lost)
        #expect(model.wrong == wrong)
        model.tap(model.puzzle.layers[1])
        #expect(model.built.count == 1)
    }
}
