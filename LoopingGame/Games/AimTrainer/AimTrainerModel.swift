import Foundation

struct AimTrainerSpawn: Equatable {
    /// Row-major cell index in the 8x8 grid.
    let cell: Int
    /// Seconds from the start of the round (includes the lead-in).
    let time: Double
}

struct AimTrainerPuzzle {
    static let columns = 8
    static let rows = 8
    static var cellCount: Int { columns * rows }

    let spawns: [AimTrainerSpawn]
    /// Seconds each dot stays up.
    let lifetime: Double
    /// Seconds between consecutive spawns.
    let interval: Double
    /// Quiet time before the first dot.
    let leadIn: Double
    /// Drawn dot size relative to the normal size (1).
    let dotScale: Double

    var dotCount: Int { spawns.count }
}

enum AimTrainerGenerator {
    static let leadIn = 0.6

    struct Settings: Equatable {
        /// Dots to hit.
        let dotCount: Int
        /// Seconds each dot stays up.
        let lifetime: Double
        /// Seconds between consecutive spawns.
        let interval: Double
        /// Drawn dot size relative to normal.
        let dotScale: Double
    }

    // MARK: - Tuning table (one row per difficulty tier)

    /// Per-tier settings. Edit here to tune.
    static func settings(for tier: Tier) -> Settings {
        //               dots  lifetime  interval  dot size
        tier.pick(
            /* tier 1 */ Settings(dotCount: 10, lifetime: 1.00, interval: 0.45, dotScale: 1.0),
            /* tier 2 */ Settings(dotCount: 10, lifetime: 0.85, interval: 0.40, dotScale: 1.0),
            /* tier 3 */ Settings(dotCount: 10, lifetime: 0.75, interval: 0.35, dotScale: 1.0),
            /* tier 4 */ Settings(dotCount: 12, lifetime: 0.65, interval: 0.30, dotScale: 0.7)
        )
    }

    static func settings(difficulty: Double) -> Settings {
        settings(for: Tier(difficulty: difficulty))
    }

    static func make(difficulty: Double, rng: inout SeededRNG) -> AimTrainerPuzzle {
        let settings = settings(difficulty: difficulty)
        let lifetime = settings.lifetime
        let interval = settings.interval
        var spawns: [AimTrainerSpawn] = []
        for index in 0..<settings.dotCount {
            let time = leadIn + Double(index) * interval
            // A cell is blocked if an earlier dot could still be alive on it when this one appears.
            // Also keep a short buffer after expiry so a dot never reappears where the player just tapped.
            let blocked = Set(
                spawns.filter { $0.time + lifetime + 0.15 > time }.map(\.cell)
            )
            var cell: Int
            repeat {
                cell = Int.random(in: 0..<AimTrainerPuzzle.cellCount, using: &rng)
            } while blocked.contains(cell)
            spawns.append(AimTrainerSpawn(cell: cell, time: time))
        }
        return AimTrainerPuzzle(
            spawns: spawns, lifetime: lifetime, interval: interval, leadIn: leadIn, dotScale: settings.dotScale
        )
    }
}

struct AimTrainerModel {
    enum Outcome: Equatable { case playing, won, lost }

    enum DotState: Equatable {
        case pending
        case live
        case hit(at: Double)
        case expired
    }

    enum TapResult: Equatable {
        /// Tapped a live dot.
        case hit
        /// Tapped an empty cell: the view applies the time penalty.
        case miss
        /// Not counted (game over, before the first dot, or a double-tap on a dot just hit).
        case ignored
    }

    /// A taps on a cell within this many seconds of hitting a dot there is treated as a double tap, not a miss.
    static let doubleTapGrace = 0.2

    let puzzle: AimTrainerPuzzle
    private(set) var time: Double = 0
    private(set) var dots: [DotState]
    private(set) var outcome: Outcome = .playing
    private(set) var misses = 0

    init(puzzle: AimTrainerPuzzle) {
        self.puzzle = puzzle
        dots = Array(repeating: .pending, count: puzzle.spawns.count)
    }

    var hitCount: Int {
        dots.filter { if case .hit = $0 { true } else { false } }.count
    }

    mutating func step(dt: Double) {
        guard outcome == .playing else { return }
        time += dt
        for index in dots.indices {
            let spawn = puzzle.spawns[index]
            switch dots[index] {
            case .pending where time >= spawn.time:
                dots[index] = .live
                // A dot that spawned and expired within one big step still counts as missed.
                if time >= spawn.time + puzzle.lifetime {
                    dots[index] = .expired
                    outcome = .lost
                }
            case .live where time >= spawn.time + puzzle.lifetime:
                dots[index] = .expired
                outcome = .lost
            default:
                break
            }
        }
    }

    @discardableResult
    mutating func tap(cell: Int) -> TapResult {
        guard outcome == .playing else { return .ignored }
        if let index = liveDotIndex(at: cell) {
            dots[index] = .hit(at: time)
            if hitCount == dots.count { outcome = .won }
            return .hit
        }
        if time < puzzle.leadIn { return .ignored }
        for (index, state) in dots.enumerated() {
            if case .hit(let at) = state, puzzle.spawns[index].cell == cell, time - at < Self.doubleTapGrace {
                return .ignored
            }
        }
        misses += 1
        return .miss
    }

    func liveDotIndex(at cell: Int) -> Int? {
        dots.indices.first { dots[$0] == .live && puzzle.spawns[$0].cell == cell }
    }

    /// 1 when a dot has just appeared, falling to 0 as it expires.
    func remainingFraction(of index: Int) -> Double {
        let spawn = puzzle.spawns[index]
        return max(0, min(1, 1 - (time - spawn.time) / puzzle.lifetime))
    }
}
