import Foundation
import Testing
@testable import LoopingGame

struct FlutterTests {
    nonisolated static let tiers: [Tier] = Tier.allCases
    static let seedCount: UInt64 = 150
    static let dt = 1.0 / 120

    private func puzzle(seed: UInt64, tier: Tier) -> FlutterPuzzle {
        var rng = SeededRNG(seed: seed)
        return FlutterGenerator.generate(difficulty: tier.difficulty, rng: &rng)
    }

    /// The line a player aims along: each gap's centre while between its pipes, straight lines
    /// from one gap to the next.
    static func racingLine(_ puzzle: FlutterPuzzle, x: Double, time: Double) -> Double {
        let r = FlutterTuning.hitRadius
        var previousX = FlutterTuning.birdX
        var previousY = FlutterTuning.startY
        for gate in puzzle.gates {
            let enter = gate.minX - r
            let leave = gate.maxX + r
            if x < enter {
                let f = min(1, max(0, (x - previousX) / (enter - previousX)))
                return previousY + (gate.gapCenter(at: time) - previousY) * f
            }
            if x <= leave { return gate.gapCenter(at: time) }
            previousX = leave
            previousY = gate.gapCenter(at: time)
        }
        return previousY
    }

    /// A scripted flapper: flap (at most every 0.18 s) when below the gap centre just ahead,
    /// unless that flap would carry the bird into a top pipe; always flap when about to touch a bottom pipe.
    static func runBot(_ puzzle: FlutterPuzzle) -> FlutterModel {
        let t = FlutterTuning.self
        let r = t.hitRadius
        let apexTime = t.flapVelocity / t.gravity
        var model = FlutterModel(puzzle: puzzle)
        var lastFlap = -1.0
        for _ in 0..<Int(30 / Self.dt) {
            guard model.outcome == .playing else { break }
            let x = model.birdWorldX
            let aim = racingLine(puzzle, x: x + puzzle.speed * 0.25, time: model.time + 0.25) - 0.35
            var safe = true
            var s = 0.0
            while s <= 2 * apexTime && safe {
                let height = model.y + t.flapVelocity * s - t.gravity * s * s / 2
                let ahead = x + puzzle.speed * s
                for gate in puzzle.gates where gate.maxX + r >= ahead && gate.minX - r <= ahead {
                    if height + r >= gate.gapTop(at: model.time + s) - 0.04 { safe = false }
                }
                s += 1.0 / 60
            }
            let scraping = puzzle.gates.contains {
                $0.maxX + r >= x && $0.minX - r <= x && model.y < $0.gapBottom(at: model.time) + r + 0.12
            }
            if ((model.y < aim && safe) || scraping) && model.time - lastFlap >= 0.18 {
                model.flap()
                lastFlap = model.time
            }
            model.step(dt: dt)
        }
        return model
    }

    static func run(_ puzzle: FlutterPuzzle, flapEvery interval: Double?) -> FlutterModel {
        var model = FlutterModel(puzzle: puzzle)
        var next = 0.0
        for _ in 0..<Int(30 / Self.dt) {
            guard model.outcome == .playing else { break }
            if let interval, model.time >= next {
                model.flap()
                next += interval
            }
            model.step(dt: dt)
        }
        return model
    }

    /// One still gate, centred at `gapY`.
    private func course(gapY: Double = 3.4, gap: Double = 2.4, bonus: FlutterBonus? = nil) -> FlutterPuzzle {
        let gate = FlutterGate(x: 6, baseY: gapY, gapHeight: gap, amplitude: 0, phase: 0)
        return FlutterPuzzle(speed: 3, gates: [gate], bonus: bonus)
    }

    // MARK: - Generator

    @Test func tierTableMatchesSpec() {
        let rows = Tier.allCases.map { FlutterGenerator.params(for: $0) }
        #expect(rows.map(\.speed) == [3.4, 3.8, 4.2, 4.5, 4.8, 5.1])
        #expect(rows.map(\.gateCount) == [5, 5, 6, 6, 6, 7])
        #expect(rows.map(\.gapHeight) == [2.1, 1.95, 1.72, 1.6, 1.5, 1.42])
        #expect(rows.map(\.leadIn) == [2.1, 1.8, 1.4, 1.4, 1.4, 1.4])
        #expect(rows.map(\.hover) == [1.0, 0.6, 0, 0, 0, 0])
        #expect(FlutterGenerator.params(difficulty: 0) == rows[0])
        #expect(FlutterGenerator.params(difficulty: 1) == rows[5])
        for (a, b) in zip(rows, rows.dropFirst()) {
            #expect(b.speed > a.speed)
            #expect(b.gapHeight < a.gapHeight)
            #expect(b.swing > a.swing)
            #expect(b.minSwing > a.minSwing)
            #expect(b.gateCount >= a.gateCount)
        }
    }

