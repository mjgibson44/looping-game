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
}

enum AimTrainerGenerator {
    static let dotCount = 10
    static let leadIn = 0.6

    /// Lifetime: 1.3s at difficulty 0, 1.0s at the run's baseline (0.35), 0.7s at 1.
    static func lifetime(difficulty d: Double) -> Double {
        piecewise(d, easy: 1.3, baseline: 1.0, hard: 0.7)
    }

    /// Spawn interval: 0.55s at difficulty 0, 0.45s at the baseline, 0.35s at 1.
    static func interval(difficulty d: Double) -> Double {
        piecewise(d, easy: 0.55, baseline: 0.45, hard: 0.35)
    }

    private static func piecewise(_ d: Double, easy: Double, baseline: Double, hard: Double) -> Double {
        let pivot = DifficultyCurve.baseline
        if d <= pivot {
            return Double.lerp(easy, baseline, d / pivot)
        }
        return Double.lerp(baseline, hard, (d - pivot) / (1 - pivot))
    }

    static func make(difficulty: Double, rng: inout SeededRNG) -> AimTrainerPuzzle {
        let lifetime = lifetime(difficulty: difficulty)
        let interval = interval(difficulty: difficulty)
        var spawns: [AimTrainerSpawn] = []
        for index in 0..<dotCount {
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
        return AimTrainerPuzzle(spawns: spawns, lifetime: lifetime, interval: interval, leadIn: leadIn)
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
