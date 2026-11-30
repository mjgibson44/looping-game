import Foundation
import Testing
@testable import LoopingGame

struct SharpshooterTests {
    private let dt = 1.0 / 120

    private func puzzle(seed: UInt64, tier: Tier, bonuses: Bool = true) -> SharpshooterPuzzle {
        var rng = SeededRNG(seed: seed)
        return SharpshooterGenerator.make(difficulty: tier.difficulty, rng: &rng, bonuses: bonuses)
    }

    /// Still targets at `at`, one up at a time.
    private func single(at: CGPoint, count: Int = 1, spare: Int = 0, limit: Double = 5) -> SharpshooterPuzzle {
        SharpshooterPuzzle(
            targets: Array(repeating: .init(spots: [at], velocity: .zero), count: count),
            visible: 1, radius: 0.08, spareShots: spare, timeLimit: limit, grace: 0
        )
    }

    // MARK: - Generator

    @Test func generatorIsDeterministic() {
        #expect(puzzle(seed: 42, tier: .three) == puzzle(seed: 42, tier: .three))
        #expect(puzzle(seed: 42, tier: .three) != puzzle(seed: 43, tier: .three))
    }

    @Test func tierTableMatchesSpec() {
        let rows = Tier.allCases.map { SharpshooterGenerator.settings(for: $0) }
        #expect(rows.map(\.count) == [5, 6, 6, 6, 7, 7])
        #expect(rows.map(\.visible) == [1, 2, 2, 3, 3, 3])
        #expect(rows.map(\.radius) == [0.09, 0.08, 0.074, 0.068, 0.062, 0.056])
        #expect(rows.map(\.speed) == [0, 0, 0.08, 0.12, 0.16, 0.2])
        #expect(rows.map(\.spareShots) == [3, 3, 2, 2, 2, 1])
        #expect(rows.map(\.grace) == [1, 0.6, 0, 0, 0, 0])
    }

    @Test func roundFitsInsideTheReward() {
        let reward = SharpshooterGame.descriptor.reward
        for tier in Tier.allCases {
            let s = SharpshooterGenerator.settings(for: tier)
            #expect(s.grace + s.timeLimit <= reward - 3 + 1e-9, "tier \(tier.rawValue)")
        }
    }

    @Test func spotsStayInsideTheRange() throws {
        for tier in Tier.allCases {
            for seed in UInt64(0)..<200 {
                let p = puzzle(seed: seed, tier: tier)
                for target in p.targets {
                    for spot in target.spots {
                        #expect(spot.x - p.radius >= 0 && spot.x + p.radius <= 1)
                        #expect(spot.y - p.radius >= 0 && spot.y + p.radius <= 1)
                    }
                }
                let bonus = try #require(p.bonus)
                #expect((1..<p.count).contains(bonus.afterHits))
                #expect(puzzle(seed: seed, tier: tier, bonuses: false).bonus == nil)
            }
        }
    }

    // MARK: - Model

    @Test func newTargetsAreClearOfEachOtherAndTheCrosshair() {
        for tier in Tier.allCases {
            for seed in UInt64(0)..<200 {
                let model = SharpshooterModel(puzzle: puzzle(seed: seed, tier: tier))
                #expect(model.targets.count == min(model.puzzle.visible, model.puzzle.count))
                for t in model.targets {
                    #expect(SharpshooterModel.distance(t.position, model.crosshair) > model.puzzle.radius)
                }
                let ts = model.targets
                for i in ts.indices {
                    for j in ts.indices where j > i {
                        #expect(SharpshooterModel.distance(ts[i].position, ts[j].position) > 2 * model.puzzle.radius)
                    }
                }
            }
        }
    }

