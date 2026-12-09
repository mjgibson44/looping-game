import Testing
@testable import LoopingGame

struct KeepCountTests {
    static let dt = 1.0 / 120

    @Test func hidesTheRunClock() {
        #expect(KeepCountGame.descriptor.hidesClock)
    }

    private func puzzle(seed: UInt64, tier: Tier) -> KeepCountPuzzle {
        var rng = SeededRNG(seed: seed)
        return KeepCountGenerator.make(difficulty: tier.difficulty, rng: &rng)
    }

    /// Plays the round, tapping at each of `taps` (seconds into the round), and runs it to the end.
    private func play(_ puzzle: KeepCountPuzzle, tapAt taps: [Double]) -> KeepCountModel {
        var model = KeepCountModel(puzzle: puzzle)
        var pending = taps
        var steps = 0
        while model.outcome == .playing, steps < 120 * 30 {
            if let next = pending.first, model.time >= next - Self.dt / 2 {
                model.tap()
                pending.removeFirst()
            }
            model.step(dt: Self.dt)
            steps += 1
        }
        return model
    }

    @Test(arguments: Tier.allCases)
    func puzzlesFollowTheTierTable(tier: Tier) {
        let s = KeepCountGenerator.settings(for: tier)
        for seed in UInt64(0)..<300 {
            let p = puzzle(seed: seed, tier: tier)
            #expect(s.beats.contains(p.beats))
            #expect(s.interval.contains(p.interval))
            #expect(p.targets.count == s.taps)
            #expect(zip(p.targets, p.targets.dropFirst()).allSatisfy { $0 < $1 })
            #expect(p.targets.allSatisfy { $0 > p.audible && $0 <= p.beats })
            // The second bar's first two beats are always heard.
            #expect(p.audible >= 2)
            #expect(s.heard.contains(p.audible))
            // Two taps are both in beats 5...8.
            if p.targets.count > 1 { #expect(p.targets.allSatisfy { KeepCountGenerator.twoTapBeats.contains($0) }) }
            // Windows never reach a neighbouring beat's.
            #expect(p.tolerance < 0.5)
        }
    }

    @Test func tappingOnEachTargetWins() {
        for tier in Tier.allCases {
            for seed in UInt64(0)..<50 {
                let p = puzzle(seed: seed, tier: tier)
                let model = play(p, tapAt: p.targets.map { p.time(ofTarget: $0) })
                #expect(model.outcome == .won, "tier \(tier.rawValue) seed \(seed)")
                #expect(model.isBullseye)
                #expect(model.quality > 0.9)
            }
        }
    }

    @Test func aBeatOffLoses() {
        let p = KeepCountPuzzle(beats: 8, interval: 0.5, audible: 3, targets: [8], tolerance: 0.3, leadIn: 0.5)
        #expect(play(p, tapAt: [p.time(ofTarget: 7)]).outcome == .lost)
        let late = play(p, tapAt: [p.time(ofTarget: 8) + 0.5])
        #expect(late.outcome == .lost)
        #expect(late.missedTarget == 8)
        // No tap at all loses once the window has closed.
        let none = play(p, tapAt: [])
        #expect(none.outcome == .lost && none.missedTap == nil)
    }

    @Test func insideTheWindowWins() {
        let p = KeepCountPuzzle(beats: 8, interval: 0.5, audible: 3, targets: [8], tolerance: 0.3, leadIn: 0.5)
        let early = play(p, tapAt: [p.time(ofTarget: 8) - 0.14])
        #expect(early.outcome == .won && !early.isBullseye)
        #expect(early.quality > 0 && early.quality < 0.15)
        #expect(play(p, tapAt: [p.time(ofTarget: 8) + 0.14]).outcome == .won)
        #expect(play(p, tapAt: [p.time(ofTarget: 8) + 0.16]).outcome == .lost)
    }

    @Test func tapsWhileListeningAreIgnored() {
        let p = KeepCountPuzzle(beats: 4, interval: 0.5, audible: 1, targets: [4], tolerance: 0.3, leadIn: 0.5)
        let model = play(p, tapAt: [0.6, 1.0, p.time(ofTarget: 4)])
        #expect(model.outcome == .won)
    }

    @Test func twoTargetsNeedBothTaps() {
        let p = KeepCountPuzzle(beats: 8, interval: 0.5, audible: 1, targets: [5, 8], tolerance: 0.3, leadIn: 0.5)
        #expect(play(p, tapAt: [p.time(ofTarget: 5), p.time(ofTarget: 8)]).outcome == .won)
        let onlyLast = play(p, tapAt: [p.time(ofTarget: 8)])
        #expect(onlyLast.outcome == .lost && onlyLast.missedTarget == 5)
        let onlyFirst = play(p, tapAt: [p.time(ofTarget: 5)])
        #expect(onlyFirst.outcome == .lost && onlyFirst.missedTarget == 8)
        #expect(onlyFirst.quality == 0.25)
    }

    @Test func heardBeatsStopAfterTheAudiblePart() {
        let p = KeepCountPuzzle(beats: 6, interval: 0.5, audible: 2, targets: [6], tolerance: 0.3, leadIn: 0.5)
        var model = KeepCountModel(puzzle: p)
        #expect(model.heardBeats == 0)
        for _ in 0..<Int(0.55 * 120) { model.step(dt: Self.dt) }
        #expect(model.heardBeats == 1)
        for _ in 0..<Int(5 * 120) { model.step(dt: Self.dt) }
        #expect(model.heardBeats == 8)
    }

    @Test(arguments: Tier.allCases)
    func fitsInsideTheReward(tier: Tier) {
        // The longest round: lead-in, both bars up to the last window, then the result.
        let s = KeepCountGenerator.settings(for: tier)
        let longest = s.leadIn + Double(s.beats.upperBound * 2 - 1) * s.interval.upperBound
            + s.interval.upperBound * s.tolerance + KeepCountModel.revealDuration
        #expect(longest <= KeepCountGame.descriptor.reward - 3)
        for seed in UInt64(0)..<200 {
            let p = puzzle(seed: seed, tier: tier)
            #expect(p.lastMoment + KeepCountModel.revealDuration <= KeepCountGame.descriptor.reward - 3)
        }
    }
}
