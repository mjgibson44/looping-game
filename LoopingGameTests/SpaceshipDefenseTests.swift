import Foundation
import Testing
@testable import LoopingGame

struct SpaceshipDefenseTests {
    nonisolated private static let difficulties: [Double] = [0, 0.35, 0.55, 0.75, 1]

    private func puzzle(seed: UInt64, difficulty: Double) -> SpaceshipDefensePuzzle {
        var rng = SeededRNG(seed: seed)
        return SpaceshipDefenseGenerator.make(difficulty: difficulty, rng: &rng)
    }

    // MARK: - Generator

    @Test func generatorIsDeterministic() {
        #expect(puzzle(seed: 42, difficulty: 0.35) == puzzle(seed: 42, difficulty: 0.35))
        #expect(puzzle(seed: 42, difficulty: 0.35) != puzzle(seed: 43, difficulty: 0.35))
    }

    @Test func tierTableMatchesSpec() {
        let rows = Tier.allCases.map { SpaceshipDefenseGenerator.settings(for: $0) }
        #expect(rows.map(\.count) == [8, 9, 10, 12])
        #expect(rows.map(\.speed) == [0.33, 0.36, 0.39, 0.42])
        #expect(rows.map(\.baseGap) == [0.75, 0.65, 0.55, 0.45])
        #expect(rows.map(\.radius) == [0.088, 0.085, 0.080, 0.072])
        for tier in Tier.allCases {
            let p = puzzle(seed: 1, difficulty: tier.difficulty)
            #expect(p.count == rows[tier.rawValue - 1].count)
            #expect(p.spawns.allSatisfy { $0.speed == rows[tier.rawValue - 1].speed && $0.radius == rows[tier.rawValue - 1].radius })
        }
    }

    @Test(arguments: difficulties)
    func spawnScheduleIsSurvivable(difficulty: Double) {
        for seed in UInt64(0)..<600 {
            let p = puzzle(seed: seed, difficulty: difficulty)
            #expect((8...12).contains(p.count))
            #expect(p.spawns.first!.time >= SpaceshipDefenseGenerator.leadIn)
            for spawn in p.spawns {
                #expect(spawn.aim >= 0 && spawn.aim < 1)
                #expect(spawn.speed > 0)
                // The first asteroid must be reachable from the starting heading (up) with time to spare.
            }
            let first = p.spawns[0]
            // (Tier 4's speed leaves ~0.35s of slack in the worst case, so no extra margin is asserted.)
            #expect(p.arrivalTime(of: first) - first.time >= p.requiredGap(from: 0, to: first.aim))
            for i in 1..<p.count {
                let a = p.spawns[i - 1], b = p.spawns[i]
                #expect(b.time > a.time, "spawns are staggered")
                // Arrivals keep spawn order and are separated by at least the time needed to swing the
                // slider across, wait for the next shot and let the bullet fly the full range.
                let gap = p.arrivalTime(of: b) - p.arrivalTime(of: a)
                #expect(gap >= p.requiredGap(from: a.aim, to: b.aim) - 1e-9, "seed \(seed) d \(difficulty) i \(i)")
                #expect(SpaceshipDefensePuzzle.circularDistance(a.aim, b.aim) >= SpaceshipDefensePuzzle.minSeparation - 1e-9)
            }
        }
    }

    @Test func roundLengthIsReasonable() {
        for seed in UInt64(0)..<200 {
            let p = puzzle(seed: seed, difficulty: 0.35)
            let lastSpawn = p.spawns.last!.time
            #expect(lastSpawn > 4 && lastSpawn < 18, "last spawn at \(lastSpawn)")
        }
    }

    // MARK: - Model

    private func singleAsteroid(aim: Double, time: Double = 0, radius: Double = 0.09, speed: Double = 0.2) -> SpaceshipDefensePuzzle {
        SpaceshipDefensePuzzle(
            spawns: [.init(time: time, aim: aim, speed: speed, radius: radius, shape: [1, 1, 1], spin: 0)],
            fireInterval: 0.35, bulletSpeed: 2.2, bulletRange: 0.95
        )
    }

    @Test func asteroidHittingShipLoses() {
        // Ship faces up (aim 0), the asteroid comes from below and nobody turns.
        var model = SpaceshipDefenseModel(puzzle: singleAsteroid(aim: 0.5))
        var steps = 0
        while model.outcome == .playing && steps < 120 * 20 {
            model.step(dt: 1.0 / 120)
            steps += 1
        }
        #expect(model.outcome == .lost)
        #expect(model.destroyed == 0)
        let expected = SpaceshipDefensePuzzle.travelDistance(radius: 0.09) / 0.2
        #expect(abs(model.time - expected) < 0.02)
    }

