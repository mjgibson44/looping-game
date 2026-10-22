import Foundation
import Testing
@testable import LoopingGame

struct IslandGolfTests {
    nonisolated static let difficulties: [Double] = [0.2, 0.36, 0.52, 0.68, 0.84, 1]  // one per tier
    static let dt = 1.0 / 120

    private func puzzle(seed: UInt64, difficulty: Double) -> IslandGolfPuzzle {
        var rng = SeededRNG(seed: seed)
        return IslandGolfGenerator.make(difficulty: difficulty, rng: &rng)
    }

    /// The aim and power that leave the ball on `target` (the pin by default) with a pure strike,
    /// found by correcting the shot a few times (the wind makes it non-linear).
    private func perfectSwing(for p: IslandGolfPuzzle, to target: IslandGolfPuzzle.Point? = nil) -> (aim: Double, power: Double) {
        let target = target ?? p.pin
        let distance = hypot(target.x, target.y)
        var aim = atan2(target.x, target.y) * 180 / Double.pi
        var power = distance / (1 + IslandGolfModel.rollFraction(carry: distance)) / p.club.yards
        for _ in 0..<40 {
            // Aim past the cup so the ball's own stopping point is what converges.
            let rest = IslandGolfModel.shot(for: p, aim: aim, power: power, accuracy: 0).end
            let a = aim * Double.pi / 180
            let carry = distance / (1 + IslandGolfModel.rollFraction(carry: distance))
            let ex = target.x * carry / distance - rest.x, ey = target.y * carry / distance - rest.y
            let along = ex * sin(a) + ey * cos(a)
            let lateral = ex * cos(a) - ey * sin(a)
            power += along / p.club.yards / 1.0225
            aim += lateral / distance * 180 / Double.pi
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
        #expect(rows.map(\.greenRadius) == [14, 12.5, 11, 10, 9.2, 8.5])
        #expect(rows.map(\.distance.lowerBound) == [95, 110, 125, 140, 150, 155])
        #expect(rows.map(\.wind.upperBound) == [0, 6, 9, 12, 14, 15])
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
            #expect(shot.restsOnGreen, "seed \(seed) d \(difficulty) rest \(shot.rest) pin \(p.pin) aim \(swing.aim) power \(swing.power)")
        }
    }

    @Test func calmPinMarkerIsExact() {
        let p = puzzle(seed: 4, difficulty: Tier.one.difficulty)
        #expect(p.windSpeed == 0)
        let model = IslandGolfModel(puzzle: p)
        let power = (IslandGolfModel.sweetSpot - model.pinMarker) / IslandGolfModel.sweetSpot
        let shot = IslandGolfModel.shot(for: p, aim: p.pinAim, power: power, accuracy: 0)
        #expect(shot.rest.distance(to: p.pin) < 0.01)
    }

    // MARK: - Physics

