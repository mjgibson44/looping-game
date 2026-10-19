import Testing
@testable import LoopingGame

struct StackerTests {
    private func puzzle(difficulty: Double = 0.35, seed: UInt64 = 1) -> StackerPuzzle {
        var rng = SeededRNG(seed: seed)
        return StackerGenerator.make(difficulty: difficulty, rng: &rng)
    }

    /// Glides the block in small steps until it sits squarely on `left`, so a drop locks exactly there.
    private func move(_ model: inout StackerModel, toLeft left: Int) {
        for _ in 0..<5000 where !(abs(model.position - Double(left)) < 0.06) {
            model.step(dt: 1.0 / 240)
        }
        #expect(model.current.left == left)
    }

    @Test func blockJumpsOneCellPerStepInterval() {
        var model = StackerModel(puzzle: puzzle())
        let interval = model.puzzle.stepInterval(row: 0)
        let start = model.current.left
        model.step(dt: interval * 0.45)
        #expect(model.current.left == start)  // no partial movement
        model.step(dt: interval * 0.1)
        #expect(abs(model.current.left - start) == 1)
        model.step(dt: interval * 0.9)
        #expect(abs(model.current.left - start) == 1)
    }

    @Test func dropLocksExactlyTheDrawnCell() {
        var model = StackerModel(puzzle: puzzle())
        let interval = model.puzzle.stepInterval(row: 0)
        for fraction in stride(from: 0.0, to: 6.0, by: 0.07) {
            var copy = model
            copy.step(dt: interval * fraction)
            let drawn = copy.current.left
            copy.drop()
            #expect(copy.placed[0].left == drawn)
        }
        model.drop()
    }