    @Test(arguments: [0.2, 0.36, 0.52, 0.68, 0.84, 1.0])  // one per tier
    func aCompetentPlayerWinsWithTimeToSpare(difficulty: Double) {
        let tier = Tier(difficulty: difficulty)
        let limit = SharpshooterGenerator.settings(for: tier).timeLimit
        for seed in UInt64(0)..<300 {
            var model = SharpshooterModel(puzzle: puzzle(seed: seed, tier: tier))
            let clock = play(&model)
            #expect(model.outcome == .won, "seed \(seed) tier \(tier.rawValue)")
            #expect(clock <= limit - 2, "seed \(seed) tier \(tier.rawValue): \(clock)s")
        }
    }

    @Test func movingTargetsStayInsideTheRange() {
        var model = SharpshooterModel(puzzle: puzzle(seed: 5, tier: .six))
        let r = model.puzzle.radius
        for _ in 0..<(120 * 6) {
            model.step(dt: dt)
            for t in model.targets {
                #expect(t.position.x >= r - 1e-9 && t.position.x <= 1 - r + 1e-9)
                #expect(t.position.y >= r - 1e-9 && t.position.y <= 1 - r + 1e-9)
            }
        }
    }

    @Test func stickMovesTheCrosshairFasterWhenPushedFurther() {
        var full = SharpshooterModel(puzzle: single(at: CGPoint(x: 0.9, y: 0.9)))
        var half = full
        full.setStick(x: 1, y: 0)
        half.setStick(x: 0.5, y: 0)
        for _ in 0..<12 {
            full.step(dt: dt)
            half.step(dt: dt)
        }
        let fullMove = Double(full.crosshair.x) - 0.5
        let halfMove = Double(half.crosshair.x) - 0.5
        #expect(abs(fullMove - SharpshooterPuzzle.aimSpeed * 0.1) < 1e-9)
        #expect(abs(halfMove - fullMove / 4) < 1e-9)
        #expect(full.crosshair.y == 0.5)
    }

    @Test func crosshairStaysOnTheRange() {
        var model = SharpshooterModel(puzzle: single(at: CGPoint(x: 0.9, y: 0.9)))
        model.setStick(x: -1, y: -1)
        for _ in 0..<240 { model.step(dt: dt) }
        let edge = SharpshooterPuzzle.crosshairMargin
        #expect(model.crosshair == CGPoint(x: edge, y: edge))
    }

    @Test func hittingTheLastTargetWins() {
        var model = SharpshooterModel(puzzle: single(at: CGPoint(x: 0.8, y: 0.5)))
        model.setStick(x: 1, y: 0)
        while model.crosshair.x < 0.8 { model.step(dt: dt) }
        model.setStick(x: 0, y: 0)
        model.fire()
        #expect(model.outcome == .won)
        #expect(model.hits == 1)
        #expect(model.quality == 1)
    }

    @Test func aMissCostsAShotAndRunningShortLoses() {
        var model = SharpshooterModel(puzzle: single(at: CGPoint(x: 0.85, y: 0.5), spare: 1))
        model.fire()
        #expect(model.outcome == .playing)
        #expect(model.shotsLeft == 1)
        #expect(model.marks.last?.kind == .miss)
        model.fire()
        #expect(model.outcome == .lost)
        #expect(model.quality == 0)
    }

    @Test func theClockRunningOutLoses() {
        var model = SharpshooterModel(puzzle: single(at: CGPoint(x: 0.85, y: 0.5), limit: 2))
        for _ in 0..<239 { model.step(dt: dt) }
        #expect(model.outcome == .playing)
        model.step(dt: dt)
        model.step(dt: dt)
        #expect(model.outcome == .lost)
    }

    @Test func theClockWaitsForTheFirstMoveDuringTheGracePeriod() {
        var model = SharpshooterModel(puzzle: puzzle(seed: 1, tier: .one))
        for _ in 0..<60 { model.step(dt: dt) }
        #expect(model.clock == 0)
        model.setStick(x: 0.5, y: 0)
        for _ in 0..<60 { model.step(dt: dt) }
        #expect(abs(model.clock - 0.5) < 1e-9)

        var idle = SharpshooterModel(puzzle: puzzle(seed: 1, tier: .one))
        for _ in 0..<240 { idle.step(dt: dt) }
        #expect(abs(idle.clock - (2 - idle.puzzle.grace)) < 1e-6)
    }

