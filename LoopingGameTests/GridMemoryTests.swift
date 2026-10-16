import Testing
@testable import LoopingGame

struct GridMemoryTests {
    nonisolated static let difficulties: [Double] = [0, 0.35, 0.55, 0.75, 1]

    private func puzzle(seed: UInt64, difficulty: Double) -> GridMemoryPuzzle {
        var rng = SeededRNG(seed: seed)
        return GridMemoryGenerator.make(difficulty: difficulty, rng: &rng)
    }

    private func recalling(seed: UInt64 = 3, difficulty: Double = 0.35) -> GridMemoryModel {
        var model = GridMemoryModel(puzzle: puzzle(seed: seed, difficulty: difficulty))
        while model.phase == .studying { model.step(dt: 1.0 / 120) }
        return model
    }

    /// A tile that was never lit.
    private func unlitTile(_ model: GridMemoryModel) -> Int {
        (0..<model.puzzle.cellCount).first(where: { !model.puzzle.lit.contains($0) })!
    }

    // MARK: - Generator

    @Test func generatorIsDeterministic() {
        #expect(puzzle(seed: 7, difficulty: 1) == puzzle(seed: 7, difficulty: 1))
        #expect(puzzle(seed: 7, difficulty: 0.35) == puzzle(seed: 7, difficulty: 0.35))
        let others = (8..<20 as Range<UInt64>).map { puzzle(seed: $0, difficulty: 1) }
        #expect(others.contains { $0 != puzzle(seed: 7, difficulty: 1) })
    }

    @Test func tierTableMatchesSpec() {
        let rows = Tier.allCases.map { GridMemoryGenerator.settings(for: $0) }
        #expect(rows.map(\.size) == [4, 4, 5, 5])
        #expect(rows.map(\.litCount) == [4, 5, 7, 9])
        #expect(rows.map(\.maxPerLine) == [2, 2, 3, 3])
        #expect(rows.map(\.studyDuration) == [1.6, 1.4, 1.5, 1.5])
        for row in rows {
            #expect(row.size <= GridMemoryGenerator.maxSize)
            #expect(row.maxPerLine < row.size, "a full row or column is never possible")
            #expect(row.litCount <= row.maxPerLine * row.size, "the line limit leaves room for every tile")
        }
    }

    @Test(arguments: difficulties)
    func generatorInvariants(difficulty: Double) {
        let settings = GridMemoryGenerator.settings(difficulty: difficulty)
        for seed in UInt64(0)..<500 {
            let p = puzzle(seed: seed, difficulty: difficulty)
            #expect(p.size == settings.size)
            #expect(p.studyDuration == settings.studyDuration)
            #expect(p.lit.count == settings.litCount)
            #expect(Set(p.lit).count == p.lit.count, "lit tiles are unique")
            #expect(p.lit == p.lit.sorted())
            #expect(p.lit.allSatisfy { (0..<p.cellCount).contains($0) }, "lit tiles are inside the grid")
            for line in 0..<p.size {
                #expect(p.lit.filter { p.row(of: $0) == line }.count <= settings.maxPerLine)
                #expect(p.lit.filter { p.column(of: $0) == line }.count <= settings.maxPerLine)
            }
        }
    }

    @Test func layoutsVaryAcrossSeeds() {
        let layouts = Set((0..<200 as Range<UInt64>).map { puzzle(seed: $0, difficulty: 0.35).lit })
        #expect(layouts.count > 120)
        // Every tile gets lit by some seed.
        let used = Set(layouts.flatMap { $0 })
        #expect(used.count == 16)
    }

    // MARK: - Model

    @Test func patternIsHiddenUntilTheClockStarts() {
        var model = GridMemoryModel(puzzle: puzzle(seed: 1, difficulty: 0.35))
        let lit = model.puzzle.lit[0]
        #expect(!model.isPatternVisible)
        #expect(model.state(of: lit) == .hidden)
        model.step(dt: 1.0 / 120)
        #expect(model.isPatternVisible)
        #expect(model.state(of: lit) == .lit)
        #expect(model.state(of: unlitTile(model)) == .hidden)
    }

