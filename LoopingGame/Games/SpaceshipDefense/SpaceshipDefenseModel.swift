import Foundation

/// Deterministic simulation for Spaceship Defense. The ship sits at the origin and auto-fires
/// along its heading; asteroids drift straight inward from the rim.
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
    }

    static let explosionDuration = 0.45

    let puzzle: SpaceshipDefensePuzzle
    /// Slider value 0...1 (0 = up, clockwise).
    private(set) var aim: Double = 0
    private(set) var time: Double = 0
    private(set) var asteroids: [Asteroid] = []
    private(set) var bullets: [Bullet] = []
    private(set) var explosions: [Explosion] = []
    private(set) var spawned = 0
    private(set) var destroyed = 0
    private(set) var outcome: Outcome = .playing
    /// Counts down to the next shot. The first shot comes shortly after the round starts.
    private var fireCooldown = 0.2

    init(puzzle: SpaceshipDefensePuzzle) {
        self.puzzle = puzzle
    }

    var heading: Double { SpaceshipDefensePuzzle.heading(forAim: aim) }

    mutating func setAim(_ value: Double) {
        guard outcome == .playing else { return }
        aim = min(max(value, 0), 1)
    }

    mutating func step(dt: Double) {
        guard outcome == .playing else {
            ageExplosions(dt)
            return
        }
        time += dt
        ageExplosions(dt)
        spawnDue()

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

        if destroyed == puzzle.count {
            outcome = .won
            return
        }

        let shipRadius = SpaceshipDefensePuzzle.shipRadius
        if asteroids.contains(where: { $0.distance <= shipRadius + $0.radius }) {
            explosions.append(Explosion(x: 0, y: 0, size: shipRadius * 1.6))
            outcome = .lost
        }
    }

    // MARK: - Internals

    private mutating func ageExplosions(_ dt: Double) {
        for index in explosions.indices { explosions[index].age += dt }
        explosions.removeAll { $0.age >= Self.explosionDuration }
    }

    private mutating func spawnDue() {
        while spawned < puzzle.count, puzzle.spawns[spawned].time <= time {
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
                continue
            }
            survivors.append(bullet)
        }
        bullets = survivors
    }
}
