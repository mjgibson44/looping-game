import Foundation
import Testing
@testable import LoopingGame

struct IslandGolfTests {
    nonisolated static let difficulties: [Double] = [0, 0.35, 0.55, 0.75, 1]
    static let dt = 1.0 / 120

    private func puzzle(seed: UInt64, difficulty: Double) -> IslandGolfPuzzle {
        var rng = SeededRNG(seed: seed)
        return IslandGolfGenerator.make(difficulty: difficulty, rng: &rng)
    }

    /// The aim and power that leave the ball on the pin with a pure strike, found by correcting
    /// the shot a few times (the wind makes it non-linear).
    private func perfectSwing(for p: IslandGolfPuzzle) -> (aim: Double, power: Double) {
        var aim = p.pinAim
        var power = p.pinDistance / (1 + IslandGolfModel.rollFraction(carry: p.pinDistance)) / p.club.yards
        for _ in 0..<40 {
            let rest = IslandGolfModel.shot(for: p, aim: aim, power: power, accuracy: 0).rest
            let a = aim * Double.pi / 180
            let ex = p.pin.x - rest.x, ey = p.pin.y - rest.y
            let along = ex * sin(a) + ey * cos(a)
            let lateral = ex * cos(a) - ey * sin(a)
            power += along / p.club.yards / 1.0225
            aim += lateral / p.pinDistance * 180 / Double.pi
        }
        return (aim, power)
    }

    /// Plays the hole through the meter: whole-degree aim taps, then taps on the frames where the
    /// marker reaches the wanted power and comes back through `accuracyTarget`.
    private func play(_ p: IslandGolfPuzzle, aim: Double, power: Double, accuracyTarget: Double = IslandGolfModel.sweetSpot) -> IslandGolfModel {
        var model = IslandGolfModel(puzzle: p)
        let taps = Int(aim.rounded())
        for _ in 0..<abs(taps) { model.nudgeAim(by: taps > 0 ? 1 : -1) }
        let powerMarker = IslandGolfModel.sweetSpot * (1 - power)
        model.tapSwing()
        var steps = 0
        while model.outcome == .playing && steps < 120 * 30 {
            model.step(dt: Self.dt)
            if model.phase == .backswing, model.marker <= powerMarker { model.tapSwing() }
            if model.phase == .downswing, model.marker >= accuracyTarget { model.tapSwing() }
            steps += 1
        }
        return model
    }

    // MARK: - Generator

    @Test func generatorIsDeterministic() {
        #expect(puzzle(seed: 2, difficulty: 0.75) == puzzle(seed: 2, difficulty: 0.75))
        #expect(puzzle(seed: 2, difficulty: 0.75) != puzzle(seed: 3, difficulty: 0.75))
    }

    @Test func tierTableMatchesSpec() {
        let rows = Tier.allCases.map { IslandGolfGenerator.settings(for: $0) }
        #expect(rows.map(\.greenRadius) == [14, 12.5, 11, 10])
        #expect(rows.map(\.distance.lowerBound) == [95, 110, 125, 140])
        #expect(rows.map(\.wind.upperBound) == [0, 6, 9, 12])
    }

    @Test(arguments: difficulties)
    func holesAreFairAndReachable(difficulty: Double) {
        let settings = IslandGolfGenerator.settings(difficulty: difficulty)
        for seed in UInt64(0)..<500 {
            let p = puzzle(seed: seed, difficulty: difficulty)
            #expect(settings.distance.contains(p.pinDistance))
            #expect(settings.wind.contains(p.windSpeed))
            #expect(p.isOnGreen(p.pin), "the pin is on the green")
            #expect(!p.isOnGreen(.init(x: 0, y: 0)), "the tee is across the water")
            // The pin is never straight up, so the aim always needs a nudge.
            #expect(abs(p.pinAim) >= settings.pinAngle.lowerBound - 1e-9)
            // The club can reach with room to spare, even into the wind.
            let swing = perfectSwing(for: p)
            #expect(swing.power > 0.5 && swing.power < 0.97, "seed \(seed) power \(swing.power)")
            let shot = IslandGolfModel.shot(for: p, aim: swing.aim.rounded(), power: swing.power, accuracy: 0)
            #expect(shot.restsOnGreen, "seed \(seed) d \(difficulty)")
        }
    }

    @Test func calmPinMarkerIsExact() {
        let p = puzzle(seed: 4, difficulty: 0.35)
        #expect(p.windSpeed == 0)
        let model = IslandGolfModel(puzzle: p)
        let power = (IslandGolfModel.sweetSpot - model.pinMarker) / IslandGolfModel.sweetSpot
        let shot = IslandGolfModel.shot(for: p, aim: p.pinAim, power: power, accuracy: 0)
        #expect(shot.rest.distance(to: p.pin) < 0.01)
    }

