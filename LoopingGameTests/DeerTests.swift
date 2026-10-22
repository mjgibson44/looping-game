import Testing
@testable import LoopingGame

struct DeerTests {
    static let dt = 1.0 / 120

    private func puzzle(seed: UInt64, tier: Tier) -> DeerPuzzle {
        var rng = SeededRNG(seed: seed)
        return DeerGenerator.make(difficulty: tier.difficulty, rng: &rng)
    }

    /// Drives until the deer has been out for `reaction` seconds, then brakes.
    private func drive(_ puzzle: DeerPuzzle, brakeAfter reaction: Double?) -> DeerModel {
        var model = DeerModel(puzzle: puzzle)
        var steps = 0
        while model.outcome == .playing, steps < 120 * 20 {
            if let reaction, model.brakedAt == nil, model.time >= puzzle.deerAt + reaction { model.brake() }
            model.step(dt: Self.dt)
            steps += 1
        }
        return model
    }

    @Test func windowRunsFrom350To230Milliseconds() {
        #expect(Tier.allCases.map(DeerGenerator.window(for:)) == [0.35, 0.325, 0.3, 0.275, 0.25, 0.23])
    }

    @Test func generatorIsDeterministicAndVaried() {
        #expect(puzzle(seed: 3, tier: .two) == puzzle(seed: 3, tier: .two))
        let delays = Set((UInt64(0)..<100).map { puzzle(seed: $0, tier: .one).deerAt })
        #expect(delays.count > 90)
        let sides = (UInt64(0)..<100).map { puzzle(seed: $0, tier: .one).fromLeft }
        #expect(sides.contains(true) && sides.contains(false))
        for seed in UInt64(0)..<200 {
            #expect(DeerGenerator.delay.contains(puzzle(seed: seed, tier: .six).deerAt))
        }
    }

    @Test(arguments: Tier.allCases)
    func brakingInTimeWins(tier: Tier) {
        for seed in UInt64(0)..<20 {
            let p = puzzle(seed: seed, tier: tier)
            // Even a brake a frame before the deer arrives stops short.
            for reaction in [0.15, p.window - 2 * Self.dt] {
                let model = drive(p, brakeAfter: reaction)
                #expect(model.outcome == .won, "seed \(seed) reaction \(reaction)")
                #expect(!model.hit)
                #expect(model.deerZ > DeerTuning.hoodZ)
            }
        }
    }

    @Test(arguments: Tier.allCases)
    func brakingLateOrNeverLoses(tier: Tier) {
        let p = puzzle(seed: 1, tier: tier)
        for reaction in [nil, p.window + 2 * Self.dt] {
            let model = drive(p, brakeAfter: reaction)
            #expect(model.outcome == .lost)
            #expect(model.hit)
            #expect(abs(model.time - (p.deerAt + p.window)) < 2 * Self.dt)
        }
    }

    @Test func brakingBeforeTheDeerLoses() {
        let p = puzzle(seed: 2, tier: .one)
        var model = DeerModel(puzzle: p)
        model.step(dt: 0.5)
        model.brake()
        #expect(model.tooSoon)
        #expect(model.outcome == .lost)
        #expect(!model.hit)
    }

    /// The deer runs in from the edge of the view rather than appearing on the road: its middle
    /// starts just out of view with its head (about a metre ahead) in view, and it crosses the car's
    /// path as the window ends.
    @Test func deerRunsInFromTheEdgeOfTheView() {
        for fromLeft in [true, false] {
            var model = DeerModel(puzzle: DeerPuzzle(deerAt: 1, window: 0.3, fromLeft: fromLeft))
            model.step(dt: 1)
            #expect(model.deerVisible)
            let offset = abs(model.deerX)
            #expect(offset / model.deerZ > DeerTuning.viewHalfWidth)
            #expect((offset - 1) / model.deerZ < DeerTuning.viewHalfWidth)
            // Towards the car, reaching its path as the window closes.
            var before = model.deerX
            for _ in 0..<35 {
                model.step(dt: 0.3 / 36)
                #expect(fromLeft ? model.deerX > before : model.deerX < before)
                before = model.deerX
            }
            #expect(abs(model.deerX) < 0.3)
        }
    }

    /// A fixed-length game: the longest drive (latest deer, slowest exit) fits in `reward - 3`.
    @Test func fitsInsideTheReward() {
        for tier in Tier.allCases {
            for fromLeft in [true, false] {
                let p = DeerPuzzle(deerAt: DeerGenerator.delay.upperBound, window: DeerGenerator.window(for: tier), fromLeft: fromLeft)
                let model = drive(p, brakeAfter: p.window - 2 * Self.dt)
                #expect(model.outcome == .won)
                #expect(model.time <= DeerGame.descriptor.reward - 3, "tier \(tier.rawValue)")
            }
        }
    }

    @Test func qualityRewardsAQuickBrake() {
        let p = DeerPuzzle(deerAt: 1, window: 0.3, fromLeft: true)
        let quick = drive(p, brakeAfter: 0.12)
        let late = drive(p, brakeAfter: 0.28)
        #expect(quick.quality == 1)
        #expect(late.quality > 0 && late.quality < 0.25)
    }
}
