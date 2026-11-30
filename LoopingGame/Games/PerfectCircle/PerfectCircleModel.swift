import CoreGraphics
import Foundation

/// Draw a circle around the dot in one stroke. Going all the way round ends the stroke; lifting
/// early ends it too. Win if the circle closes round the dot, is big enough, and is at least as
/// round as the puzzle asks.
struct PerfectCircleModel {
    enum Phase: Equatable {
        /// Waiting for the finger to land. Nothing can go wrong yet.
        case waiting
        /// The stroke is being drawn.
        case drawing
        /// The stroke is judged: the result is on show for `revealDuration` before the outcome counts.
        case done
    }

    enum Outcome: Equatable { case playing, won, lost }

    enum Verdict: Equatable {
        case round
        case notRound
        case tooSmall
        /// The stroke didn't go (most of the way) round the dot.
        case notClosed
    }

    /// A least-squares circle through the stroke.
    struct Fit: Equatable {
        let center: CGPoint
        let radius: Double
    }

    /// Seconds a stroke may take before it is judged as it stands.
    static let strokeLimit = 5.0
    /// Seconds the result is shown before the game ends.
    static let revealDuration = 1.1
    /// The circle's radius must be at least this, on the 0...1 board.
    static let minRadius = 0.15
    /// A stroke lifted early still counts as closed once it has gone this share of the way round.
    static let closeShare = 0.92
    /// A stroke lifted before it was this long is a stray tap: it is wiped and you can start again.
    static let minStrokeLength = 0.08
    /// Roundness at or above this is perfect, worth a bonus.
    static let perfectRoundness = 0.95
    /// Points closer than this to the dot don't count toward the turn (their angle is noise).
    static let dotDeadZone = 0.02
    /// Moves shorter than this are dropped, so a resting finger doesn't pile up points.
    static let minStep = 0.003
    /// Roundness counts each share of average radial wobble this many times over.
    static let wobbleWeight = 2.0
    static let sampleCount = 128

    let puzzle: PerfectCirclePuzzle
    private(set) var phase = Phase.waiting
    private(set) var points: [CGPoint] = []
    /// Signed radians the stroke has turned around the dot.
    private(set) var sweep = 0.0
    private(set) var drawTime = 0.0
    private(set) var verdict: Verdict?
    private(set) var fit: Fit?
    /// 0...1, set once the stroke is judged.
    private(set) var roundness: Double?
    private(set) var outcome = Outcome.playing
    private var revealTime = 0.0

    init(puzzle: PerfectCirclePuzzle) {
        self.puzzle = puzzle
    }

    /// The share of a full turn the stroke has made so far, 0...1.
    var turnFraction: Double { min(1, abs(sweep) / (2 * .pi)) }

    var isPerfect: Bool { verdict == .round && (roundness ?? 0) >= Self.perfectRoundness }

    /// Points duel: 0 just at the threshold, 1 at `perfectRoundness`. A loss scores nothing.
    var quality: Double {
        guard verdict == .round, let roundness else { return 0 }
        let span = Self.perfectRoundness - puzzle.threshold
        guard span > 0 else { return 1 }
        return min(1, max(0, (roundness - puzzle.threshold) / span))
    }

    // MARK: - Input

    mutating func begin(at point: CGPoint) {
        guard phase == .waiting, outcome == .playing else { return }
        phase = .drawing
        points = [point]
        sweep = 0
        drawTime = 0
    }

    mutating func move(to point: CGPoint) {
        guard phase == .drawing, let last = points.last else { return }
        guard last.distance(to: point) >= Self.minStep else { return }
        sweep += Self.turn(from: last, to: point, around: puzzle.dot)
        points.append(point)
        if abs(sweep) >= 2 * .pi { judge() }
    }

    mutating func lift() {
        guard phase == .drawing else { return }
        if Self.length(of: points) < Self.minStrokeLength {
            // A stray tap: start over.
            phase = .waiting
            points = []
            sweep = 0
            drawTime = 0
            return
        }
        judge()
    }

    mutating func step(dt: Double) {
        guard outcome == .playing else { return }
        switch phase {
        case .waiting:
            break
        case .drawing:
            drawTime += dt
            if drawTime >= Self.strokeLimit { judge() }
        case .done:
            revealTime += dt
            if revealTime >= Self.revealDuration { outcome = verdict == .round ? .won : .lost }
        }
    }