    // MARK: - Physics

    @Test func accuracyCurvesTheBallAndLongerClubsCurveMore() {
        let p = puzzle(seed: 1, difficulty: 0.35)
        let pure = IslandGolfModel.shot(for: p, aim: 0, power: 0.8, accuracy: 0)
        let early = IslandGolfModel.shot(for: p, aim: 0, power: 0.8, accuracy: 0.1)
        let late = IslandGolfModel.shot(for: p, aim: 0, power: 0.8, accuracy: -0.1)
        #expect(abs(pure.end.x) < 1e-9)
        #expect(early.end.x > 0 && late.end.x < 0)
        #expect(abs(early.end.x + late.end.x) < 1e-9, "symmetric")

        let wedge = IslandGolfPuzzle(greenCenter: p.greenCenter, greenRadius: p.greenRadius, lobes: p.lobes, pin: p.pin,
                                     club: .init(name: "Wedge", yards: 115), windSpeed: 0, windDirection: 0)
        let wood = IslandGolfPuzzle(greenCenter: p.greenCenter, greenRadius: p.greenRadius, lobes: p.lobes, pin: p.pin,
                                    club: .init(name: "3 Wood", yards: 225), windSpeed: 0, windDirection: 0)
        let short = IslandGolfModel.shot(for: wedge, aim: 0, power: 1, accuracy: 0.1)
        let long = IslandGolfModel.shot(for: wood, aim: 0, power: 0.5, accuracy: 0.1)
        #expect(long.end.x / long.carry > short.end.x / short.carry)
    }

    @Test func windPushesTheBall() {
        let p = puzzle(seed: 1, difficulty: 0.35)
        func with(speed: Double, direction: Double) -> IslandGolfPuzzle {
            IslandGolfPuzzle(greenCenter: p.greenCenter, greenRadius: p.greenRadius, lobes: p.lobes, pin: p.pin,
                             club: p.club, windSpeed: speed, windDirection: direction)
        }
        let calm = IslandGolfModel.shot(for: with(speed: 0, direction: 0), aim: 0, power: 0.8, accuracy: 0)
        let tail = IslandGolfModel.shot(for: with(speed: 10, direction: 0), aim: 0, power: 0.8, accuracy: 0)
        let head = IslandGolfModel.shot(for: with(speed: 10, direction: 180), aim: 0, power: 0.8, accuracy: 0)
        let right = IslandGolfModel.shot(for: with(speed: 10, direction: 90), aim: 0, power: 0.8, accuracy: 0)
        #expect(tail.carry > calm.carry && head.carry < calm.carry)
        #expect(right.end.x > 0)
    }

    @Test func missingTheGreenLosesAndHittingItWins() {
        let p = puzzle(seed: 6, difficulty: 0.35)
        let swing = perfectSwing(for: p)
        let good = play(p, aim: swing.aim, power: swing.power)
        #expect(good.outcome == .won)
        #expect(good.shot?.restsOnGreen == true)

        let short = play(p, aim: swing.aim, power: swing.power * 0.6)
        #expect(short.outcome == .lost)
        #expect(short.shot?.landsOnGreen == false)

        let wide = play(p, aim: swing.aim + 20, power: swing.power)
        #expect(wide.outcome == .lost)
    }

    @Test(arguments: difficulties)
    func meterBotWins(difficulty: Double) {
        var wins = 0
        for seed in UInt64(0)..<200 {
            let p = puzzle(seed: seed, difficulty: difficulty)
            let swing = perfectSwing(for: p)
            if play(p, aim: swing.aim, power: swing.power).outcome == .won { wins += 1 }
        }
        // Frame timing costs the bot a yard or two; it should still hold the green nearly always.
        #expect(wins >= 196, "\(wins) of 200")
    }

    @Test func doingNothingOnTheMeterIsAMishit() {
        var model = IslandGolfModel(puzzle: puzzle(seed: 1, difficulty: 0.35))
        model.tapSwing()
        while model.outcome == .playing { model.step(dt: Self.dt) }
        #expect(model.outcome == .lost)
        #expect(model.shot?.whiff == true)
        // The backswing bounced off the left edge before running out.
        #expect(model.time > IslandGolfModel.backswingDuration)
    }

    @Test func aimIsLockedOnceTheSwingStarts() {
        var model = IslandGolfModel(puzzle: puzzle(seed: 1, difficulty: 0.35))
        model.nudgeAim(by: 2)
        #expect(model.aim == 2)
        model.tapSwing()
        model.nudgeAim(by: 5)
        #expect(model.aim == 2)
    }
}