    @Test func noCollisionBeforeContact() {
        var model = SpaceshipDefenseModel(puzzle: singleAsteroid(aim: 0.5))
        let contact = SpaceshipDefensePuzzle.travelDistance(radius: 0.09) / 0.2
        while model.time < contact - 0.05 { model.step(dt: 1.0 / 120) }
        #expect(model.outcome == .playing)
        #expect(model.asteroids.count == 1)
    }

    @Test func aimedGunDestroysAsteroidAndWins() {
        var model = SpaceshipDefenseModel(puzzle: singleAsteroid(aim: 0.3))
        model.setAim(0.3)
        var steps = 0
        while model.outcome == .playing && steps < 120 * 20 {
            model.step(dt: 1.0 / 120)
            steps += 1
        }
        #expect(model.outcome == .won)
        #expect(model.destroyed == 1)
        #expect(model.time < 2)
        #expect(!model.explosions.isEmpty)
    }

    @Test func bulletsHaveFiniteRange() {
        // Aim at an empty direction: bullets must vanish once they leave the range.
        var model = SpaceshipDefenseModel(puzzle: singleAsteroid(aim: 0.5, time: 100))
        for _ in 0..<(120 * 3) { model.step(dt: 1.0 / 120) }
        let maxAlive = Int((0.95 / 2.2) / 0.35) + 1
        #expect(model.bullets.count <= maxAlive)
        #expect(model.bullets.allSatisfy { hypot($0.x, $0.y) <= 0.95 })
    }

    @Test func slightlyOffAimStillHitsButFarOffMisses() {
        // Within the hit tolerance near the rim.
        var near = SpaceshipDefenseModel(puzzle: singleAsteroid(aim: 0.3))
        near.setAim(0.3 + 0.01)  // 3.6°
        for _ in 0..<(120 * 2) { near.step(dt: 1.0 / 120) }
        #expect(near.destroyed == 1)

        var far = SpaceshipDefenseModel(puzzle: singleAsteroid(aim: 0.3))
        far.setAim(0.3 + 0.12)  // 43°
        for _ in 0..<(120 * 2) { far.step(dt: 1.0 / 120) }
        #expect(far.destroyed == 0)
    }

    @Test func aimIsClampedAndFrozenAfterOutcome() {
        var model = SpaceshipDefenseModel(puzzle: singleAsteroid(aim: 0.5))
        model.setAim(1.4)
        #expect(model.aim == 1)
        model.setAim(-1)
        #expect(model.aim == 0)
        while model.outcome == .playing { model.step(dt: 1.0 / 120) }
        model.setAim(0.7)
        #expect(model.aim == 0)
    }

    // MARK: - Scripted player

    /// Aims at the nearest asteroid, turning the slider no faster than a human (360°/s).
    private func playWithBot(_ puzzle: SpaceshipDefensePuzzle, turnRate: Double = SpaceshipDefensePuzzle.assumedTurnRate) -> SpaceshipDefenseModel {
        var model = SpaceshipDefenseModel(puzzle: puzzle)
        let dt = 1.0 / 120
        var aim = 0.0
        var steps = 0
        while model.outcome == .playing && steps < 120 * 120 {
            if let target = model.asteroids.min(by: { $0.distance < $1.distance }) {
                // Either end of the slider can point straight up; pick the reachable copy closest to us.
                let candidates = [target.aim - 1, target.aim, target.aim + 1].filter { (0...1).contains($0) }
                let goal = candidates.min(by: { abs($0 - aim) < abs($1 - aim) })!
                let maxMove = turnRate * dt
                aim += min(max(goal - aim, -maxMove), maxMove)
            }
            model.setAim(aim)
            model.step(dt: dt)
            steps += 1
        }
        return model
    }

    @Test(arguments: difficulties)
    func nearestThreatBotWins(difficulty: Double) {
        for seed in UInt64(0)..<300 {
            let model = playWithBot(puzzle(seed: seed, difficulty: difficulty))
            #expect(model.outcome == .won, "seed \(seed) difficulty \(difficulty)")
            #expect(model.destroyed == model.puzzle.count)
        }
    }

    @Test func idleShipLoses() {
        for seed in UInt64(0)..<50 {
            var model = SpaceshipDefenseModel(puzzle: puzzle(seed: seed, difficulty: 0.35))
            while model.outcome == .playing && model.time < 60 { model.step(dt: 1.0 / 120) }
            #expect(model.outcome == .lost)
        }
    }
}