    @Test func theBonusTargetShowsAfterItsHitAndPaysWhenShot() throws {
        let base = puzzle(seed: 9, tier: .one)
        let bonus = try #require(base.bonus)
        var model = SharpshooterModel(puzzle: base)
        var steps = 0
        while model.hits < bonus.afterHits && steps < 120 * 10 {
            let target = model.targets[0]
            steer(&model, to: target.position)
            if SharpshooterModel.distance(target.position, model.crosshair) < 0.02 { model.fire() }
            model.step(dt: dt)
            steps += 1
        }
        let at = try #require(model.bonusPosition)
        while SharpshooterModel.distance(at, model.crosshair) > 0.01 {
            steer(&model, to: at)
            model.step(dt: dt)
        }
        model.fire()
        #expect(model.bonusEarned)
        #expect(model.bonusPosition == nil)
        #expect(model.hits == bonus.afterHits, "the bonus shot isn't a target hit")
    }

    @Test func theBonusTargetLeavesOnItsOwn() {
        var p = single(at: CGPoint(x: 0.8, y: 0.5), count: 2)
        p.bonus = .init(afterHits: 1, spots: [CGPoint(x: 0.2, y: 0.2)])
        var model = SharpshooterModel(puzzle: p)
        model.setStick(x: 1, y: 0)
        while model.crosshair.x < 0.8 { model.step(dt: dt) }
        model.setStick(x: 0, y: 0)
        model.fire()
        #expect(model.bonusPosition != nil)
        for _ in 0..<(Int(SharpshooterPuzzle.bonusDuration * 120) + 2) { model.step(dt: dt) }
        #expect(model.bonusPosition == nil)
        #expect(model.outcome == .playing)
    }

    // MARK: - A simulated player

    /// Steers at `goal` the way a thumb would: hard when far, gently when close.
    private func steer(_ model: inout SharpshooterModel, to goal: CGPoint) {
        let dx = Double(goal.x - model.crosshair.x)
        let dy = Double(goal.y - model.crosshair.y)
        let d = hypot(dx, dy)
        guard d > 1e-6 else { model.setStick(x: 0, y: 0); return }
        let push = min(1, (d / 0.25).squareRoot())
        model.setStick(x: dx / d * push, y: dy / d * push)
    }

    /// A competent player: takes `reaction` seconds to spot each new target, steers to the nearest
    /// one (leading a moving one), fires once the crosshair is well inside it and taps no faster than
    /// every 0.15s. Returns the seconds on the clock when the round ended.
    private func play(_ model: inout SharpshooterModel, reaction: Double = 0.3) -> Double {
        var wait = reaction + 0.1
        var cooldown = 0.0
        var steps = 0
        while model.outcome == .playing && steps < 120 * 30 {
            wait -= dt
            cooldown -= dt
            let crosshair = model.crosshair
            let target = model.targets.min {
                SharpshooterModel.distance($0.position, crosshair) < SharpshooterModel.distance($1.position, crosshair)
            }
            if wait <= 0, let target {
                let lead = 0.25 / SharpshooterPuzzle.aimSpeed
                steer(&model, to: CGPoint(x: target.position.x + target.velocity.x * lead,
                                          y: target.position.y + target.velocity.y * lead))
                if SharpshooterModel.distance(target.position, model.crosshair) < model.puzzle.radius * 0.5, cooldown <= 0 {
                    let before = model.hits
                    model.fire()
                    cooldown = 0.15
                    if model.hits > before { wait = reaction }
                }
            } else {
                model.setStick(x: 0, y: 0)
            }
            model.step(dt: dt)
            steps += 1
        }
        return model.clock
    }
}
