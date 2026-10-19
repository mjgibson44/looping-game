import Testing
@testable import LoopingGame

struct ReactionTests {
    nonisolated static let difficulties: [Double] = [0.2, 0.36, 0.52, 0.68, 0.84, 1.0]

    private func puzzle(seed: UInt64, difficulty: Double) -> ReactionPuzzle {
        var rng = SeededRNG(seed: seed)
        return ReactionGenerator.make(difficulty: difficulty, rng: &rng)
    }

    /// Steps the game clock at the game loop's 120 Hz until `time`.
    private func advance(_ model: inout ReactionModel, to time: Double) {
        while model.time < time, model.outcome == .playing {
            model.step(dt: 1.0 / 120)
        }
    }

    /// A puzzle with a known schedule: one decoy at 0.6s, the real flash at 2s.
    private let fixed = ReactionPuzzle(flashTime: 2, window: 0.8, decoys: [0.6], decoyDuration: 0.4)

    // MARK: - Generator

    @Test func generatorIsDeterministic() {
        #expect(puzzle(seed: 7, difficulty: 1) == puzzle(seed: 7, difficulty: 1))
        let times = Set((0..<50 as Range<UInt64>).map { puzzle(seed: $0, difficulty: 0.2).flashTime })
        #expect(times.count > 40, "different seeds give different delays")
    }

    @Test func tierTableGetsSteadilyHarder() {
        let rows = Tier.allCases.map { ReactionGenerator.settings(for: $0) }
        #expect(rows.map(\.window) == [1.0, 0.9, 0.8, 0.75, 0.7, 0.65])
        #expect(rows.map(\.decoys) == [0...0, 0...0, 0...1, 1...1, 1...2, 2...2])
        for (easier, harder) in zip(rows, rows.dropFirst()) {
            #expect(harder.window < easier.window)
            #expect(harder.decoys.upperBound >= easier.decoys.upperBound)
            #expect(harder.decoyDuration <= easier.decoyDuration)
        }
        // Every tier is winnable: even the shortest window leaves a slow (450 ms) reaction time to spare.
        #expect(rows.allSatisfy { $0.window >= 0.6 })
    }

    @Test(arguments: difficulties)
    func generatorInvariants(difficulty: Double) {
        let settings = ReactionGenerator.settings(difficulty: difficulty)
        for seed in UInt64(0)..<800 {
            let p = puzzle(seed: seed, difficulty: difficulty)
            #expect(p.flashTime >= 1 && p.flashTime <= 3, "the real flash comes 1-3s in")
            #expect(p.window == settings.window)
            #expect(settings.decoys.contains(p.decoys.count))
            #expect(p.decoys == p.decoys.sorted())
            if let first = p.decoys.first {
                #expect(first >= ReactionGenerator.quietStart - 1e-9)
            }
            // Each decoy goes away a calm gap before the next flash (decoy or real).
            let nextFlashes = Array(p.decoys.dropFirst()) + [p.flashTime]
            for (decoy, next) in zip(p.decoys, nextFlashes) {
                #expect(decoy + p.decoyDuration + ReactionGenerator.minGap <= next + 1e-9)
            }
        }
    }

    @Test func decoysStartAtTierThree() {
        for tier in Tier.allCases {
            let counts = (UInt64(0)..<200).map { puzzle(seed: $0, difficulty: tier.difficulty).decoys.count }
            if tier < .three {
                #expect(counts.allSatisfy { $0 == 0 })
            } else {
                #expect(counts.contains { $0 > 0 }, "tier \(tier.rawValue) has decoys")
            }
        }
    }

    /// The reward covers the slowest possible win (latest flash, tap at the end of the window, then
    /// the reaction time on screen) at every tier, before any speed bonus.
    @Test(arguments: difficulties)
    func rewardCoversTheLongestWin(difficulty: Double) {
        let reward = ReactionGame.descriptor.reward
        for seed in UInt64(0)..<500 {
            let p = puzzle(seed: seed, difficulty: difficulty)
            #expect(p.deadline + ReactionModel.resultHold < reward)
        }
    }

    // MARK: - Model

    @Test func displayFollowsTheSchedule() {
        var model = ReactionModel(puzzle: fixed)
        #expect(model.display == .waiting)
        advance(&model, to: 0.7)
        #expect(model.display == .decoy(0))
        #expect(model.flashesShown == 1)
        advance(&model, to: 1.2)
        #expect(model.display == .waiting)
        advance(&model, to: 2.01)
        #expect(model.display == .go)
        #expect(model.flashesShown == 2)
        #expect(model.outcome == .playing)
    }

    @Test func tappingTheFlashWinsAndMeasuresTheReaction() {
        var model = ReactionModel(puzzle: fixed)
        advance(&model, to: 2.3)
        let accepted = model.tap()
        #expect(accepted)
        #expect(model.outcome == .won)
        #expect(abs((model.reactionTime ?? 0) - 0.3) < 1.0 / 120 + 1e-9)
        #expect(model.bonus == 2)
        #expect(model.reactionMilliseconds.map { abs($0 - 300) <= 9 } == true)
        let again = model.tap()
        #expect(!again, "only the first tap counts")
    }

    @Test func tappingBeforeTheFlashIsAFalseStart() {
        var model = ReactionModel(puzzle: fixed)
        advance(&model, to: 0.3)
        model.tap()
        #expect(model.outcome == .lost)
        #expect(model.loss == .falseStart)
        #expect(model.reactionTime == nil)

        var late = ReactionModel(puzzle: fixed)
        advance(&late, to: 1.9)
        late.tap()
        #expect(late.loss == .falseStart, "just after a decoy is still too soon")
    }

    @Test func tappingADecoyLoses() {
        var model = ReactionModel(puzzle: fixed)
        advance(&model, to: 0.75)
        model.tap()
        #expect(model.outcome == .lost)
        #expect(model.loss == .decoy)
    }

    @Test func noTapWithinTheWindowIsTooSlow() {
        var model = ReactionModel(puzzle: fixed)
        advance(&model, to: fixed.deadline - 0.02)
        #expect(model.outcome == .playing)
        advance(&model, to: fixed.deadline + 0.02)
        #expect(model.outcome == .lost)
        #expect(model.loss == .tooSlow)
        let tapped = model.tap()
        #expect(!tapped)
    }

    @Test func bonusRewardsSpeed() {
        #expect(ReactionModel.bonus(forReaction: 0.2) == 3)
        #expect(ReactionModel.bonus(forReaction: 0.3) == 2)
        #expect(ReactionModel.bonus(forReaction: 0.42) == 1)
        #expect(ReactionModel.bonus(forReaction: 0.6) == 0)
        let samples = stride(from: 0.1, through: 1.0, by: 0.01).map(ReactionModel.bonus(forReaction:))
        #expect(samples == samples.sorted(by: >), "never more bonus for a slower reaction")
    }

    @Test(arguments: difficulties)
    func everyTierIsWinnable(difficulty: Double) {
        for seed in UInt64(0)..<100 {
            var model = ReactionModel(puzzle: puzzle(seed: seed, difficulty: difficulty))
            // A player who waits for the real flash and reacts in 400 ms.
            advance(&model, to: model.puzzle.flashTime + 0.4)
            model.tap()
            #expect(model.outcome == .won)
        }
    }
}
