import Testing
@testable import LoopingGame

struct LedgesTests {
    nonisolated static let tiers = Tier.allCases

    private func puzzle(seed: UInt64, tier: Tier) -> LedgesPuzzle {
        var rng = SeededRNG(seed: seed)
        return LedgesGenerator.make(difficulty: tier.difficulty, rng: &rng)
    }

    /// Steps the clock at 120 Hz until `time` or the round ends.
    private func advance(_ model: inout LedgesModel, to time: Double) {
        var steps = 0
        while model.time < time, model.outcome == .playing, steps < 5_000 {
            model.step(dt: 1.0 / 120)
            steps += 1
        }
    }

    /// Moves your column to `target`, one level per tap.
    private func moveTo(_ model: inout LedgesModel, _ target: Int) {
        for _ in 0..<10 where model.level != target {
            model.move(target > model.level ? 1 : -1)
        }
    }

    // MARK: - Generator

    @Test func tierTableGetsHarder() {
        let rows = Tier.allCases.map { LedgesGenerator.settings(for: $0) }
        #expect(rows.map(\.leadIn) == [1.3, 1.0, 0.5, 0.5, 0.5, 0.5], "longer to get oriented on tiers 1 and 2")
        for (easier, harder) in zip(rows, rows.dropFirst()) {
            #expect(harder.columnTime < easier.columnTime)
            #expect(harder.columns >= easier.columns)
            #expect(harder.levels >= easier.levels)
            #expect(harder.maxStep >= easier.maxStep)
        }
        #expect(rows.allSatisfy { $0.maxStep == 2 }, "a column is never more than 2 levels from the next")
    }

    @Test(arguments: tiers)
    func puzzlesAreWellFormed(tier: Tier) {
        let settings = LedgesGenerator.settings(for: tier)
        var changes = 0
        for seed in UInt64(0)..<200 {
            let p = puzzle(seed: seed, tier: tier)
            let free = LedgesTuning.freeEdges
            #expect(p.heights.count == settings.columns + free && p.levels == settings.levels)
            #expect(p.heights.allSatisfy { (0..<p.levels).contains($0) })
            #expect(p.heights.prefix(free + 1).allSatisfy { $0 == p.heights[0] }, "a level lead-up")
            #expect(p.heights[free + 1] != p.heights[free], "the first edge after the lead-up needs a move")
            for (a, b) in zip(p.heights.dropFirst(free), p.heights.dropFirst(free + 1)) {
                #expect(abs(b - a) <= settings.maxStep)
                if a != b { changes += 1 }
            }
        }
        #expect(changes > 200 * (settings.columns - 1) * 7 / 10, "most edges need a move")
    }

    @Test func onlyTheTopTiersFork() {
        #expect(Tier.allCases.map { LedgesGenerator.settings(for: $0).fork } == [false, false, false, true, true, true])
        #expect(Tier.allCases.map { LedgesView.visibleColumns(for: puzzle(seed: 1, tier: $0)) } == [2.4, 2.4, 2.4, 3, 3, 3])
    }

