import Testing
@testable import LoopingGame

struct AimTrainerTests {
    private let dt = 1.0 / 120.0

    private func puzzle(seed: UInt64, difficulty: Double) -> AimTrainerPuzzle {
        var rng = SeededRNG(seed: seed)
        return AimTrainerGenerator.make(difficulty: difficulty, rng: &rng)
    }

    @Test func tierTableMatchesSpec() {
        let rows = Tier.allCases.map { AimTrainerGenerator.settings(for: $0) }
        #expect(rows.map(\.dotCount) == [10, 10, 10, 12])
        #expect(rows.map(\.lifetime) == [1.0, 0.85, 0.75, 0.65])
        #expect(rows.map(\.interval) == [0.45, 0.40, 0.35, 0.30])
        #expect(rows.map(\.dotScale) == [1, 1, 1, 0.7])
        #expect(AimTrainerGenerator.settings(difficulty: Tier.one.difficulty) == rows[0])
        #expect(AimTrainerGenerator.settings(difficulty: Tier.four.difficulty) == rows[3])
    }

    @Test(arguments: [0.0, 0.35, 0.55, 0.75, 1.0])
    func generatorNeverSpawnsOnAnOccupiedCell(difficulty: Double) {
        let settings = AimTrainerGenerator.settings(difficulty: difficulty)
        for seed in 0..<600 {
            let p = puzzle(seed: UInt64(seed), difficulty: difficulty)
            #expect(p.spawns.count == settings.dotCount)
            #expect(p.dotScale == settings.dotScale)
            #expect(p.spawns.first?.time == p.leadIn)
            for (i, spawn) in p.spawns.enumerated() {
                #expect((0..<64).contains(spawn.cell))
                if i > 0 {
                    #expect(abs(spawn.time - p.spawns[i - 1].time - p.interval) < 1e-9)
                }
                // Any earlier dot on the same cell must be gone (even if never tapped) before this one appears.
                for earlier in p.spawns[..<i] where earlier.cell == spawn.cell {
                    #expect(earlier.time + p.lifetime < spawn.time)
                }
            }
        }
    }

    @Test func generationIsDeterministic() {
        #expect(puzzle(seed: 9, difficulty: 0.4).spawns == puzzle(seed: 9, difficulty: 0.4).spawns)
    }

    /// Simulates a player who taps each dot `reaction` seconds after it appears.
    private func simulate(_ p: AimTrainerPuzzle, reaction: Double, skip: Int? = nil) -> AimTrainerModel {
        var model = AimTrainerModel(puzzle: p)
        var tapped = Set<Int>()
        if let skip { tapped.insert(skip) }
        var steps = 0
        while model.outcome == .playing && steps < 120 * 20 {
            model.step(dt: dt)
            for (index, spawn) in p.spawns.enumerated() where !tapped.contains(index) && model.outcome == .playing {
                if model.time >= spawn.time + reaction {
                    #expect(model.tap(cell: spawn.cell) == .hit)
                    tapped.insert(index)
                }
            }
            steps += 1
        }
        return model
    }

    @Test(arguments: [0.0, 0.35, 0.55, 0.75, 1.0])
    func tappingEveryDotInTimeWins(difficulty: Double) {
        for seed in 0..<100 {
            let p = puzzle(seed: UInt64(seed), difficulty: difficulty)
            let model = simulate(p, reaction: p.lifetime * 0.8)
            #expect(model.outcome == .won)
            #expect(model.hitCount == p.dotCount)
        }
    }

    @Test func missingADotLoses() {
        let p = puzzle(seed: 3, difficulty: 0.35)
        let model = simulate(p, reaction: 0.1, skip: 4)
        #expect(model.outcome == .lost)
        #expect(model.dots[4] == .expired)
    }

    @Test func tappingTooSlowlyLoses() {
        let p = puzzle(seed: 4, difficulty: 0.35)
        var model = AimTrainerModel(puzzle: p)
        while model.outcome == .playing { model.step(dt: dt) }
        #expect(model.outcome == .lost)
        #expect(model.dots[0] == .expired)
        #expect(model.time >= p.spawns[0].time + p.lifetime)
    }

    @Test func emptyCellTapIsAMissButNotALoss() {
        let p = puzzle(seed: 5, difficulty: 0.35)
        var model = AimTrainerModel(puzzle: p)
        while model.time < p.leadIn + 0.01 { model.step(dt: dt) }
        let empty = (0..<64).first { model.liveDotIndex(at: $0) == nil }!
        #expect(model.tap(cell: empty) == .miss)
        #expect(model.misses == 1)
        #expect(model.outcome == .playing)
    }

    @Test func tapsDuringLeadInAreIgnored() {
        let p = puzzle(seed: 6, difficulty: 0.35)
        var model = AimTrainerModel(puzzle: p)
        model.step(dt: dt)
        #expect(model.tap(cell: 0) == .ignored)
        #expect(model.misses == 0)
    }

    @Test func doubleTapOnAHitDotIsNotPenalised() {
        let p = puzzle(seed: 7, difficulty: 0.35)
        var model = AimTrainerModel(puzzle: p)
        while model.dots[0] != .live { model.step(dt: dt) }
        #expect(model.tap(cell: p.spawns[0].cell) == .hit)
        model.step(dt: dt)
        if model.liveDotIndex(at: p.spawns[0].cell) == nil {
            #expect(model.tap(cell: p.spawns[0].cell) == .ignored)
        }
        #expect(model.misses == 0)
    }

    @Test func largeStepStillExpiresDots() {
        let p = puzzle(seed: 8, difficulty: 0.35)
        var model = AimTrainerModel(puzzle: p)
        model.step(dt: 5)
        #expect(model.outcome == .lost)
    }

    @Test func noInputAfterGameEnds() {
        let p = puzzle(seed: 10, difficulty: 0.35)
        var model = simulate(p, reaction: 0.1)
        #expect(model.outcome == .won)
        #expect(model.tap(cell: 0) == .ignored)
        model.step(dt: 10)
        #expect(model.outcome == .won)
    }
}