    @Test func generatorIsDeterministic() {
        #expect(puzzle(seed: 42, tier: .four) == puzzle(seed: 42, tier: .four))
        #expect(puzzle(seed: 42, tier: .four) != puzzle(seed: 43, tier: .four))
    }

    @Test(arguments: tiers)
    func generatorKeepsEveryGapReachable(tier: Tier) throws {
        let p = FlutterGenerator.params(for: tier)
        let tune = FlutterTuning.self
        for seed in 0..<Self.seedCount {
            let course = puzzle(seed: seed, tier: tier)
            #expect(course.speed == p.speed)
            #expect(course.gates.count == p.gateCount)
            #expect(abs(course.gates[0].x - (tune.birdX + p.speed * p.leadIn)) < 1e-9)
            #expect(course.hover == p.hover)
            var previousY = tune.startY
            var previousBob = 0.0
            for (index, gate) in course.gates.enumerated() {
                #expect(gate.gapHeight == p.gapHeight)
                #expect(gate.amplitude == 0, "gaps never move")
                // The gap, wherever it bobs, stays clear of the floor and the ceiling.
                #expect(gate.baseY - gate.gapHeight / 2 - gate.amplitude >= tune.edgeMargin - 1e-9, "seed \(seed)")
                #expect(gate.baseY + gate.gapHeight / 2 + gate.amplitude <= tune.viewHeight - tune.edgeMargin + 1e-9, "seed \(seed)")
                if index > 0 {
                    #expect(abs(gate.x - course.gates[index - 1].x - p.spacing) < 1e-9)
                    #expect(abs(gate.baseY - previousY) <= p.swing + 1e-9)
                }
                // Reachable in the time between gates, even with both gaps at the far ends of their bobbing.
                let reach = FlutterGenerator.reach(freeTime: course.freeTime(before: index))
                let rise = gate.baseY - previousY + gate.amplitude + previousBob
                let drop = previousY - gate.baseY + gate.amplitude + previousBob
                #expect(rise <= reach.up + 1e-9, "gate \(index) rise \(rise) > \(reach.up), seed \(seed)")
                #expect(drop <= reach.down + 1e-9, "gate \(index) drop \(drop) > \(reach.down), seed \(seed)")
                previousY = gate.baseY
                previousBob = gate.amplitude
            }
            // The bonus sits just inside one lip of a later gap.
            let bonus = try #require(course.bonus)
            #expect(bonus.gateIndex >= 1 && bonus.gateIndex < p.gateCount)
            #expect(abs(abs(bonus.offset) - (p.gapHeight / 2 - tune.bonusInset)) < 1e-9)
        }
    }

    /// The bot must climb no faster than it can: steady flaps every 0.2 s climb faster than `climbRate`.
    @Test func climbRateIsAchievable() {
        let t = FlutterTuning.self
        let interval = 0.2
        let perFlap = t.flapVelocity * interval - t.gravity * interval * interval / 2
        #expect(perFlap / interval > t.climbRate)
        // Free-falling from rest for 0.4 s drops further than `dropRate` asks.
        #expect(t.gravity * 0.4 * 0.4 / 2 > t.dropRate * 0.4)
    }

