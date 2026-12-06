import Testing
@testable import LoopingGame

struct InnerClockTests {
    static let dt = 1.0 / 120

    @Test func hidesTheRunClock() {
        // The run's clock counts seconds too, so showing it would do the counting for you.
        #expect(InnerClockGame.descriptor.hidesClock)
        #expect(!PathfinderGame.descriptor.hidesClock)
    }

    private func puzzle(seed: UInt64, tier: Tier) -> InnerClockPuzzle {
        var rng = SeededRNG(seed: seed)
        return InnerClockGenerator.make(difficulty: tier.difficulty, rng: &rng)
    }

    /// Starts the clock, then stops it after `seconds` (or never).
    private func play(_ puzzle: InnerClockPuzzle, stopAfter seconds: Double?) -> InnerClockModel {
        var model = InnerClockModel(puzzle: puzzle)
        model.step(dt: 0.4)
        model.tap()
        var steps = 0
        while model.outcome == .playing, steps < 120 * 20 {
            if let seconds, model.phase == .counting, model.elapsed >= seconds - Self.dt / 2 { model.tap() }
            model.step(dt: Self.dt)
            steps += 1
        }
        return model
    }

    @Test(arguments: Tier.allCases)
    func targetsAreTenthsUpToFiveSeconds(tier: Tier) {
        let settings = InnerClockGenerator.settings(for: tier)
        for seed in UInt64(0)..<300 {
            let p = puzzle(seed: seed, tier: tier)
            #expect(p.target <= InnerClockGenerator.maxTarget)
            #expect(settings.targets.contains(p.target))
            #expect(abs(p.target * 10 - (p.target * 10).rounded()) < 1e-9)
            #expect(p.tolerance == settings.tolerance)
        }
    }

    @Test func toleranceStartsAt15PercentAndTightens() {
        let tolerances = Tier.allCases.map { InnerClockGenerator.settings(for: $0).tolerance }
        #expect(tolerances.first == 0.15)
        #expect(zip(tolerances, tolerances.dropFirst()).allSatisfy { $0 > $1 })
    }

    @Test func generatorIsDeterministicAndVaried() {
        #expect(puzzle(seed: 9, tier: .three) == puzzle(seed: 9, tier: .three))
        #expect(Set((UInt64(0)..<200).map { puzzle(seed: $0, tier: .four).target }).count > 15)
    }

    @Test func targetText() {
        #expect(InnerClockPuzzle(target: 3, tolerance: 0.1).targetText == "3s")
        #expect(InnerClockPuzzle(target: 3.4, tolerance: 0.1).targetText == "3.4s")
        #expect(InnerClockPuzzle.format(3.625, digits: 2) == "3.62s" || InnerClockPuzzle.format(3.625, digits: 2) == "3.63s")
    }

    @Test func stoppingInsideTheWindowWins() {
        let p = InnerClockPuzzle(target: 4, tolerance: 0.15)
        for stop in [4.0, 3.45, 4.55] {
            #expect(play(p, stopAfter: stop).outcome == .won, "stop \(stop)")
        }
        #expect(play(p, stopAfter: 4.0).isBullseye)
        // Within 2% of 4s is 3.92...4.08.
        #expect(play(p, stopAfter: 4.07).isBullseye)
        #expect(play(p, stopAfter: 3.93).isBullseye)
        #expect(!play(p, stopAfter: 4.1).isBullseye)
        #expect(!play(p, stopAfter: 3.9).isBullseye)
    }

    @Test func stoppingOutsideTheWindowLoses() {
        let p = InnerClockPuzzle(target: 4, tolerance: 0.15)
        for stop in [3.3, 4.7] {
            #expect(play(p, stopAfter: stop).outcome == .lost, "stop \(stop)")
        }
    }

    @Test func neverStoppingEndsJustPastTheWindow() {
        let p = InnerClockPuzzle(target: 2.5, tolerance: 0.15)
        let model = play(p, stopAfter: nil)
        #expect(model.outcome == .lost)
        #expect(model.stoppedAt! > p.window.upperBound)
        #expect(model.stoppedAt! < p.window.upperBound + 2 * Self.dt)
    }

    @Test func theClockWaitsForTheFirstTap() {
        var model = InnerClockModel(puzzle: InnerClockPuzzle(target: 3, tolerance: 0.1))
        model.step(dt: 10)
        #expect(model.phase == .waiting && model.elapsed == 0 && model.outcome == .playing)
    }

    /// The counting and the result take at most `reward - 3` seconds, at every tier.
    @Test func fitsInsideTheReward() {
        for tier in Tier.allCases {
            let settings = InnerClockGenerator.settings(for: tier)
            let longest = settings.targets.upperBound * (1 + settings.tolerance) + InnerClockModel.revealDuration
            #expect(longest <= InnerClockGame.descriptor.reward - 3, "tier \(tier.rawValue)")
        }
    }

    @Test func qualityFallsWithTheError() {
        let p = InnerClockPuzzle(target: 4, tolerance: 0.1)
        #expect(play(p, stopAfter: 4).quality > 0.95)
        let edge = play(p, stopAfter: 4.38).quality
        #expect(edge > 0 && edge < 0.2)
        #expect(play(p, stopAfter: 3.5).quality == 0)
        #expect(play(p, stopAfter: nil).quality == 0)
    }
}
