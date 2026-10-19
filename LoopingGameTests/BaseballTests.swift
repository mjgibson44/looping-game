import Foundation
import Testing
@testable import LoopingGame

struct BaseballTests {
    nonisolated static let difficulties: [Double] = [0.2, 0.36, 0.52, 0.68, 0.84, 1]  // one per tier
    static let dt = 1.0 / 120

    private func puzzle(seed: UInt64, difficulty: Double) -> BaseballPuzzle {
        var rng = SeededRNG(seed: seed)
        return BaseballGenerator.make(difficulty: difficulty, rng: &rng)
    }

    /// Swings so the contact moment lands `offset` seconds after the ball arrives.
    private func play(_ puzzle: BaseballPuzzle, offset: Double = 0) -> BaseballModel {
        var model = BaseballModel(puzzle: puzzle)
        var steps = 0
        while model.outcome == .playing && steps < 120 * 60 {
            if model.canSwing, model.pitchTime >= model.pitch.arrival - BaseballModel.contactDelay + offset {
                model.swing()
            }
            model.step(dt: Self.dt)
            steps += 1
        }
        return model
    }

    // MARK: - Generator

    @Test func generatorIsDeterministic() {
        #expect(puzzle(seed: 5, difficulty: 1) == puzzle(seed: 5, difficulty: 1))
        #expect(puzzle(seed: 5, difficulty: 1) != puzzle(seed: 6, difficulty: 1))
    }

    @Test func tierTableMatchesSpec() {
        let rows = Tier.allCases.map { BaseballGenerator.settings(for: $0) }
        #expect(rows.map(\.hitsNeeded) == [1, 1, 1, 1, 1, 1])
        #expect(rows.map(\.window) == [0.05, 0.044, 0.038, 0.034, 0.031, 0.028])
        #expect(rows.map(\.changeupChance) == [0, 0.3, 0.35, 0.4, 0.45, 0.5])
        #expect(rows.map(\.curveChance) == [0, 0, 0.3, 0.4, 0.45, 0.5])
        #expect(rows.map(\.fastball.upperBound) == rows.map(\.fastball.upperBound).sorted(by: >), "pitches get faster")
    }