    /// The course is game-paced: it lasts at most the reward minus 3 s at every tier.
    @Test(arguments: tiers)
    func courseLengthFitsReward(tier: Tier) {
        let reward = FlutterGame.descriptor.reward
        var longest = 0.0
        for seed in 0..<Self.seedCount { longest = max(longest, puzzle(seed: seed, tier: tier).finishTime) }
        print("Flutter tier \(tier.rawValue): course \(longest)s, reward \(reward)s")
        #expect(longest <= reward - 3)
        if tier == .one { #expect(longest >= 5) }
    }

    // MARK: - Rounds

    @Test(arguments: tiers)
    func scriptedFlapperWinsEveryRound(tier: Tier) {
        for seed in 0..<Self.seedCount {
            let course = puzzle(seed: seed, tier: tier)
            let model = Self.runBot(course)
            #expect(model.outcome == .won, "seed \(seed) hit gate \(model.hitGate ?? -1) bounds \(model.hitBounds)")
            #expect(model.passedGates == course.gates.count)
            #expect(abs(model.time - course.finishTime) < 0.02)
        }
    }

    @Test(arguments: tiers)
    func neverFlappingLoses(tier: Tier) {
        for seed in UInt64(0)..<100 {
            let model = Self.run(puzzle(seed: seed, tier: tier), flapEvery: nil)
            #expect(model.outcome == .lost)
            #expect(model.hitBounds && model.passedGates == 0, "seed \(seed)")
        }
    }

    @Test(arguments: tiers)
    func flappingNonStopHitsTheCeiling(tier: Tier) {
        for seed in UInt64(0)..<100 {
            let model = Self.run(puzzle(seed: seed, tier: tier), flapEvery: 0.1)
            #expect(model.outcome == .lost)
            #expect(model.hitBounds || model.hitGate != nil)
        }
    }

    // MARK: - Model

    @Test func flapSetsTheUpwardSpeedAndGravityPullsDown() {
        var model = FlutterModel(puzzle: course())
        #expect(model.vy == FlutterTuning.flapVelocity, "the round opens with a free flap")
        model.step(dt: 0.1)
        #expect(abs(model.vy - (FlutterTuning.flapVelocity - FlutterTuning.gravity * 0.1)) < 1e-9)
        model.step(dt: 0.5)
        #expect(model.vy < 0)
        model.flap()
        #expect(model.vy == FlutterTuning.flapVelocity)
        #expect(model.flapCount == 1)
        // A long fall is capped.
        for _ in 0..<40 { model.step(dt: Self.dt) }
        #expect(model.vy >= -FlutterTuning.maxFallSpeed)
    }

    @Test func theBirdHoversUntilItsFirstFlapOrTheHoverRunsOut() {
        let base = course()
        let hovering = FlutterPuzzle(speed: base.speed, gates: base.gates, bonus: nil, hover: 1)
        var model = FlutterModel(puzzle: hovering)
        #expect(model.vy == 0, "no free flap when it hovers")
        for _ in 0..<Int(0.9 / Self.dt) { model.step(dt: Self.dt) }
        #expect(model.isHovering && model.y == FlutterTuning.startY)
        for _ in 0..<Int(0.2 / Self.dt) { model.step(dt: Self.dt) }
        #expect(!model.isHovering && model.y < FlutterTuning.startY, "falls once the hover runs out")

        var flapped = FlutterModel(puzzle: hovering)
        flapped.step(dt: 0.2)
        flapped.flap()
        flapped.step(dt: 0.1)
        #expect(!flapped.isHovering && flapped.y > FlutterTuning.startY, "a flap ends the hover")
    }

    @Test func holdingTheGapCentrePassesTheGate() {
        let gate = course(gapY: FlutterTuning.startY)
        var model = FlutterModel(puzzle: gate)
        for _ in 0..<Int(10 / Self.dt) {
            guard model.outcome == .playing else { break }
            if model.y < FlutterTuning.startY - 0.35 && model.vy < 0 { model.flap() }
            model.step(dt: Self.dt)
        }
        #expect(model.outcome == .won)
        #expect(model.passedGates == 1)
        #expect(abs(model.time - gate.finishTime) < 0.02)
    }

    @Test func flyingIntoAPipeLoses() {
        // The gap is high up; a bird that keeps to the middle hits the lower pipe.
        var model = FlutterModel(puzzle: course(gapY: 5.6, gap: 1.8))
        for _ in 0..<Int(10 / Self.dt) {
            guard model.outcome == .playing else { break }
            if model.y < 3.2 && model.vy < 0 { model.flap() }
            model.step(dt: Self.dt)
        }
        #expect(model.outcome == .lost)
        #expect(model.hitGate == 0 && !model.hitBounds)
        // Contact when the bird's front reaches the pipe.
        let contact = (6 - FlutterTuning.pipeWidth / 2 - FlutterTuning.hitRadius - FlutterTuning.birdX) / 3
        #expect(abs(model.time - contact) < 0.02)
    }

    @Test func bonusIsCollectedOnce() throws {
        let t = FlutterTuning.self
        // A low-flying script: where is the bird when it reaches the gate's centre line?
        let low = 3.4 - 0.75
        func fly(_ puzzle: FlutterPuzzle, onStep: (FlutterModel) -> Void = { _ in }) -> FlutterModel {
            var model = FlutterModel(puzzle: puzzle)
            for _ in 0..<Int(10 / Self.dt) {
                guard model.outcome == .playing else { break }
                if model.y < low && model.vy < 0 { model.flap() }
                model.step(dt: Self.dt)
                onStep(model)
            }
            return model
        }
        var crossingY: Double?
        _ = fly(course(gapY: 3.4)) { if crossingY == nil, $0.birdWorldX >= 6 { crossingY = $0.y } }
        let offset = try #require(crossingY) - 3.4
        #expect(offset < 0, "flying low in the gap")

        // A diamond right there is collected, and pays only once.
        var awards = 0
        var wasEarned = false
        let model = fly(course(gapY: 3.4, bonus: FlutterBonus(gateIndex: 0, offset: offset))) {
            if $0.bonusEarned && !wasEarned { awards += 1 }
            wasEarned = $0.bonusEarned
        }
        #expect(model.outcome == .won)
        #expect(awards == 1)

        // Keeping to the middle of the gap misses a diamond tucked under the lip.
        let gate = course(gapY: 3.4, bonus: FlutterBonus(gateIndex: 0, offset: -(2.4 / 2 - t.bonusInset)))
        var safe = FlutterModel(puzzle: gate)
        for _ in 0..<Int(10 / Self.dt) {
            guard safe.outcome == .playing else { break }
            if safe.y < 3.4 - 0.35 && safe.vy < 0 { safe.flap() }
            safe.step(dt: Self.dt)
        }
        #expect(safe.outcome == .won)
        #expect(!safe.bonusEarned)
    }

    // MARK: - Rules without bonuses

    @Test(arguments: tiers)
    func noBonusDiamondWithoutBonuses(tier: Tier) {
        for seed in 0..<Self.seedCount {
            var rng = SeededRNG(seed: seed)
            let plain = FlutterGenerator.generate(difficulty: tier.difficulty, rng: &rng, bonuses: false)
            let normal = puzzle(seed: seed, tier: tier)
            #expect(plain.bonus == nil)
            #expect(plain.bonusPosition(at: 0) == nil)
            #expect(plain.gates == normal.gates && plain.speed == normal.speed)
        }
    }

    // MARK: - Points quality

    @Test func gateAccuracyIsOneAtTheCentreAndZeroAtTheLimit() {
        let gap = 2.0
        let limit = gap / 2 - FlutterTuning.hitRadius
        #expect(FlutterModel.accuracy(offset: 0, gapHeight: gap) == 1)
        #expect(abs(FlutterModel.accuracy(offset: limit / 2, gapHeight: gap) - 0.5) < 1e-9)
        #expect(abs(FlutterModel.accuracy(offset: -limit / 4, gapHeight: gap) - 0.75) < 1e-9)
        #expect(FlutterModel.accuracy(offset: limit, gapHeight: gap) == 0)
        #expect(FlutterModel.accuracy(offset: -limit - 0.5, gapHeight: gap) == 0)
    }

    @Test func winQualityIsTheAccuracyAtTheGatesCentreLine() {
        let gate = course(gapY: FlutterTuning.startY)
        var model = FlutterModel(puzzle: gate)
        var crossingY: Double?
        for _ in 0..<Int(10 / Self.dt) {
            guard model.outcome == .playing else { break }
            if model.y < FlutterTuning.startY - 0.35 && model.vy < 0 { model.flap() }
            model.step(dt: Self.dt)
            if crossingY == nil, model.birdWorldX >= 6 { crossingY = model.y }
        }
        #expect(model.outcome == .won)
        #expect(model.gateAccuracies.count == 1)
        let expected = FlutterModel.accuracy(offset: (crossingY ?? 0) - FlutterTuning.startY, gapHeight: 2.4)
        #expect(abs(model.quality - expected) < 1e-9)
        #expect(model.quality > 0 && model.quality <= 1)
    }

    @Test(arguments: tiers)
    func scriptedWinsAverageTheirGates(tier: Tier) {
        var wins = 0
        for seed in UInt64(0)..<40 {
            let model = Self.runBot(puzzle(seed: seed, tier: tier))
            if model.outcome == .won {
                wins += 1
                #expect(model.gateAccuracies.count == model.puzzle.gates.count)
                let mean = model.gateAccuracies.reduce(0, +) / Double(model.gateAccuracies.count)
                #expect(abs(model.quality - mean) < 1e-9)
                #expect(model.quality > 0.3 && model.quality <= 1, "seed \(seed) quality \(model.quality)")
            } else {
                #expect(abs(model.quality - Double(model.passedGates) / Double(model.puzzle.gates.count)) < 1e-9)
            }
        }
        #expect(wins > 20)
    }

    @Test func lossReportsTheShareOfGatesPassed() {
        // The first gap is at the start height; the second sits high up, so a bird that holds its height hits it.
        let gates = [
            FlutterGate(x: 6, baseY: 3.4, gapHeight: 2.4, amplitude: 0, phase: 0),
            FlutterGate(x: 12, baseY: 5.8, gapHeight: 1.6, amplitude: 0, phase: 0),
        ]
        var model = FlutterModel(puzzle: FlutterPuzzle(speed: 3, gates: gates, bonus: nil))
        for _ in 0..<Int(10 / Self.dt) {
            guard model.outcome == .playing else { break }
            if model.y < 3.05 && model.vy < 0 { model.flap() }
            model.step(dt: Self.dt)
        }
        #expect(model.outcome == .lost)
        #expect(model.passedGates == 1 && model.hitGate == 1)
        #expect(model.quality == 0.5)

        // Never flapping falls before the first gate: nothing to show.
        #expect(Self.run(puzzle(seed: 1, tier: .one), flapEvery: nil).quality == 0)
    }
}
