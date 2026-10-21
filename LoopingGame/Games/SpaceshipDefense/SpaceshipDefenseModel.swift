import Foundation

/// Deterministic simulation for Spaceship Defense. The ship sits at the origin and auto-fires
/// along its heading; asteroids drift straight inward from the rim. A small bonus rock crosses a
/// top corner once per round: shooting it earns a bonus, missing it costs nothing.
///
/// In Infinite (`init(endlessSeed:)`) the asteroids never stop: each is generated as the one before
/// it appears, with the settings for the current play time (`SpaceshipDefenseGenerator.endlessSettings`:
/// the `InfiniteRamp` tier, then faster and closer together past tier 6), and the round only ends
/// when one reaches the ship.
struct SpaceshipDefenseModel {
    enum Outcome: Equatable { case playing, won, lost }

    struct Asteroid: Identifiable, Equatable {
        let id: Int
        let aim: Double
        let radius: Double
        let speed: Double
        let shape: [Double]
        let spin: Double
        var distance: Double
        var rotation: Double = 0

        var position: (x: Double, y: Double) {
            let heading = SpaceshipDefensePuzzle.heading(forAim: aim)
            return (cos(heading) * distance, sin(heading) * distance)
        }
    }

    struct Bullet: Equatable {
        var x: Double
        var y: Double
        let dx: Double
        let dy: Double
    }

    struct Explosion: Equatable {
        let x: Double
        let y: Double
        let size: Double
        var age: Double = 0
        /// The bonus rock's, drawn in the bonus colour.
        var bonus = false
    }

    static let explosionDuration = 0.45
    /// Once the player clears the field, the next asteroid arrives this soon instead of on its
    /// scheduled time, so fast shooting finishes the round faster.
    static let clearedFieldBeat = 0.2

    private(set) var puzzle: SpaceshipDefensePuzzle
    /// Infinite: the generator for the asteroids still to come. Nil in a normal round.
    private var endlessRNG: SeededRNG?
    /// Heading as a fraction of a turn in 0..<1 (0 = up, clockwise).
    private(set) var aim: Double = 0
    private(set) var time: Double = 0
    /// Clock the spawn schedule runs on. It jumps ahead whenever the field is cleared early.
    private(set) var spawnClock: Double = 0
    private(set) var asteroids: [Asteroid] = []
    private(set) var bullets: [Bullet] = []
    private(set) var explosions: [Explosion] = []
    private(set) var spawned = 0
    private(set) var destroyed = 0
    /// Points duel: `shotQuality` of each asteroid destroyed, in the order they were.
    private(set) var shotQualities: [Double] = []
    private(set) var outcome: Outcome = .playing
    /// Seconds since the bonus rock appeared, while it is on the field.
    private(set) var bonusAge: Double?
    private var bonusAppeared = false
    /// The bonus rock was shot. The view awards the bonus once when this turns true.
    private(set) var bonusEarned = false
    /// Counts down to the next shot. The first shot comes shortly after the round starts.
    private var fireCooldown = 0.2

    init(puzzle: SpaceshipDefensePuzzle) {
        self.puzzle = puzzle
    }

    /// An Infinite round: asteroids keep coming, faster as play goes on, until one gets through.
    init(endlessSeed seed: UInt64) {
        puzzle = SpaceshipDefenseGenerator.endlessPuzzle()
        endlessRNG = SeededRNG(seed: seed)
        queueEndlessSpawn()
    }

    var isEndless: Bool { endlessRNG != nil }

    /// The tier the asteroids are coming at (Infinite steps it up with play time).
    var endlessTier: Tier { InfiniteRamp.tier(at: time) }

    var heading: Double { SpaceshipDefensePuzzle.heading(forAim: aim) }

    /// Where the bonus rock is, while it is on the field.
    var bonusPosition: (x: Double, y: Double)? {
        bonusAge.flatMap { puzzle.bonusPosition(age: $0) }
    }

    /// Points the ship at `value` turns, wrapping round so the ship can spin endlessly.
    mutating func setAim(_ value: Double) {
        guard outcome == .playing else { return }
        let wrapped = value.truncatingRemainder(dividingBy: 1)
        aim = wrapped < 0 ? wrapped + 1 : wrapped
    }

    /// Rotates the ship by `turns` (positive is clockwise).
    mutating func turn(by turns: Double) {
        setAim(aim + turns)
    }

    mutating func step(dt: Double) {
        guard outcome == .playing else {
            ageExplosions(dt)
            return
        }
        time += dt
        spawnClock += dt
        ageExplosions(dt)
        skipAheadIfCleared()
        spawnDue()
        queueEndlessSpawn()
        moveBonusRock(dt)

        for index in asteroids.indices {
            asteroids[index].distance -= asteroids[index].speed * dt
            asteroids[index].rotation += asteroids[index].spin * dt
        }

        fireCooldown -= dt
        if fireCooldown <= 0 {
            fire()
            fireCooldown += puzzle.fireInterval
        }

        moveBulletsAndResolveHits(dt)

        if !isEndless, destroyed == puzzle.count {
            outcome = .won
            return
        }

        let shipRadius = SpaceshipDefensePuzzle.shipRadius
        if asteroids.contains(where: { $0.distance <= shipRadius + $0.radius }) {
            explosions.append(Explosion(x: 0, y: 0, size: shipRadius * 1.6))
            outcome = .lost
        }
    }

