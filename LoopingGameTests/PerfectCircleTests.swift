import CoreGraphics
import Foundation
import Testing
@testable import LoopingGame

struct PerfectCircleTests {
    static let dt = 1.0 / 120

    private func puzzle(seed: UInt64, tier: Tier) -> PerfectCirclePuzzle {
        var rng = SeededRNG(seed: seed)
        return PerfectCircleGenerator.make(difficulty: tier.difficulty, rng: &rng)
    }

    /// Points round `center`: an ellipse with radii `rx`, `ry`, from angle 0 through `turns` turns,
    /// with an optional wobble of `wobble` times the radius at `lobes` bumps a turn.
    private func shape(center: CGPoint = CGPoint(x: 0.5, y: 0.5), rx: Double, ry: Double, turns: Double = 1.05,
                       wobble: Double = 0, lobes: Double = 7, steps: Int = 240) -> [CGPoint] {
        (0...steps).map { i in
            let a = Double(i) / Double(steps) * turns * 2 * .pi
            let k = 1 + wobble * sin(lobes * a)
            return CGPoint(x: Double(center.x) + rx * k * cos(a), y: Double(center.y) + ry * k * sin(a))
        }
    }

    /// Lands on the first point, drags through the rest, then lifts.
    private func draw(_ points: [CGPoint], on puzzle: PerfectCirclePuzzle) -> PerfectCircleModel {
        var model = PerfectCircleModel(puzzle: puzzle)
        model.step(dt: 0.5)
        model.begin(at: points[0])
        for p in points.dropFirst() {
            model.move(to: p)
            model.step(dt: Self.dt)
        }
        model.lift()
        var steps = 0
        while model.outcome == .playing, steps < 120 * 10 {
            model.step(dt: Self.dt)
            steps += 1
        }
        return model
    }

    private let centred = PerfectCirclePuzzle(dot: CGPoint(x: 0.5, y: 0.5), threshold: 0.85)

    // MARK: - Generator

    @Test(arguments: Tier.allCases)
    func dotStaysNearTheMiddle(tier: Tier) {
        let settings = PerfectCircleGenerator.settings(for: tier)
        for seed in UInt64(0)..<300 {
            let p = puzzle(seed: seed, tier: tier)
            #expect(abs(p.dot.x - 0.5) <= settings.dotSpread + 1e-9)
            #expect(abs(p.dot.y - 0.5) <= settings.dotSpread + 1e-9)
            #expect(p.threshold == settings.threshold)
            // Room for a circle of the minimum size on every side, with margin.
            let room = min(p.dot.x, p.dot.y, 1 - p.dot.x, 1 - p.dot.y)
            #expect(room >= PerfectCircleModel.minRadius * 2)
        }
    }

    @Test func thresholdStartsGenerousAndTightens() {
        let thresholds = Tier.allCases.map { PerfectCircleGenerator.settings(for: $0).threshold }
        #expect(thresholds.first == 0.70)
        #expect(zip(thresholds, thresholds.dropFirst()).allSatisfy { $0 < $1 })
        #expect(thresholds.last! < PerfectCircleModel.perfectRoundness)
    }

    @Test func generatorIsDeterministicAndVaried() {
        #expect(puzzle(seed: 4, tier: .five) == puzzle(seed: 4, tier: .five))
        #expect(Set((UInt64(0)..<100).map { puzzle(seed: $0, tier: .five).dot.x }).count > 50)
    }

    @Test func percentText() {
        #expect(PerfectCirclePuzzle.percent(0.81) == "81%")
        #expect(PerfectCirclePuzzle.percent(0.57) == "57%")
        #expect(PerfectCirclePuzzle.percent(0.8099) == "80%")
    }

    // MARK: - Geometry

    @Test func fitFindsTheCircle() {
        let points = shape(center: CGPoint(x: 0.4, y: 0.6), rx: 0.3, ry: 0.3, turns: 1)
        let fit = PerfectCircleModel.fitCircle(points)!
        #expect(abs(fit.center.x - 0.4) < 1e-6 && abs(fit.center.y - 0.6) < 1e-6)
        #expect(abs(fit.radius - 0.3) < 1e-6)
        #expect(PerfectCircleModel.roundness(of: points, fit: fit) > 0.999)
        #expect(PerfectCircleModel.fitCircle([CGPoint(x: 0, y: 0), CGPoint(x: 0.5, y: 0.5), CGPoint(x: 1, y: 1)]) == nil)
    }