    @Test func generatorInvariantsAcrossSeeds() {
        for seed in 0..<600 {
            let difficulty = Double(seed % 11) / 10
            let p = puzzle(difficulty: difficulty, seed: UInt64(seed))
            #expect(p.startsFromLeft.count == StackerPuzzle.rows)
            for row in 0..<StackerPuzzle.rows {
                let interval = p.stepInterval(row: row)
                #expect(interval >= p.minStepInterval)
                #expect(interval <= 0.21)
                if row > 0 { #expect(interval <= p.stepInterval(row: row - 1)) }
            }
        }
    }

    @Test func generatorIsDeterministic() {
        #expect(puzzle(seed: 42) == puzzle(seed: 42))
    }

    @Test func harderIsFaster() {
        let easy = puzzle(difficulty: 0)
        let hard = puzzle(difficulty: 1)
        for row in 0..<StackerPuzzle.rows {
            #expect(hard.stepInterval(row: row) < easy.stepInterval(row: row))
        }
    }

    @Test func schedulePerTier() {
        let ones = Array(repeating: 1, count: 10)
        let expected: [[Int]] = [
            [3, 3, 3, 2, 2, 2, 1, 1, 1, 1], [3, 3, 2, 2, 2, 1, 1, 1, 1, 1], [2, 2, 2, 1, 1, 1, 1, 1, 1, 1],
            ones, ones, ones,
        ]
        #expect(Tier.allCases.map { puzzle(difficulty: $0.difficulty).widthSchedule } == expected)
    }

    @Test func speedPerTier() {
        let expected: [(Tier, Double, Double)] = [
            (.one, 0.21, 0.965), (.two, 0.18, 0.965), (.three, 0.16, 0.963),
            (.four, 0.145, 0.963), (.five, 0.13, 0.96), (.six, 0.115, 0.955),
        ]
        #expect(expected.map(\.0) == Tier.allCases)
        for (tier, base, speedup) in expected {
            let p = puzzle(difficulty: tier.difficulty)
            #expect(p.baseStepInterval == base)
            #expect(p.rowSpeedup == speedup)
        }
    }

    @Test func everyRowGetsFasterTierByTier() {
        let puzzles = Tier.allCases.map { puzzle(difficulty: $0.difficulty) }
        for (easier, harder) in zip(puzzles, puzzles.dropFirst()) {
            for row in 0..<StackerPuzzle.rows {
                #expect(harder.stepInterval(row: row) < easier.stepInterval(row: row))
                #expect(harder.scheduledWidth(row: row) <= easier.scheduledWidth(row: row))
            }
        }
    }

    /// A perfect stack at the best column, each row dropped the moment it lines up. That's the game's
    /// own pace (the block has to travel there), so even the slowest seed must leave 3s of the reward.
    @Test(arguments: Tier.allCases)
    func scriptedPerfectWinFitsInTheReward(tier: Tier) {
        let dt = 1.0 / 120
        var slowest = 0.0
        for seed in UInt64(0)..<150 {
            let p = puzzle(difficulty: tier.difficulty, seed: seed)
            var best = Double.infinity
            for left in 0...(StackerPuzzle.columns - 3) {
                var model = StackerModel(puzzle: p)
                var time = 0.0
                var steps = 0
                while model.outcome == .playing && steps < 20_000 {
                    if model.current.left == left {
                        model.drop()
                    } else {
                        model.step(dt: dt)
                        time += dt
                    }
                    steps += 1
                }
                #expect(model.outcome == .won)
                #expect(model.earnedBonus == StackerModel.perfectBonus)
                best = min(best, time)
            }
            slowest = max(slowest, best)
        }
        print("Stacker tier \(tier.rawValue) slowest perfect win \(slowest)s")
        #expect(slowest <= StackerGame.descriptor.reward - 3)
    }

    // MARK: - Perfect bonus

    @Test func perfectRunEarnsTheBonus() {
        var model = StackerModel(puzzle: puzzle())
        for _ in 0..<StackerPuzzle.rows {
            #expect(model.isPerfect)
            #expect(model.earnedBonus == 0)
            move(&model, toLeft: 4)
            model.drop()
        }
        #expect(model.outcome == .won)
        #expect(model.isPerfect)
        #expect(model.earnedBonus == StackerModel.perfectBonus)
    }

    @Test func anyTrimLosesTheBonusButCanStillWin() {
        var model = StackerModel(puzzle: puzzle())
        move(&model, toLeft: 3)
        model.drop()
        move(&model, toLeft: 4)
        model.drop()  // trims one cell
        #expect(!model.isPerfect)
        for _ in 2..<StackerPuzzle.rows {
            move(&model, toLeft: 4)
            model.drop()
        }
        #expect(model.outcome == .won)
        #expect(model.earnedBonus == 0)
    }

    @Test func narrowingByScheduleIsStillPerfect() {
        // The schedule shrinking the block is not a trim.
        var model = StackerModel(puzzle: puzzle())
        for _ in 0..<4 {
            move(&model, toLeft: 0)
            model.drop()
        }
        #expect(model.current.width == 2)
        #expect(model.isPerfect)
    }

    @Test func perfectStackWinsOnEveryTier() {
        for tier in Tier.allCases {
            var model = StackerModel(puzzle: puzzle(difficulty: tier.difficulty))
            for _ in 0..<StackerPuzzle.rows {
                move(&model, toLeft: 4)
                #expect(model.drop()?.trimmed == 0)
            }
            #expect(model.outcome == .won)
        }
    }

    @Test func blockBouncesBetweenEdges() {
        var model = StackerModel(puzzle: puzzle())
        var seen = Set<Int>()
        for _ in 0..<4000 {
            model.step(dt: 1.0 / 120)
            #expect(model.position >= 0)
            #expect(model.position <= Double(StackerPuzzle.columns - model.width))
            seen.insert(Int(model.position.rounded()))
        }
        #expect(seen == Set(0...(StackerPuzzle.columns - 3)))
    }

    @Test func perfectStackFollowsScheduleAndWins() {
        var model = StackerModel(puzzle: puzzle())
        var widths: [Int] = []
        for _ in 0..<StackerPuzzle.rows {
            widths.append(model.current.width)
            move(&model, toLeft: 4)
            let result = model.drop()
            #expect(result?.trimmed == 0)
        }
        #expect(widths == model.puzzle.widthSchedule)
        #expect(model.outcome == .won)
        #expect(model.placed.count == StackerPuzzle.rows)
    }

    @Test func trimmingNarrowsTheNextRow() {
        var model = StackerModel(puzzle: puzzle())
        move(&model, toLeft: 3)
        model.drop()  // row 0: 3..5
        move(&model, toLeft: 4)
        let result = model.drop()  // row 1: 4..6 → keeps 4..5
        #expect(result == StackerModel.DropResult(kept: 2, trimmed: 1))
        #expect(model.placed[1] == StackerModel.Segment(left: 4, width: 2))
        #expect(model.trimmed.map(\.column) == [6])
        // Row 2 is scheduled 3 wide but capped to the 2 that overlapped.
        #expect(model.current.width == 2)

        move(&model, toLeft: 5)
        model.drop()  // row 2: 5..6 → keeps 5
        #expect(model.placed[2] == StackerModel.Segment(left: 5, width: 1))
        #expect(model.current.width == 1)  // stays 1 for the rest of the game
    }

    @Test func widthDropsToScheduleEvenWithPerfectPlay() {
        var model = StackerModel(puzzle: puzzle())
        for _ in 0..<3 {
            move(&model, toLeft: 2)
            model.drop()
        }
        #expect(model.current.width == 2)
        for _ in 0..<3 {
            move(&model, toLeft: 2)
            model.drop()
        }
        #expect(model.current.width == 1)
    }

    @Test func missingEntirelyLoses() {
        var model = StackerModel(puzzle: puzzle())
        move(&model, toLeft: 0)
        model.drop()  // 0..2
        move(&model, toLeft: 7)
        let result = model.drop()  // 7..9, no overlap
        #expect(result == StackerModel.DropResult(kept: 0, trimmed: 3))
        #expect(model.outcome == .lost)
        #expect(model.placed.count == 1)
        #expect(model.drop() == nil)
    }

    @Test func trimmedCellsFadeOut() {
        var model = StackerModel(puzzle: puzzle())
        move(&model, toLeft: 0)
        model.drop()
        move(&model, toLeft: 7)
        model.drop()
        #expect(model.isAnimating)
        model.step(dt: StackerModel.trimLifetime + 0.01)
        #expect(model.trimmed.isEmpty)
        #expect(!model.isAnimating)
    }

    @Test func firstRowCanGoAnywhere() {
        for left in 0...7 {
            var model = StackerModel(puzzle: puzzle(seed: UInt64(left)))
            move(&model, toLeft: left)
            #expect(model.drop() == StackerModel.DropResult(kept: 3, trimmed: 0))
        }
    }
}