    // MARK: - Points duel

    /// Which way round a shot is scored. True: the closer an asteroid got to the ship before it was
    /// blown up, the more it scores (risk for reward). False flips it, so shooting them early scores.
    static let closerScoresMore = true

    /// How close an asteroid of `radius` was when it was destroyed `distance` from the ship's
    /// centre: 1 right at the ship (the distance where it would hit), falling linearly to 0 at its
    /// spawn distance. Scored the way `closerScoresMore` says.
    static func shotQuality(distance: Double, radius: Double) -> Double {
        let spawnDistance = SpaceshipDefensePuzzle.playRadius + radius
        let closeness = min(1, max(0, (spawnDistance - distance) / SpaceshipDefensePuzzle.travelDistance(radius: radius)))
        return closerScoresMore ? closeness : 1 - closeness
    }

    /// Points duel quality: on a win, the average `shotQuality` over the asteroids; otherwise the
    /// share of them destroyed.
    var quality: Double {
        guard puzzle.count > 0 else { return 0 }
        let count = Double(puzzle.count)
        guard outcome == .won else { return Double(destroyed) / count }
        return shotQualities.reduce(0, +) / count
    }

    // MARK: - Internals

    private mutating func ageExplosions(_ dt: Double) {
        for index in explosions.indices { explosions[index].age += dt }
        explosions.removeAll { $0.age >= Self.explosionDuration }
    }

    /// After the first kill, an empty field brings the rest of the schedule forward (keeping
    /// the gaps between the remaining asteroids) so the next one is at most a beat away.
    private mutating func skipAheadIfCleared() {
        guard destroyed > 0, asteroids.isEmpty, spawned < puzzle.count else { return }
        spawnClock = max(spawnClock, puzzle.spawns[spawned].time - Self.clearedFieldBeat)
    }

    /// Infinite keeps the next asteroid on the schedule, so there is always one to come.
    private mutating func queueEndlessSpawn() {
        guard var rng = endlessRNG, spawned == puzzle.spawns.count else { return }
        let next = SpaceshipDefenseGenerator.nextEndlessSpawn(after: puzzle.spawns.last, elapsed: time, rng: &rng)
        puzzle.spawns.append(next)
        endlessRNG = rng
    }

    private mutating func spawnDue() {
        while spawned < puzzle.count, puzzle.spawns[spawned].time <= spawnClock {
            let spawn = puzzle.spawns[spawned]
            asteroids.append(Asteroid(
                id: spawned,
                aim: spawn.aim,
                radius: spawn.radius,
                speed: spawn.speed,
                shape: spawn.shape,
                spin: spawn.spin,
                distance: SpaceshipDefensePuzzle.playRadius + spawn.radius
            ))
            spawned += 1
        }
    }

    /// The bonus rock enters with its asteroid and leaves once it has crossed the corner.
    private mutating func moveBonusRock(_ dt: Double) {
        if let age = bonusAge {
            let next = age + dt
            bonusAge = next <= SpaceshipDefensePuzzle.bonusDuration ? next : nil
        } else if !bonusAppeared, let bonus = puzzle.bonus, spawned > bonus.appearsWith {
            bonusAppeared = true
            bonusAge = 0
        }
    }

    private mutating func fire() {
        let h = heading
        let nose = SpaceshipDefensePuzzle.shipRadius
        bullets.append(Bullet(x: cos(h) * nose, y: sin(h) * nose, dx: cos(h), dy: sin(h)))
    }

    private mutating func moveBulletsAndResolveHits(_ dt: Double) {
        let move = puzzle.bulletSpeed * dt
        let range = puzzle.bulletRange
        var survivors: [Bullet] = []
        survivors.reserveCapacity(bullets.count)
        for var bullet in bullets {
            bullet.x += bullet.dx * move
            bullet.y += bullet.dy * move
            if hypot(bullet.x, bullet.y) > range { continue }
            if let hit = asteroids.firstIndex(where: { asteroid in
                let p = asteroid.position
                return hypot(p.x - bullet.x, p.y - bullet.y) <= asteroid.radius + SpaceshipDefensePuzzle.bulletRadius
            }) {
                let asteroid = asteroids.remove(at: hit)
                let p = asteroid.position
                explosions.append(Explosion(x: p.x, y: p.y, size: asteroid.radius))
                destroyed += 1
                shotQualities.append(Self.shotQuality(distance: asteroid.distance, radius: asteroid.radius))
                continue
            }
            if let p = bonusPosition,
               hypot(p.x - bullet.x, p.y - bullet.y) <= SpaceshipDefensePuzzle.bonusRadius + SpaceshipDefensePuzzle.bulletRadius {
                explosions.append(Explosion(x: p.x, y: p.y, size: SpaceshipDefensePuzzle.bonusRadius, bonus: true))
                bonusAge = nil
                bonusEarned = true
                continue
            }
            survivors.append(bullet)
        }
        bullets = survivors
    }
}