    @Test func resampleSpacesPointsEvenly() {
        let points = [CGPoint(x: 0, y: 0), CGPoint(x: 0.1, y: 0), CGPoint(x: 1, y: 0)]
        let samples = PerfectCircleModel.resample(points, count: 11)
        #expect(samples.count == 11)
        for (i, p) in samples.enumerated() { #expect(abs(p.x - Double(i) / 10) < 1e-9) }
    }

    // MARK: - Judging

    @Test func aTrueCircleIsPerfect() {
        let model = draw(shape(rx: 0.3, ry: 0.3), on: centred)
        #expect(model.verdict == .round && model.outcome == .won)
        #expect(model.isPerfect)
        #expect(model.quality == 1)
    }

    @Test func goingAllTheWayRoundEndsTheStroke() {
        var model = PerfectCircleModel(puzzle: centred)
        let points = shape(rx: 0.3, ry: 0.3, turns: 2)
        model.begin(at: points[0])
        for p in points.dropFirst() { model.move(to: p) }
        #expect(model.phase == .done)
        #expect(abs(model.sweep) >= 2 * .pi && abs(model.sweep) < 2 * .pi + 0.1)
    }

    @Test func eitherDirectionCounts() {
        #expect(draw(shape(rx: 0.3, ry: -0.3), on: centred).outcome == .won)
    }

    @Test func ovalsScoreByHowSquashedTheyAre() {
        let slight = draw(shape(rx: 0.315, ry: 0.285), on: centred).roundness!
        let oval = draw(shape(rx: 0.33, ry: 0.27), on: centred).roundness!
        let squashed = draw(shape(rx: 0.36, ry: 0.24), on: centred).roundness!
        #expect(slight > 0.92 && slight < 0.96)
        #expect(oval > 0.85 && oval < 0.89)
        #expect(squashed < 0.8)
        #expect(squashed < oval && oval < slight)
    }

    @Test func aWobblyCircleIsNotRoundEnough() {
        let model = draw(shape(rx: 0.3, ry: 0.3, wobble: 0.15), on: centred)
        #expect(model.verdict == .notRound && model.outcome == .lost)
        #expect(model.quality == 0)
    }

    @Test func liftingTooEarlyIsNotClosed() {
        let model = draw(shape(rx: 0.3, ry: 0.3, turns: 0.75), on: centred)
        #expect(model.verdict == .notClosed && model.outcome == .lost)
    }

    @Test func liftingJustShortOfAFullTurnStillCounts() {
        #expect(draw(shape(rx: 0.3, ry: 0.3, turns: 0.95), on: centred).outcome == .won)
    }

    @Test func aCircleBesideTheDotIsNotClosed() {
        let model = draw(shape(center: CGPoint(x: 0.75, y: 0.5), rx: 0.15, ry: 0.15, turns: 1.2), on: centred)
        #expect(model.verdict == .notClosed)
    }

    @Test func aTinyCircleIsTooSmall() {
        let model = draw(shape(rx: 0.08, ry: 0.08), on: centred)
        #expect(model.verdict == .tooSmall && model.outcome == .lost)
    }

    @Test func aStrayTapStartsOver() {
        var model = PerfectCircleModel(puzzle: centred)
        model.begin(at: CGPoint(x: 0.2, y: 0.2))
        model.move(to: CGPoint(x: 0.22, y: 0.21))
        model.lift()
        #expect(model.phase == .waiting && model.points.isEmpty && model.outcome == .playing)
        #expect(draw(shape(rx: 0.3, ry: 0.3), on: centred).outcome == .won)
    }

    @Test func theBoardWaitsForTheFirstTouch() {
        var model = PerfectCircleModel(puzzle: centred)
        model.step(dt: 30)
        #expect(model.phase == .waiting && model.outcome == .playing)
    }

    @Test func aStrokeHeldTooLongIsJudgedAsItStands() {
        var model = PerfectCircleModel(puzzle: centred)
        let points = shape(rx: 0.3, ry: 0.3, turns: 0.5)
        model.begin(at: points[0])
        for p in points.dropFirst() { model.move(to: p) }
        while model.phase == .drawing { model.step(dt: Self.dt) }
        #expect(model.drawTime >= PerfectCircleModel.strokeLimit)
        #expect(model.verdict == .notClosed)
    }

    @Test func qualityRunsFromThresholdToPerfect() {
        let p = PerfectCirclePuzzle(dot: CGPoint(x: 0.5, y: 0.5), threshold: 0.80)
        let oval = draw(shape(rx: 0.33, ry: 0.27), on: p)
        #expect(oval.outcome == .won)
        #expect(oval.quality > 0.3 && oval.quality < 0.6)
    }

    @Test(arguments: Tier.allCases)
    func everyTierIsWinnable(tier: Tier) {
        for seed in UInt64(0)..<20 {
            let p = puzzle(seed: seed, tier: tier)
            // A slightly uneven circle, 3% off, round the dot.
            let model = draw(shape(center: p.dot, rx: 0.3, ry: 0.3, wobble: 0.03), on: p)
            #expect(model.outcome == .won, "tier \(tier.rawValue) seed \(seed)")
        }
    }

    /// Once the stroke starts, drawing and the result take at most `reward - 3` seconds.
    @Test func fitsInsideTheReward() {
        let longest = PerfectCircleModel.strokeLimit + PerfectCircleModel.revealDuration
        #expect(longest <= PerfectCircleGame.descriptor.reward - 3)
    }
}