    @Test(arguments: difficulties)
    func pitchesAreHittable(difficulty: Double) {
        let settings = BaseballGenerator.settings(difficulty: difficulty)
        for seed in UInt64(0)..<500 {
            let p = puzzle(seed: seed, difficulty: difficulty)
            #expect(p.pitches.count == p.hitsNeeded + p.strikesAllowed - 1)
            #expect(p.strikesAllowed == 3)
            for pitch in p.pitches {
                #expect(BaseballGenerator.windup.contains(pitch.windup))
                switch pitch.kind {
                case .changeup:
                    let base = pitch.travel / BaseballGenerator.changeupFactor
                    #expect(base >= settings.fastball.lowerBound - 1e-9 && base <= settings.fastball.upperBound + 1e-9)
                case .fastball, .curve:
                    #expect(settings.fastball.contains(pitch.travel))
                }
                if pitch.kind != .curve { #expect(pitch.drift == 0) }
                // The batter always has more than a swing's worth of time to react after release.
                #expect(pitch.travel > BaseballModel.contactDelay * 4)
            }
        }
    }

    @Test func tier1PitchesAreStraightFastballs() {
        for seed in UInt64(0)..<100 {
            #expect(puzzle(seed: seed, difficulty: Tier.one.difficulty).pitches.allSatisfy { $0.kind == .fastball })
        }
    }

    // MARK: - Model

    @Test(arguments: difficulties)
    func perfectTimingWins(difficulty: Double) {
        for seed in UInt64(0)..<200 {
            let model = play(puzzle(seed: seed, difficulty: difficulty))
            #expect(model.outcome == .won, "seed \(seed)")
            #expect(model.strikes == 0)
            #expect(model.hits == model.puzzle.hitsNeeded)
        }
    }

    @Test func timingJustInsideTheWindowStillHits() {
        let p = puzzle(seed: 2, difficulty: 0.35)
        #expect(play(p, offset: -p.window * 0.8).outcome == .won)
        #expect(play(p, offset: p.window * 0.8 - Self.dt).outcome == .won)
    }

    @Test func swingingTooEarlyOrTooLateStrikesOut() {
        let p = puzzle(seed: 2, difficulty: 0.35)
        let early = play(p, offset: -0.3)
        #expect(early.outcome == .lost)
        #expect(early.hits == 0 && early.strikes == 3)
        let late = play(p, offset: 0.2)
        #expect(late.outcome == .lost)
        #expect(late.hits == 0)
    }

    @Test func slightlyMistimedContactFoulsAndCountsAsAStrike() {
        let p = puzzle(seed: 2, difficulty: 0.35)
        for offset in [-p.window * 1.5, p.window * 1.5] {
            var model = BaseballModel(puzzle: p)
            while model.result == nil {
                if model.canSwing, model.pitchTime >= model.pitch.arrival - BaseballModel.contactDelay + offset {
                    model.swing()
                }
                model.step(dt: Self.dt)
            }
            guard case .foul = model.result else {
                Issue.record("expected a foul at offset \(offset), got \(String(describing: model.result))")
                continue
            }
            #expect(model.strikes == 1 && model.hits == 0)
            for _ in 0..<30 { model.step(dt: Self.dt) }
            // Foul balls fly outside the foul lines.
            let ball = model.battedBall!
            let angle = atan2(ball.x - 0.5, BaseballPuzzle.contactY - ball.y)
            #expect(abs(angle) > BaseballModel.foulLineAngle)
        }
    }

    @Test func fairHitsStayInsideTheFoulLines() {
        for timing in stride(from: -1.0, through: 1.0, by: 0.1) {
            #expect(abs(BaseballModel.sprayAngle(timing: timing)) < BaseballModel.foulLineAngle)
        }
        for timing in stride(from: 1.01, through: BaseballModel.foulWindowFactor, by: 0.1) {
            #expect(abs(BaseballModel.sprayAngle(timing: timing)) > BaseballModel.foulLineAngle)
            #expect(abs(BaseballModel.sprayAngle(timing: -timing)) > BaseballModel.foulLineAngle)
        }
    }

    @Test func notSwingingIsAStrike() {
        var model = BaseballModel(puzzle: puzzle(seed: 3, difficulty: 0.35))
        while model.result == nil { model.step(dt: Self.dt) }
        #expect(model.result == .strike)
        #expect(model.strikes == 1)
        // A called strike lands once the ball reaches the catcher.
        #expect(model.pitchedBall!.y >= BaseballPuzzle.catcherY)
        while model.outcome == .playing { model.step(dt: Self.dt) }
        #expect(model.outcome == .lost)
    }

    @Test func earlyHitsArePulledAndLateHitsGoTheOtherWay() {
        let p = puzzle(seed: 8, difficulty: 0.35)
        func firstHit(offset: Double) -> BaseballModel {
            var model = BaseballModel(puzzle: p)
            while model.result == nil {
                if model.canSwing, model.pitchTime >= model.pitch.arrival - BaseballModel.contactDelay + offset {
                    model.swing()
                }
                model.step(dt: Self.dt)
            }
            for _ in 0..<30 { model.step(dt: Self.dt) }
            return model
        }
        let early = firstHit(offset: -p.window * 0.7)
        let late = firstHit(offset: p.window * 0.7 - Self.dt)
        #expect(early.battedBall!.x < 0.5)
        #expect(late.battedBall!.x > 0.5)
        #expect(early.battedBall!.y < BaseballPuzzle.contactY)
    }

    @Test func oneSwingPerPitch() {
        var model = BaseballModel(puzzle: puzzle(seed: 1, difficulty: 0.35))
        model.swing()
        let start = model.swingStart
        model.step(dt: 0.5)
        model.swing()
        #expect(model.swingStart == start)
    }

    @Test func batSweepsThroughThePlateAtContact() {
        var model = BaseballModel(puzzle: puzzle(seed: 1, difficulty: 0.35))
        #expect(model.batAngle == BaseballModel.batRestAngle)
        model.swing()
        model.step(dt: BaseballModel.contactDelay)
        #expect(abs(model.batAngle) < 1e-9)
    }

    @Test func perfectContactGoesDownTheMiddle() {
        let p = puzzle(seed: 2, difficulty: Tier.one.difficulty)
        let perfect = play(p)
        #expect(perfect.outcome == .won)
        #expect(perfect.hitDownTheMiddle)
        // Half the fair window off still hits fair, but wide of the cone.
        let pulled = play(p, offset: -p.window * 0.5)
        #expect(pulled.outcome == .won)
        #expect(!pulled.hitDownTheMiddle)
    }

    @Test func middleConeIsANarrowPartOfFairTerritory() {
        #expect(BaseballModel.middleConeAngle < BaseballModel.foulLineAngle / 3)
        #expect(BaseballModel.isDownTheMiddle(timing: 0))
        #expect(BaseballModel.isDownTheMiddle(timing: 0.2) && BaseballModel.isDownTheMiddle(timing: -0.2))
        #expect(!BaseballModel.isDownTheMiddle(timing: 0.3) && !BaseballModel.isDownTheMiddle(timing: -0.3))
        #expect(!BaseballModel.isDownTheMiddle(timing: 1.5), "fouls never count")
    }

    @Test func noBonusOnAFoulOrStrike() {
        let p = puzzle(seed: 2, difficulty: Tier.one.difficulty)
        var model = BaseballModel(puzzle: p)
        while model.result == nil {
            if model.canSwing, model.pitchTime >= model.pitch.arrival - BaseballModel.contactDelay - p.window * 1.5 {
                model.swing()
            }
            model.step(dt: Self.dt)
        }
        #expect(!model.hitDownTheMiddle)
    }

    @Test(arguments: difficulties)
    func aWinFitsInsideTheReward(difficulty: Double) {
        // The pitches set the pace. A first-pitch hit, or a hit after one strike, must take at
        // most the reward less 3 seconds.
        let budget = BaseballGame.descriptor.reward - 3
        for seed in UInt64(0)..<300 {
            let p = puzzle(seed: seed, difficulty: difficulty)
            #expect(play(p).time <= budget, "seed \(seed)")
            var model = BaseballModel(puzzle: p)
            var steps = 0
            while model.outcome == .playing && steps < 120 * 60 {
                // Take the first pitch for a called strike, then hit the second.
                if model.pitchIndex == 1, model.canSwing, model.pitchTime >= model.pitch.arrival - BaseballModel.contactDelay {
                    model.swing()
                }
                model.step(dt: Self.dt)
                steps += 1
            }
            #expect(model.outcome == .won && model.strikes == 1)
            #expect(model.time <= budget, "seed \(seed) took \(model.time)s")
        }
    }

    @Test func atBatLengthIsReasonable() {
        for tier in Tier.allCases {
            var total = 0.0
            for seed in UInt64(0)..<100 {
                total += play(puzzle(seed: seed, difficulty: tier.difficulty)).time
            }
            let average = total / 100
            print("Baseball tier \(tier.rawValue) perfect-batter average \(average)s")
            #expect(average > 1 && average < 4)
        }
    }
}