    @Test func accuracyCurvesTheBallAndLongerClubsCurveMore() {
        let p = puzzle(seed: 1, difficulty: Tier.one.difficulty)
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

    // MARK: - Bonuses

    @Test(arguments: difficulties)
    func bullseyeIsAroundThePinAndOnTheGreen(difficulty: Double) {
        for seed in UInt64(0)..<200 {
            let p = puzzle(seed: seed, difficulty: difficulty)
            #expect(p.isInBullseye(p.pin))
            #expect(p.bullseyeRadius >= IslandGolfPuzzle.cupRadius * 2)
            // The whole bullseye ring lies on the green.
            for step in 0..<16 {
                let a = Double(step) / 16 * 2 * Double.pi
                let edge = IslandGolfPuzzle.Point(x: p.pin.x + cos(a) * p.bullseyeRadius, y: p.pin.y + sin(a) * p.bullseyeRadius)
                #expect(p.isOnGreen(edge), "seed \(seed)")
            }
        }
    }

    @Test(arguments: difficulties)
    func aPureStrikeAtThePinIsAHoleInOne(difficulty: Double) {
        for seed in UInt64(0)..<100 {
            let p = puzzle(seed: seed, difficulty: difficulty)
            let swing = perfectSwing(for: p)
            let shot = IslandGolfModel.shot(for: p, aim: swing.aim, power: swing.power, accuracy: 0)
            #expect(shot.holed && shot.restsOnGreen && !shot.bullseye, "seed \(seed)")
            #expect(shot.rest == p.pin)
        }
    }

    @Test(arguments: difficulties)
    func aPureStrikeBesideThePinIsABullseye(difficulty: Double) {
        var bullseyes = 0
        for seed in UInt64(0)..<100 {
            let p = puzzle(seed: seed, difficulty: difficulty)
            // Halfway between the cup's edge and the ring's, to the side of the line to the pin, so
            // the roll-out runs past the cup rather than over it.
            let side = (IslandGolfPuzzle.cupRadius + p.bullseyeRadius) / 2
            let length = p.pinDistance
            let target = IslandGolfPuzzle.Point(x: p.pin.x + p.pin.y / length * side, y: p.pin.y - p.pin.x / length * side)
            let swing = perfectSwing(for: p, to: target)
            let shot = IslandGolfModel.shot(for: p, aim: swing.aim, power: swing.power, accuracy: 0)
            #expect(shot.restsOnGreen)
            // Rolling over the cup on the way still counts as holed (the bigger bonus).
            #expect(shot.bullseye || shot.holed, "seed \(seed)")
            if shot.bullseye { bullseyes += 1 }
        }
        #expect(bullseyes >= 60, "\(bullseyes) of 100")
    }

    @Test func bonusIsPaidOnceTheBallStops() {
        let p = puzzle(seed: 6, difficulty: Tier.one.difficulty)
        let pin = perfectSwing(for: p)
        var model = IslandGolfModel(puzzle: p)
        let target = IslandGolfModel.sweetSpot * (1 - pin.power)
        let taps = Int(pin.aim.rounded())
        for _ in 0..<abs(taps) { model.nudgeAim(by: taps > 0 ? 1 : -1) }
        model.tapSwing()
        while model.phase != .done {
            #expect(model.bonusSeconds == nil)
            model.step(dt: Self.dt)
            if model.phase == .backswing, model.marker <= target { model.tapSwing() }
            if model.phase == .downswing, model.marker >= IslandGolfModel.sweetSpot { model.tapSwing() }
        }
        // Whole-degree aim taps rarely hole it; whatever it is, a stopped ball pays at most once.
        if model.shot?.holed == true {
            #expect(model.bonusSeconds == IslandGolfModel.holeInOneBonus)
        } else if model.shot?.bullseye == true {
            #expect(model.bonusSeconds == IslandGolfModel.bullseyeBonus)
        } else {
            #expect(model.bonusSeconds == nil)
        }
        #expect(IslandGolfModel.holeInOneBonus > IslandGolfModel.bullseyeBonus)

        let short = play(p, aim: pin.aim, power: pin.power * 0.6)
        #expect(short.outcome == .lost && short.bonusSeconds == nil)
    }

    @Test func swingAndFlightFitInsideTheReward() {
        // Everything after the aim taps runs on its own clock: the longest backswing (out to the
        // left edge and back to the sweet spot), the downswing, the flight, the roll and the pause.
        let m = IslandGolfModel.self
        let longest = m.backswingDuration * 2 + m.downswingDuration + m.flightDuration + m.rollDuration + m.resultPause
        #expect(longest <= IslandGolfGame.descriptor.reward - 3)
    }

    // MARK: - Scored

    @Test(arguments: difficulties)
    func qualityIsClosenessToThePin(difficulty: Double) {
        for seed in UInt64(0)..<100 {
            let p = puzzle(seed: seed, difficulty: difficulty)
            #expect(IslandGolfModel.quality(rest: p.pin, holed: true, on: p) == 1)
            // Out from the pin in a few directions: 1 at the pin, falling linearly to 0 at the edge.
            for step in 0..<8 {
                let a = Double(step) / 8 * 2 * Double.pi
                let probe = IslandGolfPuzzle.Point(x: p.pin.x + cos(a), y: p.pin.y + sin(a))
                let edge = p.edgeDistance(fromPinThrough: probe)
                #expect(edge > 1 && edge < p.greenRadius * 3, "seed \(seed)")
                func at(_ share: Double) -> IslandGolfPuzzle.Point {
                    .init(x: p.pin.x + cos(a) * edge * share, y: p.pin.y + sin(a) * edge * share)
                }
                #expect(p.isOnGreen(at(0.999)) && !p.isOnGreen(at(1.001)), "seed \(seed)")
                #expect(abs(IslandGolfModel.quality(rest: at(0.5), holed: false, on: p) - 0.5) < 1e-6)
                #expect(abs(IslandGolfModel.quality(rest: at(0.25), holed: false, on: p) - 0.75) < 1e-6)
                #expect(IslandGolfModel.quality(rest: at(0.9999), holed: false, on: p) < 0.01)
            }
        }
    }

    @Test func modelQualityFollowsTheShot() {
        let p = puzzle(seed: 6, difficulty: 0.35)
        let swing = perfectSwing(for: p)
        let good = play(p, aim: swing.aim, power: swing.power)
        #expect(good.outcome == .won)
        let rest = good.shot!.rest
        #expect(good.quality == IslandGolfModel.quality(rest: rest, holed: good.shot!.holed, on: p))
        #expect(good.quality > 0.5)
        let short = play(p, aim: swing.aim, power: swing.power * 0.6)
        #expect(short.outcome == .lost && short.quality == 0)
        // A pure strike at the pin holes it: full marks.
        let shot = IslandGolfModel.shot(for: p, aim: swing.aim, power: swing.power, accuracy: 0)
        #expect(shot.holed && IslandGolfModel.quality(rest: shot.rest, holed: true, on: p) == 1)
    }

    // MARK: - Infinite

    @Test(arguments: Tier.allCases)
    func everyInfiniteGreenIsFairAndHoleableInOneShot(tier: Tier) {
        let settings = IslandGolfGenerator.settings(for: tier)
        for seed in UInt64(0)..<40 {
            for index in 0..<10 {
                let p = IslandGolfGenerator.infiniteGreen(seed: seed &* 7919, index: index, tier: tier)
                #expect(settings.distance.contains(p.pinDistance))
                #expect(p.isOnGreen(p.pin) && !p.isOnGreen(.init(x: 0, y: 0)))
                let swing = perfectSwing(for: p)
                #expect(swing.power > 0.5 && swing.power < 0.97, "seed \(seed) green \(index)")
                // Whole-degree aim taps still hold the green...
                let tapped = IslandGolfModel.shot(for: p, aim: swing.aim.rounded(), power: swing.power, accuracy: 0)
                #expect(tapped.restsOnGreen, "seed \(seed) green \(index)")
                // ...and a pure strike straight at the pin sinks it.
                let pure = IslandGolfModel.shot(for: p, aim: swing.aim, power: swing.power, accuracy: 0)
                #expect(pure.holed, "seed \(seed) green \(index)")
            }
        }
    }

    @Test func infiniteGreensAreSeededPerGreen() {
        let first = IslandGolfGenerator.infiniteGreen(seed: 5, index: 0, tier: .three)
        #expect(first == IslandGolfGenerator.infiniteGreen(seed: 5, index: 0, tier: .three))
        #expect(first != IslandGolfGenerator.infiniteGreen(seed: 5, index: 1, tier: .three))
        #expect(first != IslandGolfGenerator.infiniteGreen(seed: 6, index: 0, tier: .three))
        // Green 0 is the hole a normal tier 3 round gets from the same seed.
        #expect(first == puzzle(seed: 5, difficulty: Tier.three.difficulty))
    }

    /// Plays one shot on the model's current green through the meter, like `play`.
    private func shoot(_ model: inout IslandGolfModel, aim: Double, power: Double) {
        let taps = Int(aim.rounded())
        for _ in 0..<abs(taps) { model.nudgeAim(by: taps > 0 ? 1 : -1) }
        let powerMarker = IslandGolfModel.sweetSpot * (1 - power)
        let green = model.greens
        model.tapSwing()
        while model.outcome == .playing && !(model.phase == .aiming && model.greens > green) {
            model.step(dt: Self.dt)
            if model.phase == .backswing, model.marker <= powerMarker { model.tapSwing() }
            if model.phase == .downswing, model.marker >= IslandGolfModel.sweetSpot { model.tapSwing() }
        }
    }

    @Test func infiniteKeepsBringingNewGreensUntilAMiss() {
        var reachedTierSix = 0
        for seed in UInt64(0)..<20 {
            var model = IslandGolfModel(infiniteSeed: seed)
            #expect(model.tier == .three)
            var seen: [IslandGolfPuzzle] = []
            while model.outcome == .playing && model.greens < 15 {
                // Each green comes from the tier at the play time it came up.
                #expect(model.tier == InfiniteRamp.tier(at: model.time))
                #expect(model.aim == 0 && model.shot == nil && model.canSwing)
                seen.append(model.puzzle)
                let swing = perfectSwing(for: model.puzzle)
                shoot(&model, aim: swing.aim, power: swing.power)
            }
            #expect(model.outcome != .won, "Infinite never wins")
            // The bot's frame timing misses a green now and then, but it should get well along.
            #expect(model.greens >= 5, "seed \(seed) held \(model.greens)")
            // Every green held scores 1...10 by how close to the pin, or 30 for a hole in one.
            #expect(model.points >= model.greens && model.points <= model.greens * IslandGolfModel.holeInOnePoints)
            #expect(Set(seen.map(\.pin.x)).count == seen.count, "a fresh green each time")
            if model.tier == .six { reachedTierSix += 1 }
        }
        #expect(reachedTierSix >= 15)
    }

    @Test func infiniteMissEndsIt() {
        var model = IslandGolfModel(infiniteSeed: 2)
        let swing = perfectSwing(for: model.puzzle)
        shoot(&model, aim: swing.aim, power: swing.power)
        #expect(model.greens == 1 && model.outcome == .playing)
        let next = perfectSwing(for: model.puzzle)
        shoot(&model, aim: next.aim, power: next.power * 0.6)
        #expect(model.outcome == .lost)
        #expect(model.greens == 1)
        #expect(model.shot?.landsOnGreen == false)

        // A mishit off the tee ends it too.
        var whiffed = IslandGolfModel(infiniteSeed: 3)
        whiffed.tapSwing()
        while whiffed.outcome == .playing { whiffed.step(dt: Self.dt) }
        #expect(whiffed.outcome == .lost && whiffed.greens == 0)
    }

    @Test func infiniteGreensScoreByThePin() {
        #expect(IslandGolfModel.greenPoints(quality: 1, holed: true) == IslandGolfModel.holeInOnePoints)
        #expect(IslandGolfModel.greenPoints(quality: 1, holed: false) == IslandGolfModel.maxGreenPoints)
        #expect(IslandGolfModel.greenPoints(quality: 0.44, holed: false) == 4)
        #expect(IslandGolfModel.greenPoints(quality: 0, holed: false) == 1)
        #expect(IslandGolfModel.holeInOnePoints > IslandGolfModel.maxGreenPoints * 2)
    }
}
