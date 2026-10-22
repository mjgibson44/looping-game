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

    // MARK: - Scored

    /// Plays a scored at-bat, swinging at each pitch with the offset `offsets[pitchIndex]` (nil
    /// takes the pitch).
    private func playScored(_ puzzle: BaseballPuzzle, offsets: [Double?]) -> BaseballModel {
        var model = BaseballModel(puzzle: puzzle, scored: true)
        var steps = 0
        while model.outcome == .playing && steps < 120 * 60 {
            if model.canSwing, model.pitchIndex < offsets.count, let offset = offsets[model.pitchIndex],
               model.pitchTime >= model.pitch.arrival - BaseballModel.contactDelay + offset {
                model.swing()
            }
            model.step(dt: Self.dt)
            steps += 1
        }
        return model
    }

    @Test func pitchQualityIsCloseness() {
        #expect(BaseballModel.pitchQuality(.hit(timing: 0)) == 1)
        #expect(BaseballModel.pitchQuality(.hit(timing: 0.25)) == 0.75)
        #expect(BaseballModel.pitchQuality(.hit(timing: -0.5)) == 0.5)
        #expect(BaseballModel.pitchQuality(.hit(timing: 1)) == 0)
        #expect(BaseballModel.pitchQuality(.foul(timing: 1.2)) == 0)
        #expect(BaseballModel.pitchQuality(.strike) == 0)
    }

    @Test(arguments: difficulties)
    func scoredIsAlwaysThreePitches(difficulty: Double) {
        for seed in UInt64(0)..<100 {
            let p = puzzle(seed: seed, difficulty: difficulty)
            #expect(p.pitches.count >= BaseballModel.scoredPitches)
            // Perfect timing on all three: three hits, won, nearly full marks (the 120 Hz step
            // costs a little timing).
            let perfect = playScored(p, offsets: [0, 0, 0])
            #expect(perfect.outcome == .won, "seed \(seed)")
            #expect(perfect.hits == 3 && perfect.results.count == 3)
            #expect(perfect.quality > 0.6 && perfect.quality <= 1)
            let expected = perfect.results.map(BaseballModel.pitchQuality).reduce(0, +) / 3
            #expect(abs(perfect.quality - expected) < 1e-12)
            // One hit then two taken pitches: still three pitches, won, a third of the one hit.
            let one = playScored(p, offsets: [0, nil, nil])
            #expect(one.outcome == .won && one.hits == 1 && one.results.count == 3)
            #expect(one.results.dropFirst().allSatisfy { $0 == .strike })
            #expect(abs(one.quality - BaseballModel.pitchQuality(one.results[0]) / 3) < 1e-12)
            // Two strikes, then a hit on the last pitch: won.
            let late = playScored(p, offsets: [nil, nil, 0])
            #expect(late.outcome == .won && late.results.count == 3 && late.hits == 1)
        }
    }

    @Test func scoredWithoutAFairHitLoses() {
        let p = puzzle(seed: 2, difficulty: 0.35)
        let taken = playScored(p, offsets: [nil, nil, nil])
        #expect(taken.outcome == .lost && taken.results == [.strike, .strike, .strike])
        #expect(taken.quality == 0)
        let fouls = playScored(p, offsets: [p.window * 1.5, -p.window * 1.5, p.window * 1.5])
        #expect(fouls.outcome == .lost && fouls.results.count == 3 && fouls.hits == 0)
        #expect(fouls.quality == 0)
    }

    @Test func scoredRewardsTimingCloserToTheMiddle() {
        let p = puzzle(seed: 4, difficulty: Tier.one.difficulty)
        let centred = playScored(p, offsets: [0, 0, 0])
        let offCentre = playScored(p, offsets: [p.window * 0.6, -p.window * 0.6, p.window * 0.6])
        #expect(offCentre.outcome == .won)
        #expect(centred.quality > offCentre.quality)
        #expect(offCentre.quality < 0.6)
    }

    @Test func unscoredStillEndsOnTheFirstHit() {
        let p = puzzle(seed: 2, difficulty: 0.35)
        let model = play(p)
        #expect(!model.scored && model.outcome == .won && model.results.count == 1)
    }

    // MARK: - Infinite

    /// Plays an Infinite at-bat with perfect timing for `seconds`, swinging on every pitch until
    /// `missFrom` seconds in, then taking pitches.
    private func playInfinite(seed: UInt64, seconds: Double, missFrom: Double = .infinity) -> (model: BaseballModel, tiers: [Tier]) {
        var model = BaseballModel(infiniteSeed: seed)
        var tiers: [Tier] = []
        var lastPitch = -1
        while model.outcome == .playing && model.time < seconds {
            if model.pitchIndex != lastPitch {
                lastPitch = model.pitchIndex
                tiers.append(model.tier!)
                // Each pitch comes from the tier at the play time it was thrown, with that tier's window.
                #expect(model.tier == InfiniteRamp.tier(at: model.time))
                #expect(model.window == BaseballGenerator.settings(for: model.tier!).window)
            }
            if model.time < missFrom, model.canSwing, model.pitchTime >= model.pitch.arrival - BaseballModel.contactDelay {
                model.swing()
            }
            model.step(dt: Self.dt)
        }
        return (model, tiers)
    }

    @Test func infiniteNeverEndsInAWinAndEveryHitScores() {
        for seed in UInt64(0)..<20 {
            let (model, tiers) = playInfinite(seed: seed, seconds: 70)
            #expect(model.outcome == .playing, "seed \(seed)")
            #expect(model.strikes == 0)
            // Every pitch so far was hit fair (the current one too, if it has been hit).
            #expect(model.hits == model.pitchIndex || (model.hits == model.pitchIndex + 1 && model.contactTiming != nil))
            #expect(model.hits > 20)
            // Every hit scores 1...10 by how close to the middle it was.
            #expect(model.points >= model.hits && model.points <= model.hits * BaseballModel.maxHitPoints)
            // Tier 3 for the first 10 s, stepping up to tier 6 and staying there.
            #expect(tiers.first == .three)
            #expect(tiers == tiers.sorted())
            #expect(Set(tiers) == [.three, .four, .five, .six])
            #expect(tiers.last == .six)
        }
    }

    @Test func infiniteOneStrikeIsOut() {
        for seed in UInt64(0)..<20 {
            // Hit for 15 s, then take a called strike.
            let (model, _) = playInfinite(seed: seed, seconds: 60, missFrom: 15)
            #expect(model.outcome == .lost, "seed \(seed)")
            #expect(model.strikes == 1)
            #expect(model.result == .strike)
            #expect(model.hits >= 4)
        }
        var model = BaseballModel(infiniteSeed: 3)
        while model.outcome == .playing { model.step(dt: Self.dt) }
        #expect(model.hits == 0 && model.strikes == 1 && model.pitchIndex == 0)
    }

    @Test func infiniteOneFoulIsOut() {
        var model = BaseballModel(infiniteSeed: 4)
        let offset = model.window * 1.5
        while model.outcome == .playing {
            if model.canSwing, model.pitchTime >= model.pitch.arrival - BaseballModel.contactDelay + offset {
                model.swing()
            }
            model.step(dt: Self.dt)
        }
        guard case .foul = model.result else {
            Issue.record("expected a foul, got \(String(describing: model.result))")
            return
        }
        #expect(model.outcome == .lost && model.strikes == 1 && model.hits == 0)
    }

    @Test func infiniteIsDeterministic() {
        let a = playInfinite(seed: 9, seconds: 40)
        let b = playInfinite(seed: 9, seconds: 40)
        let c = playInfinite(seed: 10, seconds: 40)
        #expect(a.model.hits == b.model.hits && a.tiers == b.tiers && a.model.pitch == b.model.pitch)
        #expect(a.model.pitch != c.model.pitch)
    }

    @Test func infiniteHitsScoreByTheMiddle() {
        #expect(BaseballModel.hitPoints(timing: 0) == BaseballModel.maxHitPoints)
        #expect(BaseballModel.hitPoints(timing: 0.5) == BaseballModel.maxHitPoints / 2)
        #expect(BaseballModel.hitPoints(timing: -0.5) == BaseballModel.maxHitPoints / 2)
        #expect(BaseballModel.hitPoints(timing: 1) == 1)
    }
}