    @Test(arguments: [Tier.four, .five, .six])
    func forksSplitIntoALaneThatGoesOnAndADeadEnd(tier: Tier) {
        let settings = LedgesGenerator.settings(for: tier)
        var upperDeadEnds = 0
        for seed in UInt64(0)..<200 {
            let p = puzzle(seed: seed, tier: tier)
            guard let fork = p.fork else {
                Issue.record("no fork, seed \(seed)")
                continue
            }
            let count = p.heights.count
            #expect(fork.column >= max(LedgesTuning.freeEdges + 3, count / 2), "in the second half, seed \(seed)")
            #expect(fork.wallColumn <= count - 2, "a normal column after the lanes, seed \(seed)")
            #expect(fork.lowerTop < fork.upperBottom - 1, "a gap between the lanes")
            let before = p.heights[fork.column - 1]
            #expect(before > fork.lowerTop && before < fork.upperBottom, "the column before the split is between the lanes")
            for index in fork.column...fork.wallColumn {
                #expect(p.levelRange(of: index).contains(p.heights[index]), "the route stays in its lane, seed \(seed)")
                #expect(!p.levelRange(of: index, dead: true).contains(p.heights[index]))
            }
            #expect(p.levelRange(of: fork.wallColumn).contains(p.heights[fork.wallColumn + 1]),
                    "the column after the lane is in reach from inside it, seed \(seed)")
            #expect(p.levelRange(of: fork.wallColumn + 1) == 0...(p.levels - 1), "then every level again")
            #expect(p.levelRange(of: fork.column, dead: true).contains(fork.deadHeight))
            #expect(abs(fork.deadHeight - before) <= settings.maxStep && abs(p.heights[fork.column] - before) <= settings.maxStep,
                    "both lanes are in reach")
            if fork.deadIsUpper { upperDeadEnds += 1 }
        }
        #expect(upperDeadEnds > 60 && upperDeadEnds < 140, "either lane can be the dead end")
    }

    @Test(arguments: [Tier.four, .six])
    func takingTheDeadEndCrashesIntoTheWall(tier: Tier) {
        for seed in UInt64(0)..<50 {
            let p = puzzle(seed: seed, tier: tier)
            guard let fork = p.fork else { continue }
            var model = LedgesModel(puzzle: p)
            while model.outcome == .playing, model.column < fork.column {
                let target = model.column + 1 == fork.column ? fork.deadHeight : p.heights[model.column + 1]
                moveTo(&model, target)
                advance(&model, to: p.edgeTime(after: model.column) + 0.001)
            }
            #expect(model.onDeadEnd && model.column == fork.column && model.level == fork.deadHeight, "seed \(seed)")
            // The dead-end lane's column can't leave its lane.
            for _ in 0..<6 { model.move(fork.deadIsUpper ? -1 : 1) }
            #expect(p.levelRange(of: fork.column, dead: true).contains(model.level))
            advance(&model, to: 20)
            #expect(model.outcome == .lost && model.crashedEdge == fork.column, "the wall, seed \(seed)")
        }
    }

    @Test func aHeightInNeitherLaneCrashesAtTheSplit() {
        let fork = LedgesFork(column: 2, deadHeight: 5, deadIsUpper: true, lowerTop: 1, upperBottom: 4)
        let p = LedgesPuzzle(heights: [2, 3, 1, 0, 1, 3], levels: 6, columnTime: 0.5, fork: fork)
        var model = LedgesModel(puzzle: p)
        moveTo(&model, 3)
        advance(&model, to: p.edgeTime(after: 0) + 0.01)
        #expect(model.column == 1)
        advance(&model, to: p.edgeTime(after: 1) + 0.01)
        #expect(model.outcome == .lost && model.crashedEdge == 1, "3 is between the lanes")

        // The low lane clamps to its levels, then the course opens up again.
        var live = LedgesModel(puzzle: p)
        moveTo(&live, 3)
        advance(&live, to: p.edgeTime(after: 0) + 0.01)
        moveTo(&live, 1)
        advance(&live, to: p.edgeTime(after: 1) + 0.01)
        #expect(live.column == 2 && !live.onDeadEnd)
        let up = live.move(1)
        #expect(!up, "the low lane tops out at level 1")
        moveTo(&live, 0)
        advance(&live, to: p.edgeTime(after: 2) + 0.01)
        moveTo(&live, 1)
        advance(&live, to: p.edgeTime(after: 3) + 0.01)
        #expect(live.column == 4)
        moveTo(&live, 3)
        #expect(live.level == 3, "past the wall, every level again")
        advance(&live, to: p.finishTime + 0.01)
        #expect(live.outcome == .won)
        #expect(live.drawnHeight(of: 2, dead: true) == 5, "the other lane stays where it was")
    }

    @Test func roundFitsInsideTheReward() {
        for tier in Tier.allCases {
            let p = puzzle(seed: 1, tier: tier)
            #expect(p.finishTime <= LedgesGame.descriptor.reward - 3 + 1e-9, "tier \(tier.rawValue): \(p.finishTime)s")
        }
    }

    @Test func generatorIsDeterministic() {
        #expect(puzzle(seed: 4, tier: .four) == puzzle(seed: 4, tier: .four))
        let layouts = Set((0..<50 as Range<UInt64>).map { puzzle(seed: $0, tier: .four).heights })
        #expect(layouts.count > 45)
    }

    // MARK: - Model

    @Test(arguments: tiers)
    func aPlayerWhoLinesUpEachEdgeWins(tier: Tier) {
        for seed in UInt64(0)..<100 {
            var model = LedgesModel(puzzle: puzzle(seed: seed, tier: tier))
            while model.outcome == .playing, model.column < model.lastColumn {
                // Line up the next column right after stepping across, then wait for the edge.
                moveTo(&model, model.puzzle.heights[model.column + 1])
                advance(&model, to: model.puzzle.edgeTime(after: model.column) + 0.001)
            }
            advance(&model, to: model.puzzle.finishTime + 0.01)
            #expect(model.outcome == .won, "seed \(seed)")
            #expect(model.leftHeights == Array(model.puzzle.heights.dropFirst()))
        }
    }

    @Test(arguments: tiers)
    func standingStillCrashesAtTheFirstEdgeAfterTheLeadUp(tier: Tier) {
        var model = LedgesModel(puzzle: puzzle(seed: 3, tier: tier))
        advance(&model, to: 10)
        #expect(model.outcome == .lost)
        #expect(model.crashedEdge == LedgesTuning.freeEdges, "the lead-up needs nothing")
        #expect(model.time >= model.puzzle.edgeTime(after: LedgesTuning.freeEdges))
    }

    @Test func movingIsClampedAndStopsWhenTheRoundEnds() {
        let p = LedgesPuzzle(heights: [1, 0, 2], levels: 3, columnTime: 0.5)
        var model = LedgesModel(puzzle: p)
        let down = model.move(-1)
        #expect(down && model.level == 0)
        let belowBottom = model.move(-1)
        #expect(!belowBottom, "already at the bottom")
        advance(&model, to: p.edgeTime(after: 0) + 0.01)
        #expect(model.column == 1)
        let up1 = model.move(1), up2 = model.move(1)
        #expect(up1 && up2 && model.level == 2)
        let aboveTop = model.move(1)
        #expect(!aboveTop, "already at the top")
        advance(&model, to: p.finishTime + 0.01)
        #expect(model.outcome == .won)
        let afterRound = model.move(-1)
        #expect(!afterRound, "no moves after the round")
    }

    @Test func theWrongHeightCrashesAtTheEdge() {
        let p = LedgesPuzzle(heights: [1, 2, 2], levels: 4, columnTime: 0.5)
        var model = LedgesModel(puzzle: p)
        model.move(1)
        model.move(1)  // one too high
        advance(&model, to: p.edgeTime(after: 0) - 0.01)
        #expect(model.outcome == .playing, "fine until the edge arrives")
        advance(&model, to: p.edgeTime(after: 0) + 0.01)
        #expect(model.outcome == .lost && model.crashedEdge == 0)
    }

    @Test func yourPlatformSlidesToItsNewLevel() {
        let p = LedgesPuzzle(heights: [1, 2], levels: 4, columnTime: 0.5)
        var model = LedgesModel(puzzle: p)
        model.move(1)
        #expect(model.drawnHeight(of: 0) == 1)
        model.step(dt: LedgesTuning.moveTime / 2)
        #expect(abs(model.drawnHeight(of: 0) - 1.5) < 1e-9)
        model.step(dt: LedgesTuning.moveTime)
        #expect(model.drawnHeight(of: 0) == 2)
        #expect(model.drawnHeight(of: 1) == 2, "columns ahead are fixed")
    }
}
