import Testing
@testable import LoopingGame

struct GridMemoryTests {
    nonisolated static let difficulties: [Double] = [0.2, 0.36, 0.52, 0.68, 0.84, 1.0]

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
        #expect(rows.map(\.size) == [5, 5, 5, 5, 6, 6])
        #expect(rows.map(\.litCount) == [7, 8, 7, 8, 9, 10])
        #expect(rows.map(\.decoyCount) == [0, 0, 3, 4, 4, 5])
        #expect(rows.map(\.maxPerLine) == [3, 3, 3, 3, 3, 3])
        #expect(rows.map(\.studyDuration) == [1.5, 1.6, 1.8, 1.9, 2.0, 2.0])
        for row in rows {
            #expect(row.size <= GridMemoryGenerator.maxSize)
            #expect(row.maxPerLine < row.size, "a full row or column is never possible")
            #expect(row.litCount <= row.maxPerLine * row.size, "the line limit leaves room for every tile")
            #expect(row.litCount + row.decoyCount < row.size * row.size)
        }
        // Steadily harder: the shown tiles (lit plus decoys) never drop from one tier to the next.
        for (lower, upper) in zip(rows, rows.dropFirst()) {
            #expect(upper.litCount + upper.decoyCount >= lower.litCount + lower.decoyCount)
            #expect(upper.size >= lower.size)
        }
    }

    @Test func aWinFitsInsideTheReward() {
        // The study time, then a steady 0.45s per lit tile, must beat the reward at every tier.
        let reward = GridMemoryGame.descriptor.reward
        for tier in Tier.allCases {
            let row = GridMemoryGenerator.settings(for: tier)
            #expect(row.studyDuration + Double(row.litCount) * 0.45 < reward - 2, "tier \(tier.rawValue)")
        }
    }

    @Test(arguments: difficulties)
    func generatorInvariants(difficulty: Double) {
        let settings = GridMemoryGenerator.settings(difficulty: difficulty)
        for seed in UInt64(0)..<200 {
            let p = puzzle(seed: seed, difficulty: difficulty)
            #expect(p.size == settings.size)
            #expect(p.decoys.count == settings.decoyCount)
            #expect(Set(p.decoys).count == p.decoys.count, "decoys are unique")
            #expect(p.decoys == p.decoys.sorted())
            #expect(Set(p.decoys).isDisjoint(with: p.lit), "a decoy is never lit")
            #expect(p.decoys.allSatisfy { (0..<p.cellCount).contains($0) })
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
        #expect(used.count == 25)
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

    @Test func startingEarlyEndsTheStudyPhase() {
        var model = GridMemoryModel(puzzle: puzzle(seed: 3, difficulty: 0.35))
        // Not before the tiles have been shown (the run's Ready beat).
        model.startEarly()
        #expect(model.phase == .studying)
        model.step(dt: 0.3)
        model.startEarly()
        #expect(model.phase == .recall)
        #expect(!model.isPatternVisible)
        #expect(model.puzzle.lit.allSatisfy { model.state(of: $0) == .hidden })
        #expect(model.tap(model.puzzle.lit[0]) == .found)
        // The study clock no longer matters.
        model.step(dt: model.puzzle.studyDuration)
        #expect(model.phase == .recall)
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

    @Test func decoysShowWhileStudyingAndLoseWhenTapped() {
        var model = GridMemoryModel(puzzle: puzzle(seed: 4, difficulty: 1))
        #expect(model.hasDecoys)
        let decoy = model.puzzle.decoys[0]
        #expect(model.state(of: decoy) == .hidden)  // nothing shows before the clock starts
        model.step(dt: 1.0 / 120)
        #expect(model.state(of: decoy) == .decoy)
        #expect(model.state(of: model.puzzle.lit[0]) == .lit)
        while model.phase == .studying { model.step(dt: 1.0 / 120) }
        #expect(model.state(of: decoy) == .hidden)
        model.tap(model.puzzle.lit[0])
        #expect(model.tap(decoy) == .wrong)
        #expect(model.outcome == .lost)
        #expect(model.state(of: decoy) == .wrong)
    }

    @Test func roundsWithDecoysStillWinOnTheLitTilesAlone() {
        var model = recalling(seed: 9, difficulty: 1)
        for index in model.puzzle.lit { #expect(model.tap(index) == .found) }
        #expect(model.outcome == .won)
        #expect(!recalling(seed: 9, difficulty: Tier.two.difficulty).hasDecoys)
    }

    @Test func tapsOffTheGridAreIgnored() {
        var model = recalling()
        #expect(model.tap(-1) == .ignored)
        #expect(model.tap(model.puzzle.cellCount) == .ignored)
        #expect(model.outcome == .playing)
    }
}
