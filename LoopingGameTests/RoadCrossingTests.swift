import Testing
@testable import LoopingGame

struct RoadCrossingTests {
    nonisolated static let difficulties: [Double] = [0, 0.2, 0.36, 0.52, 0.68, 0.84, 1]  // 0, then one per tier
    nonisolated static let tiers = [1, 2, 3, 4, 5, 6]
    static let seedCount: UInt64 = 200
    static let dt = 1.0 / 120

    @Test func tierTableMatchesSpec() {
        let rows = Tier.allCases.map { RoadCrossingGenerator.params(for: $0) }
        #expect(rows.map(\.trafficLanes) == [8, 10, 11, 13, 14, 14])
        #expect(rows.map(\.safeEvery) == [4, 5, 6, 0, 0, 0], "no resting on high tiers")
        #expect(rows.map(\.speed) == [1.54...2.97, 1.65...3.3, 1.87...3.63, 1.98...3.85, 2.2...4.18, 2.31...4.29])
        #expect(rows.map(\.carLength.upperBound) == [2.0, 2.2, 2.35, 2.5, 2.6, 2.7])
        #expect(rows.map(\.gapMargin) == [1.0, 0.9, 0.9, 0.85, 0.85, 0.85])
        #expect(RoadCrossingGenerator.params(difficulty: Tier.six.difficulty) == rows[5])
        // Each tier is at least as hard as the one before: faster or equal traffic, no more margin.
        for (a, b) in zip(rows, rows.dropFirst()) {
            #expect(b.speed.upperBound >= a.speed.upperBound && b.gapMargin <= a.gapMargin)
            #expect(b.trafficLanes >= a.trafficLanes)
        }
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
            #expect((8...16).contains(traffic.count))
            #expect(puzzle.lanes.filter { $0.bonus != nil }.count <= 1)
            let restRows = p.safeEvery > 0 ? (p.trafficLanes - 1) / p.safeEvery : 0
            #expect(puzzle.lanes.count == traffic.count + 2 + restRows)
            for lane in traffic {
                #expect(lane.period >= tune.width)
                #expect(lane.cars.count + (lane.bonus == nil ? 0 : 1) >= 2)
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
        // A bot with a much bigger reaction allowance than the one used for validation, and no
        // side steps, should still get across a fair share of puzzles. Players can also step left
        // and right to find an opening, so they have far more options than this bot.
        var wins = 0
        for seed in 0..<UInt64(200) {
            var rng = SeededRNG(seed: seed)
            let puzzle = RoadCrossingGenerator.generate(difficulty: difficulty, rng: &rng)
            if RoadCrossingBot.solve(puzzle, dt: Self.dt, reaction: 0.45, timeLimit: 40) != nil { wins += 1 }
        }
        print("RoadCrossing d=\(difficulty) slower bot wins \(wins)/200")
        #expect(wins >= 70)
    }

    @Test(arguments: tiers)
    func crossingTakesLessThanTheReward(tierNumber: Int) {
        let tier = Tier(rawValue: tierNumber)!
        // The forward-only waiting bot is slower than a player who also steps aside, so its average
        // crossing time is a fair upper bound for a win. It must leave the reward clearly ahead.
        var total = 0.0
        var longest = 0.0
        for seed in 0..<UInt64(200) {
            var rng = SeededRNG(seed: seed)
            let puzzle = RoadCrossingGenerator.generate(difficulty: tier.difficulty, rng: &rng)
            let time = RoadCrossingBot.solve(puzzle, dt: Self.dt) ?? RoadCrossingTuning.botTimeLimit
            total += time
            longest = max(longest, time)
        }
        let average = total / 200
        print("RoadCrossing tier \(tier.rawValue) average bot crossing \(average)s, longest \(longest)s")
        #expect(average >= 2.5, "average \(average)")
        #expect(average <= RoadCrossingGame.descriptor.reward - 3, "average \(average)")
    }

    @Test(arguments: tiers)
    func bonusDiamondsAppearSometimes(tierNumber: Int) {
        let tier = Tier(rawValue: tierNumber)!
        var rounds = 0
        for seed in 0..<UInt64(200) {
            var rng = SeededRNG(seed: seed)
            let puzzle = RoadCrossingGenerator.generate(difficulty: tier.difficulty, rng: &rng)
            guard let row = puzzle.bonusRow, let bonus = puzzle.lanes[row].bonus else { continue }
            rounds += 1
            let lane = puzzle.lanes[row]
            #expect(!lane.isSafe)
            #expect(lane.cars.count >= 1)
            #expect(bonus.length == RoadCrossingTuning.bonusWidth)
            #expect((0..<lane.period).contains(bonus.start))
            // The diamond never overlaps a car.
            for car in lane.cars {
                let gapAhead = (car.start - bonus.start - bonus.length + lane.period).truncatingRemainder(dividingBy: lane.period)
                let gapBehind = (bonus.start - car.start - car.length + lane.period).truncatingRemainder(dividingBy: lane.period)
                #expect(gapAhead > 0 && gapBehind > 0, "seed \(seed)")
            }
        }
        print("RoadCrossing tier \(tier.rawValue) bonus rounds \(rounds)/200")
        #expect((50...150).contains(rounds))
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
        while model.isMoving && model.outcome == .playing && model.time < 30 { model.step(dt: Self.dt) }
        #expect(model.outcome == .lost)
    }

    @Test func collisionLaneSwitchesHalfwayThroughTheHop() {
        // Car moving right is on the player's column at t = 0 but clears it within the first half of the hop.
        var model = RoadCrossingModel(puzzle: singleCarPuzzle(start: 3.5, speed: 4))
        #expect(model.puzzle.lanes[1].isBlocked(at: 0))
        model.hop()
        #expect(model.collisionRow == 0)
        while model.isMoving && model.time < 30 { model.step(dt: Self.dt) }
        #expect(model.collisionRow == 1)
        #expect(model.outcome == .playing)
    }

    @Test func standingInTrafficEventuallyLoses() {
        // Car is well to the left and drives right towards the player.
        var model = RoadCrossingModel(puzzle: singleCarPuzzle(start: 0.0))
        model.step(dt: Self.dt)
        // Hop in while the lane is clear, then just stand there until the car arrives.
        while model.puzzle.lanes[1].isBlocked(from: model.time, duration: 0.3) && model.time < 30 { model.step(dt: Self.dt) }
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
        #expect(model.queuedMoves.count == 1)
        model.hop()  // would go past the goal row: ignored
        #expect(model.queuedMoves.count == 1)
        while model.outcome == .playing && model.time < 30 { model.step(dt: Self.dt) }
        #expect(model.row == model.puzzle.goalRow)
        #expect(model.outcome == .won)
    }

    @Test func crossingWins() {
        var model = RoadCrossingModel(puzzle: singleCarPuzzle(start: 8))
        model.hop()
        while model.isMoving && model.time < 30 { model.step(dt: Self.dt) }
        model.hop()
        #expect(model.row == model.puzzle.goalRow)
        #expect(model.outcome == .playing)  // still mid-hop
        while model.outcome == .playing && model.time < 30 { model.step(dt: Self.dt) }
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

    // MARK: Moving back and sideways

    /// Start row, two traffic lanes, goal row. Lane 1 has one car; lane 2 has no cars, only an optional bonus.
    private func twoLanePuzzle(car start: Double, bonus: RoadCrossingCar? = nil) -> RoadCrossingPuzzle {
        let lane1 = RoadCrossingLane(isSafe: false, speed: 2, period: 10,
                                     cars: [RoadCrossingCar(start: start, length: 1.5)])
        let lane2 = RoadCrossingLane(isSafe: false, speed: 1, period: 10, cars: [], bonus: bonus)
        return RoadCrossingPuzzle(lanes: [.safe, lane1, lane2, .safe], attempts: 1)
    }

    private func settle(_ model: inout RoadCrossingModel) {
        while model.isMoving && model.outcome == .playing && model.time < 30 { model.step(dt: Self.dt) }
    }

    @Test func sideMovesStayOnTheBoard() {
        var model = RoadCrossingModel(puzzle: twoLanePuzzle(car: 8))
        #expect(model.column == RoadCrossingTuning.startColumn)
        for _ in 0..<10 {
            model.move(.left)
            settle(&model)
        }
        #expect(model.column == 0)
        #expect(model.playerX == 0.5)
        for _ in 0..<10 {
            model.move(.right)
            settle(&model)
        }
        #expect(model.column == RoadCrossingTuning.columns - 1)
        #expect(model.row == 0, "side steps never move you forward or back")
        #expect(model.outcome == .playing)
    }

    @Test func steppingAsideDodgesACar() {
        // A near-parked car sits on the start column in lane 1; the column beside it is clear.
        let lane1 = RoadCrossingLane(isSafe: false, speed: 0.01, period: 30,
                                     cars: [RoadCrossingCar(start: RoadCrossingTuning.playerX - 0.6, length: 1.2)])
        let puzzle = RoadCrossingPuzzle(lanes: [.safe, lane1, .safe], attempts: 1)
        var straight = RoadCrossingModel(puzzle: puzzle)
        straight.hop()
        settle(&straight)
        #expect(straight.outcome == .lost)

        var dodging = RoadCrossingModel(puzzle: puzzle)
        dodging.move(.right)
        dodging.move(.right)
        dodging.hop()
        dodging.hop()
        while dodging.outcome == .playing && dodging.time < 10 { dodging.step(dt: Self.dt) }
        #expect(dodging.outcome == .won)
    }

    @Test func sideStepIntoACarLoses() {
        // A near-parked car covers the column right of the player in lane 1, clear of the player's own column.
        let lane1 = RoadCrossingLane(isSafe: false, speed: 0.01, period: 30,
                                     cars: [RoadCrossingCar(start: 4.1, length: 1.2)])
        let puzzle = RoadCrossingPuzzle(lanes: [.safe, lane1, .safe], attempts: 1)
        var model = RoadCrossingModel(puzzle: puzzle)
        model.hop()
        settle(&model)
        #expect(model.outcome == .playing)
        model.move(.right)
        settle(&model)
        #expect(model.outcome == .lost)
        #expect(model.column == RoadCrossingTuning.startColumn + 1)
    }

    @Test func queuedMovesPlayOutInOrder() {
        var model = RoadCrossingModel(puzzle: twoLanePuzzle(car: 8))
        model.move(.right)
        model.move(.right)
        model.move(.forward)
        model.move(.left)
        #expect(model.queuedMoves == [.right, .forward, .left])
        while (model.isMoving || !model.queuedMoves.isEmpty) && model.time < 10 { model.step(dt: Self.dt) }
        #expect(model.row == 1)
        #expect(model.column == RoadCrossingTuning.startColumn + 1)
    }

    @Test func bonusIsCollectedOnceAndDisappears() {
        // The diamond sits on the player's column in lane 2, moving slowly right.
        let width = RoadCrossingTuning.bonusWidth
        let bonus = RoadCrossingCar(start: RoadCrossingTuning.playerX - width / 2, length: width)
        var model = RoadCrossingModel(puzzle: twoLanePuzzle(car: 8, bonus: bonus))
        #expect(model.puzzle.bonusRow == 2)
        model.hop()
        settle(&model)
        #expect(!model.bonusCollected)
        model.hop()
        #expect(model.row == 2)
        // Collected once the player counts as being in lane 2 (halfway through the hop).
        while model.collisionRow < 2 && model.time < 5 { model.step(dt: Self.dt) }
        #expect(model.bonusCollected)
        #expect(model.outcome == .playing)
        for _ in 0..<120 { model.step(dt: Self.dt) }
        #expect(model.bonusCollected)
        #expect(model.outcome == .playing)
    }

    @Test func bonusMissedWhenNotTouched() {
        // The diamond is on the far side of the lane and moving away.
        let bonus = RoadCrossingCar(start: 6.2, length: RoadCrossingTuning.bonusWidth)
        let lane = RoadCrossingLane(isSafe: false, speed: 0.5, period: 20, cars: [], bonus: bonus)
        var model = RoadCrossingModel(puzzle: RoadCrossingPuzzle(lanes: [.safe, lane, .safe], attempts: 1))
        model.hop()
        settle(&model)
        model.hop()
        while model.outcome == .playing && model.time < 30 { model.step(dt: Self.dt) }
        #expect(model.outcome == .won)
        #expect(!model.bonusCollected)
    }

    // MARK: - Rules without bonuses

    @Test(arguments: tiers)
    func noBonusDiamondWithoutBonuses(tier: Int) {
        let difficulty = Tier(rawValue: tier)!.difficulty
        var sawBonus = false
        for seed in 0..<UInt64(60) {
            var plainRNG = SeededRNG(seed: seed)
            let plain = RoadCrossingGenerator.generate(difficulty: difficulty, rng: &plainRNG, bonuses: false)
            var normalRNG = SeededRNG(seed: seed)
            let normal = RoadCrossingGenerator.generate(difficulty: difficulty, rng: &normalRNG)
            #expect(plain.bonusRow == nil)
            #expect(plain.lanes.allSatisfy { $0.bonus == nil })
            if let row = normal.bonusRow {
                sawBonus = true
                // The same traffic, with the car the diamond replaced still in its lane.
                #expect(plain.lanes.count == normal.lanes.count)
                #expect(plain.lanes[row].cars.count == normal.lanes[row].cars.count + 1)
            } else {
                #expect(plain == normal)
            }
        }
        #expect(sawBonus, "the normal rules still offer the diamond")
    }
}