    @Test func studyPhaseLastsTheStudyDuration() {
        var model = GridMemoryModel(puzzle: puzzle(seed: 1, difficulty: 0.35))
        #expect(model.studyRemainingFraction == 1)
        model.step(dt: model.puzzle.studyDuration / 2)
        #expect(model.phase == .studying)
        #expect(abs(model.studyRemainingFraction - 0.5) < 0.01)
        while model.phase == .studying { model.step(dt: 1.0 / 120) }
        #expect(model.phase == .recall)
        #expect(abs(model.elapsed - model.puzzle.studyDuration) < 0.02)
        #expect(model.studyRemainingFraction == 0)
        #expect(!model.isPatternVisible)
        #expect(model.puzzle.lit.allSatisfy { model.state(of: $0) == .hidden })
        // Further steps do nothing.
        model.step(dt: 5)
        #expect(model.phase == .recall)
        #expect(model.outcome == .playing)
    }

    @Test func tapsAreIgnoredWhileStudying() {
        var model = GridMemoryModel(puzzle: puzzle(seed: 2, difficulty: 0.35))
        #expect(model.tap(model.puzzle.lit[0]) == .ignored)
        model.step(dt: 0.1)
        #expect(model.tap(model.puzzle.lit[0]) == .ignored)
        #expect(model.tap(unlitTile(model)) == .ignored)
        #expect(model.found.isEmpty)
        #expect(model.outcome == .playing)
    }

    @Test(arguments: difficulties)
    func tappingEveryLitTileWinsInAnyOrder(difficulty: Double) {
        for seed in UInt64(0)..<20 {
            let base = recalling(seed: seed, difficulty: difficulty)
            let orders: [[Int]] = [base.puzzle.lit, base.puzzle.lit.reversed(), base.puzzle.lit.sorted { ($0 * 7) % 11 < ($1 * 7) % 11 }]
            for order in orders {
                var model = base
                for (count, index) in order.enumerated() {
                    #expect(model.outcome == .playing)
                    #expect(model.tap(index) == .found)
                    #expect(model.found.count == count + 1)
                    #expect(model.state(of: index) == .found)
                }
                #expect(model.outcome == .won)
                #expect(model.remainingCount == 0)
            }
        }
    }

    @Test func aWrongTapLosesAndRevealsTheMissedTiles() {
        var model = recalling()
        let first = model.puzzle.lit[0]
        model.tap(first)
        let wrong = unlitTile(model)
        #expect(model.tap(wrong) == .wrong)
        #expect(model.outcome == .lost)
        #expect(model.wrongTile == wrong)
        #expect(model.state(of: wrong) == .wrong)
        #expect(model.state(of: first) == .found)
        for index in model.puzzle.lit.dropFirst() {
            #expect(model.state(of: index) == .missed)
        }
        // The round is over: nothing else counts.
        #expect(model.tap(model.puzzle.lit[1]) == .ignored)
        #expect(model.found == [first])
        #expect(model.outcome == .lost)
    }

    @Test func tappingAFoundTileAgainIsHarmless() {
        var model = recalling()
        let lit = model.puzzle.lit
        #expect(model.tap(lit[0]) == .found)
        #expect(model.tap(lit[0]) == .repeated)
        #expect(model.tap(lit[0]) == .repeated)
        #expect(model.found.count == 1)
        #expect(model.outcome == .playing)
        for index in lit.dropFirst() { model.tap(index) }
        #expect(model.outcome == .won)
        #expect(model.tap(lit[0]) == .ignored)
        #expect(model.outcome == .won)
    }

    @Test func tapsOffTheGridAreIgnored() {
        var model = recalling()
        #expect(model.tap(-1) == .ignored)
        #expect(model.tap(model.puzzle.cellCount) == .ignored)
        #expect(model.outcome == .playing)
    }
}
