import Testing
@testable import LoopingGame

struct RoadCrossingTests {
    nonisolated static let difficulties: [Double] = [0, 0.35, 0.55, 0.75, 1]
    static let seedCount: UInt64 = 500
    static let dt = 1.0 / 120

    @Test func tierTableMatchesSpec() {
        let rows = Tier.allCases.map { RoadCrossingGenerator.params(for: $0) }
        #expect(rows.map(\.trafficLanes) == [7, 7, 8, 9])
        #expect(rows.map(\.hasMiddleSafeRow) == [true, false, false, false])
        #expect(rows.map(\.speed) == [1.5...3.0, 1.7...3.3, 1.8...3.5, 2.0...3.8])
        #expect(rows.map(\.carLength.upperBound) == [2.0, 2.15, 2.3, 2.4])
        #expect(rows.map(\.gapMargin) == [0.9, 0.9, 0.8, 0.7])
        #expect(RoadCrossingGenerator.params(difficulty: Tier.four.difficulty) == rows[3])
    }

    @Test(arguments: difficulties)
    func generatorInvariants(difficulty: Double) {
        let p = RoadCrossingGenerator.params(difficulty: difficulty)
        let tune = RoadCrossingTuning.self
        var totalAttempts = 0
        for seed in 0..<Self.seedCount {
            var rng = SeededRNG(seed: seed)
            let puzzle = RoadCrossingGenerator.generate(difficulty: difficulty, rng: &rng)
            totalAttempts += puzzle.attempts
            #expect(puzzle.attempts <= RoadCrossingGenerator.maxAttempts, "fallback used, seed \(seed)")
            #expect(puzzle.lanes.first!.isSafe && puzzle.lanes.last!.isSafe)
            let traffic = puzzle.lanes.filter { !$0.isSafe }
            #expect(traffic.count == p.trafficLanes)
            #expect((7...9).contains(traffic.count))
            #expect(puzzle.lanes.count == traffic.count + (p.hasMiddleSafeRow ? 3 : 2))
            for lane in traffic {
                #expect(lane.period >= tune.width)
                #expect(lane.cars.count >= 2)
                #expect(p.speed.contains(abs(lane.speed)))
                for car in lane.cars {
                    #expect((0..<lane.period).contains(car.start))
                    #expect(p.carLength.contains(car.length))
                }
                // Every gap keeps the player's column clear for longer than a hop plus margin.
                for gap in lane.gaps {
                    #expect(lane.clearTime(ofGap: gap) >= tune.hopTime + p.gapMargin - 1e-9,
                            "gap \(gap) speed \(lane.speed) seed \(seed)")
                }
            }
        }
        print("RoadCrossing d=\(difficulty) avg attempts \(Double(totalAttempts) / Double(Self.seedCount))")
        // Rejection sampling should rarely need many tries.
        #expect(Double(totalAttempts) / Double(Self.seedCount) < 6, "avg attempts \(Double(totalAttempts) / Double(Self.seedCount))")
    }

    @Test(arguments: difficulties)
    func waitingBotWins(difficulty: Double) {
        for seed in 0..<Self.seedCount {
            var rng = SeededRNG(seed: seed)
            let puzzle = RoadCrossingGenerator.generate(difficulty: difficulty, rng: &rng)
            let time = RoadCrossingBot.solve(puzzle, dt: Self.dt)
            #expect(time != nil, "seed \(seed)")
            if let time { #expect(time < RoadCrossingTuning.botTimeLimit) }
        }
    }

    @Test(arguments: difficulties)
    func slowerBotUsuallyWins(difficulty: Double) {
        // A bot with a much bigger reaction allowance than the one used for validation
        // should still get across most puzzles (robustness, not a hard guarantee).
        var wins = 0
        for seed in 0..<UInt64(200) {
            var rng = SeededRNG(seed: seed)
            let puzzle = RoadCrossingGenerator.generate(difficulty: difficulty, rng: &rng)
            if RoadCrossingBot.solve(puzzle, dt: Self.dt, reaction: 0.45, timeLimit: 40) != nil { wins += 1 }
        }
        print("RoadCrossing d=\(difficulty) slower bot wins \(wins)/200")
        #expect(wins >= 100)
    }

    @Test func typicalCrossingTime() {
        var total = 0.0
        for seed in 0..<UInt64(200) {
            var rng = SeededRNG(seed: seed)
            let puzzle = RoadCrossingGenerator.generate(difficulty: 0.35, rng: &rng)
            total += RoadCrossingBot.solve(puzzle, dt: Self.dt) ?? 0
        }
        let average = total / 200
        print("RoadCrossing d=0.35 average bot crossing time \(average)")
        #expect((3...15).contains(average), "average \(average)")
    }

    @Test func gapsRecurAtPlayerColumn() {
        // In any window of one full traffic period, every lane is clear for a hop plus margin.
        for seed in 0..<UInt64(100) {
            var rng = SeededRNG(seed: seed)
            let puzzle = RoadCrossingGenerator.generate(difficulty: 1, rng: &rng)
            let margin = RoadCrossingGenerator.params(difficulty: 1).gapMargin
            for lane in puzzle.lanes where !lane.isSafe {
                let loop = lane.period / abs(lane.speed)
                var found = false
                var t = 0.0
                while t < loop && !found {
                    found = !lane.isBlocked(from: t, duration: RoadCrossingTuning.hopTime + margin - 0.02)
                    t += 0.01
                }
                #expect(found, "seed \(seed)")
            }
        }
    }

    @Test func sweptCheckMatchesSampling() {
        var rng = SeededRNG(seed: 5)
        let puzzle = RoadCrossingGenerator.generate(difficulty: 0.7, rng: &rng)
        for lane in puzzle.lanes where !lane.isSafe {
            for i in 0..<200 {
                let t = Double(i) * 0.05
                if !lane.isBlocked(from: t, duration: 0.4) {
                    for k in 0...40 { #expect(!lane.isBlocked(at: t + 0.01 * Double(k))) }
                }
            }
        }
    }

    // MARK: Model

    /// Start row, one traffic lane with a single car, goal row.
    private func singleCarPuzzle(start: Double, speed: Double = 2) -> RoadCrossingPuzzle {
        let lane = RoadCrossingLane(isSafe: false, speed: speed, period: 10,
                                    cars: [RoadCrossingCar(start: start, length: 1.5)])
        return RoadCrossingPuzzle(lanes: [.safe, lane, .safe], attempts: 1)
    }

    @Test func hoppingIntoACarLoses() {
        // Car sits right on the player's column at t = 0.
        var model = RoadCrossingModel(puzzle: singleCarPuzzle(start: RoadCrossingTuning.playerX - 0.75))
        model.hop()
        while model.isHopping && model.outcome == .playing { model.step(dt: Self.dt) }
        #expect(model.outcome == .lost)
    }

    @Test func collisionLaneSwitchesHalfwayThroughTheHop() {
        // Car moving right is on the player's column at t = 0 but clears it within the first half of the hop.
        var model = RoadCrossingModel(puzzle: singleCarPuzzle(start: 3.5, speed: 4))
        #expect(model.puzzle.lanes[1].isBlocked(at: 0))
        model.hop()
        #expect(model.collisionRow == 0)
        while model.isHopping { model.step(dt: Self.dt) }
        #expect(model.collisionRow == 1)
        #expect(model.outcome == .playing)
    }

    @Test func standingInTrafficEventuallyLoses() {
        // Car is well to the left and drives right towards the player.
        var model = RoadCrossingModel(puzzle: singleCarPuzzle(start: 0.0))
        model.step(dt: Self.dt)
        // Hop in while the lane is clear, then just stand there until the car arrives.
        while model.puzzle.lanes[1].isBlocked(from: model.time, duration: 0.3) { model.step(dt: Self.dt) }
        model.hop()
        #expect(model.row == 1)
        while model.outcome == .playing && model.time < 20 {
            model.step(dt: Self.dt)
        }
        #expect(model.outcome == .lost)
    }

    @Test func safeRowIsSafeForever() {
        var model = RoadCrossingModel(puzzle: singleCarPuzzle(start: 0))
        for _ in 0..<(120 * 20) { model.step(dt: Self.dt) }
        #expect(model.outcome == .playing)
        #expect(model.row == 0)
    }

    @Test func tapsDuringAHopAreQueued() {
        var model = RoadCrossingModel(puzzle: singleCarPuzzle(start: 8))
        model.hop()
        model.hop()  // queued, not dropped
        #expect(model.row == 1)
        #expect(model.queuedHops == 1)
        model.hop()  // would go past the goal row: ignored
        #expect(model.queuedHops == 1)
        while model.outcome == .playing { model.step(dt: Self.dt) }
        #expect(model.row == model.puzzle.goalRow)
        #expect(model.outcome == .won)
    }

    @Test func crossingWins() {
        var model = RoadCrossingModel(puzzle: singleCarPuzzle(start: 8))
        model.hop()
        while model.isHopping { model.step(dt: Self.dt) }
        model.hop()
        #expect(model.row == model.puzzle.goalRow)
        #expect(model.outcome == .playing)  // still mid-hop
        while model.outcome == .playing { model.step(dt: Self.dt) }
        #expect(model.outcome == .won)
        model.hop()  // no further rows
        #expect(model.row == model.puzzle.goalRow)
    }

    @Test func laneWrapsAround() {
        let lane = RoadCrossingLane(isSafe: false, speed: -3, period: 9,
                                    cars: [RoadCrossingCar(start: 1, length: 1)])
        #expect(abs(lane.carX(lane.cars[0], at: 1) - 7) < 1e-9)
        #expect(abs(lane.carX(lane.cars[0], at: 4) - 7) < 1e-9)  // 1 - 12 + 18
        #expect(lane.gaps == [8])
    }
}