    // MARK: - Judging

    private mutating func judge() {
        phase = .done
        let samples = Self.resample(points, count: Self.sampleCount)
        fit = Self.fitCircle(samples)
        roundness = fit.map { Self.roundness(of: samples, fit: $0) }
        if abs(sweep) < 2 * .pi * Self.closeShare {
            verdict = .notClosed
        } else if let fit, fit.radius >= Self.minRadius, let roundness {
            verdict = roundness >= puzzle.threshold ? .round : .notRound
        } else {
            verdict = .tooSmall
        }
    }

    /// The signed angle from `a` to `b` as seen from `center`, in -π...π. Zero near the centre.
    static func turn(from a: CGPoint, to b: CGPoint, around center: CGPoint) -> Double {
        guard a.distance(to: center) >= dotDeadZone, b.distance(to: center) >= dotDeadZone else { return 0 }
        var delta = atan2(Double(b.y - center.y), Double(b.x - center.x)) - atan2(Double(a.y - center.y), Double(a.x - center.x))
        if delta > .pi { delta -= 2 * .pi }
        if delta < -.pi { delta += 2 * .pi }
        return delta
    }

    static func length(of points: [CGPoint]) -> Double {
        zip(points, points.dropFirst()).reduce(0) { $0 + Double($1.0.distance(to: $1.1)) }
    }

    /// `count` points spaced evenly along the stroke, so a slow stretch doesn't weigh more.
    static func resample(_ points: [CGPoint], count: Int) -> [CGPoint] {
        guard points.count > 1, count > 1 else { return points }
        let total = length(of: points)
        guard total > 0 else { return [points[0]] }
        let spacing = total / Double(count - 1)
        var result = [points[0]]
        var segment = 0
        var segmentStart = 0.0
        for i in 1..<count {
            let target = Double(i) * spacing
            while segment < points.count - 2, segmentStart + Double(points[segment].distance(to: points[segment + 1])) < target {
                segmentStart += Double(points[segment].distance(to: points[segment + 1]))
                segment += 1
            }
            let a = points[segment], b = points[segment + 1]
            let span = Double(a.distance(to: b))
            let t = span > 0 ? min(1, max(0, (target - segmentStart) / span)) : 0
            result.append(CGPoint(x: Double(a.x) + Double(b.x - a.x) * t, y: Double(a.y) + Double(b.y - a.y) * t))
        }
        return result
    }

    /// The least-squares (Kåsa) circle through the points, or nil if they're all in a line.
    static func fitCircle(_ points: [CGPoint]) -> Fit? {
        guard points.count >= 3 else { return nil }
        let n = Double(points.count)
        let mx = points.reduce(0) { $0 + Double($1.x) } / n
        let my = points.reduce(0) { $0 + Double($1.y) } / n
        var sxx = 0.0, syy = 0.0, sxy = 0.0, sxz = 0.0, syz = 0.0, sz = 0.0
        for p in points {
            let x = Double(p.x) - mx, y = Double(p.y) - my, z = x * x + y * y
            sxx += x * x; syy += y * y; sxy += x * y
            sxz += x * z; syz += y * z; sz += z
        }
        let det = sxx * syy - sxy * sxy
        guard abs(det) > 1e-12 else { return nil }
        // x² + y² + Dx + Ey + F = 0, with the points centred on their mean.
        let d = (-sxz * syy + syz * sxy) / det
        let e = (-syz * sxx + sxz * sxy) / det
        let f = -sz / n
        let cx = -d / 2, cy = -e / 2
        let r2 = cx * cx + cy * cy - f
        guard r2 > 0 else { return nil }
        return Fit(center: CGPoint(x: cx + mx, y: cy + my), radius: r2.squareRoot())
    }

    /// 1 for a true circle, falling by `wobbleWeight` times the average distance from the mean
    /// radius (as a share of it). Floors at 0.
    static func roundness(of points: [CGPoint], fit: Fit) -> Double {
        let radii = points.map { Double($0.distance(to: fit.center)) }
        let mean = radii.reduce(0, +) / Double(radii.count)
        guard mean > 0 else { return 0 }
        let wobble = radii.reduce(0) { $0 + abs($1 - mean) } / Double(radii.count) / mean
        return max(0, 1 - wobbleWeight * wobble)
    }
}
