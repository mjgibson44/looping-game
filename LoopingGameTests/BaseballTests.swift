import Foundation
import Testing
@testable import LoopingGame

struct BaseballTests {
    nonisolated static let difficulties: [Double] = [0, 0.35, 0.55, 0.75, 1]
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
        #expect(rows.map(\.hitsNeeded) == [3, 3, 4, 4])
        #expect(rows.map(\.window) == [0.085, 0.075, 0.068, 0.06])
        #expect(rows.map(\.changeupChance) == [0, 0.25, 0.3, 0.35])
        #expect(rows.map(\.curveChance) == [0, 0, 0.3, 0.4])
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
            #expect(puzzle(seed: seed, difficulty: 0.35).pitches.allSatisfy { $0.kind == .fastball })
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

    @Test func atBatLengthIsReasonable() {
        for tier in Tier.allCases {
            var total = 0.0
            for seed in UInt64(0)..<100 {
                total += play(puzzle(seed: seed, difficulty: tier.difficulty)).time
            }
            let average = total / 100
            print("Baseball tier \(tier.rawValue) perfect-batter average \(average)s")
            #expect(average > 5 && average < 14)
        }
    }
}
