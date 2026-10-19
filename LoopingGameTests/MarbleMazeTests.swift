import Foundation
import Testing
@testable import LoopingGame

struct MarbleMazeTests {
    private typealias Cell = MarbleMazePuzzle.Cell
    private typealias Point = MarbleMazePuzzle.Point
    nonisolated private static let tiers = Tier.allCases
    private let dt = 1.0 / 120

    private func puzzle(seed: UInt64, tier: Tier) -> MarbleMazePuzzle {
        var rng = SeededRNG(seed: seed)
        return MarbleMazeGenerator.make(difficulty: tier.difficulty, rng: &rng)
    }

    /// A 3×2 maze: a corridor along the top row, with a side cell below the middle.
    ///
    ///     S . G
    ///       s      (`sideCell: false` walls the side cell off)
    private func handmade(holes: [Point] = [], bonus: Point? = nil, sideCell: Bool = true) -> MarbleMazePuzzle {
        MarbleMazePuzzle(
            columns: 3, rows: 2,
            openEast: [true, true, false, false, false, false],
            openSouth: [false, sideCell, false, false, false, false],
            start: Cell(column: 0, row: 0), goal: Cell(column: 2, row: 0),
            solution: [Cell(column: 0, row: 0), Cell(column: 1, row: 0), Cell(column: 2, row: 0)],
            holes: holes, laneMargin: 0.06, bonus: bonus, bonusSeconds: 3
        )
    }

    /// A PD controller that tilts the board toward each waypoint in turn, moving on once it's close.
    private func drive(
        _ model: inout MarbleMazeModel, through waypoints: [Point], timeLimit: Double = 30,
        reach: Double = 0.35, stop: (MarbleMazeModel) -> Bool = { _ in false }
    ) {
        var next = 0
        while model.outcome == .playing, model.time < timeLimit, !stop(model) {
            while next < waypoints.count - 1, model.position.distance(to: waypoints[next]) < reach { next += 1 }
            steer(&model, toward: waypoints[next], kp: 3, kd: 0.9)
        }
    }

    private func steer(_ model: inout MarbleMazeModel, toward target: Point, kp: Double, kd: Double) {
        let ux = kp * (target.x - model.position.x) - kd * model.vx
        let uy = kp * (target.y - model.position.y) - kd * model.vy
        // Board y runs down; the vertical stick's up tilts toward the top.
        model.step(dt: dt, tiltX: min(max(ux, -1), 1), tiltY: -min(max(uy, -1), 1))
    }

    /// The scripted player: plans a lane around the holes, then chases a point a little way
    /// ahead of it along that lane.
    private func solve(_ puzzle: MarbleMazePuzzle) -> MarbleMazeModel {
        var model = MarbleMazeModel(puzzle: puzzle)
        let lanes = LaneGrid(puzzle: puzzle, cells: Set(puzzle.solution), margin: puzzle.laneMargin)
        guard let path = lanes.path(from: puzzle.start.center, to: puzzle.goal.center, holes: puzzle.holes) else {
            return model
        }
        var progress = 0
        while model.outcome == .playing, model.time < 30 {
            let window = progress..<min(path.count, progress + 40)
            progress = window.min { model.position.distance(to: path[$0]) < model.position.distance(to: path[$1]) }!
            var ahead = progress
            var travelled = 0.0
            while ahead < path.count - 1, travelled < 0.6 {
                travelled += path[ahead].distance(to: path[ahead + 1])
                ahead += 1
            }
            steer(&model, toward: path[ahead], kp: 5, kd: 0.9)
        }
        return model
    }

    private func routeHoles(_ p: MarbleMazePuzzle) -> [Point] {
        let route = Set(p.solution)
        return p.holes.filter { route.contains(p.cell(at: $0)) }
    }

    // MARK: - Generator

    @Test func generatorIsDeterministic() {
        #expect(puzzle(seed: 7, tier: .three) == puzzle(seed: 7, tier: .three))
        #expect(puzzle(seed: 7, tier: .three) != puzzle(seed: 8, tier: .three))
    }

    @Test func tierTableGetsHarder() {
        let rows = Tier.allCases.map { MarbleMazeGenerator.settings(for: $0) }
        #expect(rows.map { "\($0.columns)x\($0.rows)" } == ["3x4", "4x5", "4x6", "5x6", "5x7", "6x7"])
        #expect(rows.map { $0.routeHoles + $0.sideHoles } == [2, 3, 4, 5, 6, 8])
        for (a, b) in zip(rows, rows.dropFirst()) {
            #expect(a.columns * a.rows < b.columns * b.rows)
            #expect(a.pathLength.lowerBound < b.pathLength.lowerBound)
            #expect(a.routeHoles <= b.routeHoles)
            #expect(a.laneMargin > b.laneMargin)
        }
        // Every tier has holes on the route, and a lane they leave fits a route hole that still
        // covers the middle of its cell.
        for row in rows {
            #expect(row.routeHoles >= 2)
            #expect(row.laneMargin > 0)
            #expect(MarbleMazeGenerator.minPush(margin: row.laneMargin) < MarbleMazeGenerator.maxPush)
            #expect((0...0.5).contains(row.sideOffset))
        }
    }

    @Test(arguments: tiers)
    func mazesArePerfect(tier: Tier) {
        for seed in UInt64(0)..<60 {
            let p = puzzle(seed: seed, tier: tier)
            let passages = p.openEast.filter { $0 }.count + p.openSouth.filter { $0 }.count
            #expect(passages == p.cellCount - 1, "seed \(seed)")
            // No passage through the outer wall.
            for r in 0..<p.rows { #expect(!p.openEast[r * p.columns + p.columns - 1]) }
            for c in 0..<p.columns { #expect(!p.openSouth[(p.rows - 1) * p.columns + c]) }
            // Connected: n − 1 passages and every cell reachable means a tree.
            #expect(MarbleMazeGenerator.tree(p, from: p.start).count == p.cellCount, "seed \(seed)")
        }
    }

    @Test(arguments: tiers)
    func routeLengthMatchesTier(tier: Tier) {
        let settings = MarbleMazeGenerator.settings(for: tier)
        for seed in UInt64(0)..<60 {
            let p = puzzle(seed: seed, tier: tier)
            #expect(p.solution.first == p.start)
            #expect(p.solution.last == p.goal)
            #expect(settings.pathLength.contains(p.pathLength), "seed \(seed) length \(p.pathLength)")
            for (a, b) in zip(p.solution, p.solution.dropFirst()) { #expect(p.isOpen(a, b)) }
            #expect(Set(p.solution).count == p.solution.count)
            #expect(p.solution == MarbleMazeGenerator.route(to: p.goal, parent: MarbleMazeGenerator.tree(p, from: p.start)))
        }
    }

    @Test(arguments: tiers)
    func holesSitOnTheRouteAndLeaveALane(tier: Tier) {
        let settings = MarbleMazeGenerator.settings(for: tier)
        let r = MarbleMazePuzzle.marbleRadius, w = MarbleMazePuzzle.wallHalfWidth, holeR = MarbleMazePuzzle.holeRadius
        for seed in UInt64(0)..<60 {
            let p = puzzle(seed: seed, tier: tier)
            #expect(p.holes.count == settings.routeHoles + settings.sideHoles, "seed \(seed)")
            #expect(p.laneMargin == settings.laneMargin)
            let onRoute = routeHoles(p)
            #expect(onRoute.count == settings.routeHoles, "seed \(seed)")
            for hole in onRoute {
                let cell = p.cell(at: hole)
                #expect(cell != p.start && cell != p.goal, "seed \(seed)")
                // Off-centre, but still over the route's centre line: rolling straight down the middle drops.
                #expect(hole.distance(to: cell.center) > 0.05, "seed \(seed)")
                #expect(p.distanceToSolution(hole) <= MarbleMazeGenerator.maxPush + 1e-9, "seed \(seed)")
                // In a straight cell the lane is the gap from the hole's far rim to the opposite wall.
                let index = p.solution.firstIndex(of: cell)!
                let before = p.solution[index - 1], after = p.solution[index + 1]
                if before.column == after.column || before.row == after.row {
                    let across = before.row == after.row ? abs(hole.y - cell.center.y) : abs(hole.x - cell.center.x)
                    let lane = (0.5 - w) - (holeR - across)
                    #expect(lane >= 2 * r + settings.laneMargin - 1e-9, "seed \(seed) lane \(lane)")
                }
            }
            // One hole per cell, never touching.
            for i in p.holes.indices {
                for j in p.holes.indices where j > i {
                    #expect(p.cell(at: p.holes[i]) != p.cell(at: p.holes[j]), "seed \(seed)")
                    #expect(p.holes[i].distance(to: p.holes[j]) >= 2 * holeR, "seed \(seed)")
                }
            }
            // Side holes stay out of the route's cells, clear of its centre line.
            for hole in p.holes where !onRoute.contains(hole) {
                #expect(!p.neighbors(of: p.start).contains(p.cell(at: hole)))
                #expect(p.distanceToSolution(hole) >= MarbleMazePuzzle.captureRadius + MarbleMazeGenerator.sideClearance - 1e-9)
            }
            // A marble widened by the lane margin still fits past every hole, together, to the
            // goal and to the bonus.
            let lanes = LaneGrid(puzzle: p, cells: Set(MarbleMazeGenerator.allCells(p)), margin: p.laneMargin)
            let targets = [p.goal.center] + (p.bonus.map { [$0] } ?? [])
            #expect(lanes.connects(p.start.center, to: targets, holes: p.holes), "seed \(seed)")
        }
    }

    @Test func laneCheckSpotsABlockedCorridor() {
        let corridor = handmade(sideCell: false)
        let lanes = LaneGrid(puzzle: corridor, cells: Set(corridor.solution), margin: 0.06)
        let start = Cell(column: 0, row: 0).center, goal = Cell(column: 2, row: 0).center
        // A hole in the middle of the corridor blocks it; pushed to one wall it leaves a lane.
        #expect(!lanes.connects(start, to: [goal], holes: [Point(x: 1.5, y: 0.5)]))
        let push = MarbleMazeGenerator.maxPush
        #expect(lanes.connects(start, to: [goal], holes: [Point(x: 1.5, y: 0.5 - push)]))
        // Two holes on opposite walls, side by side, close the lane between them.
        #expect(!lanes.connects(start, to: [goal], holes: [Point(x: 1.3, y: 0.5 - push), Point(x: 1.75, y: 0.5 + push)]))
        // Too narrow for the margin: a hole pushed less than `minPush` off the middle.
        let tooClose = MarbleMazeGenerator.minPush(margin: 0.06) - 0.03
        #expect(!lanes.connects(start, to: [goal], holes: [Point(x: 1.5, y: 0.5 - tooClose)]))
    }

    @Test(arguments: tiers)
    func bonusSitsInADeadEndOffTheRoute(tier: Tier) {
        var withBonus = 0
        for seed in UInt64(0)..<60 {
            let p = puzzle(seed: seed, tier: tier)
            guard let bonus = p.bonus else { continue }
            withBonus += 1
            let cell = p.cell(at: bonus)
            #expect(bonus == cell.center)
            #expect(p.neighbors(of: cell).count == 1, "seed \(seed)")
            #expect(!p.solution.contains(cell))
            #expect(p.holes.allSatisfy { p.cell(at: $0) != cell })
            // A short detour: within `maxBonusDetour` moves of the route.
            let parent = MarbleMazeGenerator.tree(p, from: cell)
            let detour = p.solution.map { MarbleMazeGenerator.route(to: $0, parent: parent).count - 1 }.min()!
            #expect(detour <= MarbleMazeGenerator.maxBonusDetour)
            #expect(p.bonusSeconds == MarbleMazeGenerator.bonusSeconds)
        }
        // Most mazes have one.
        #expect(withBonus > 30)
    }

    // MARK: - Model

    @Test(arguments: tiers)
    func scriptedPlayerWinsEveryTierWellInsideTheReward(tier: Tier) {
        let reward = MarbleMazeGame.descriptor.reward
        var times: [Double] = []
        for seed in UInt64(0)..<80 {
            let model = solve(puzzle(seed: seed, tier: tier))
            #expect(model.outcome == .won, "seed \(seed) tier \(tier.rawValue) \(model.outcome) at \(model.position)")
            times.append(model.time)
        }
        let worst = times.max()!
        let mean = times.reduce(0, +) / Double(times.count)
        print("MARBLE tier \(tier.rawValue): mean \(String(format: "%.2f", mean))s, worst \(String(format: "%.2f", worst))s")
        #expect(worst <= reward - 3)
        #expect(mean <= reward / 2)
    }

    @Test func rollingDownTheMiddleOfAHoledCellDrops() {
        // A route hole pushed toward the top wall, as the generator places them.
        let hole = Point(x: 1.5, y: 0.5 - MarbleMazeGenerator.maxPush)
        var straight = MarbleMazeModel(puzzle: handmade(holes: [hole]))
        for _ in 0..<600 where straight.outcome == .playing { straight.step(dt: dt, tiltX: 1, tiltY: 0) }
        #expect(straight.outcome == .lost)
        #expect(straight.lostHole == 0)
        // Frozen once lost.
        let position = straight.position
        straight.step(dt: dt, tiltX: 1, tiltY: 0)
        #expect(straight.position == position)

        // Steering through the lane below it gets past.
        var weaving = MarbleMazeModel(puzzle: handmade(holes: [hole]))
        drive(&weaving, through: [Point(x: 0.8, y: 0.78), Point(x: 1.5, y: 0.78), Point(x: 2.2, y: 0.78), Cell(column: 2, row: 0).center], reach: 0.15)
        #expect(weaving.outcome == .won)
    }

    @Test(arguments: tiers)
    func followingTheCentreLineFallsIn(tier: Tier) {
        // Every route hole covers its cell's centre, so a player who ignores them drops.
        for seed in UInt64(0)..<25 {
            let p = puzzle(seed: seed, tier: tier)
            var model = MarbleMazeModel(puzzle: p)
            drive(&model, through: p.solution.dropFirst().map(\.center), reach: 0.04)
            #expect(model.outcome == .lost, "seed \(seed)")
        }
    }

    @Test func reachingTheGoalWins() {
        var model = MarbleMazeModel(puzzle: handmade())
        for _ in 0..<600 where model.outcome == .playing { model.step(dt: dt, tiltX: 1, tiltY: 0) }
        #expect(model.outcome == .won)
        #expect(model.time < 2)
    }

    @Test func wallsBlock() {
        // Full tilt down from the start: the wall below holds the marble in the top row.
        var model = MarbleMazeModel(puzzle: handmade())
        for _ in 0..<360 { model.step(dt: dt, tiltX: 0, tiltY: -1) }
        #expect(model.outcome == .playing)
        #expect(abs(model.position.y - (1 - MarbleMazePuzzle.contactDistance)) < 1e-6)
        #expect(abs(model.position.x - 0.5) < 1e-9)
        #expect(abs(model.vy) < 0.05)
        // Full tilt left: the outer wall.
        for _ in 0..<360 { model.step(dt: dt, tiltX: -1, tiltY: 0) }
        #expect(abs(model.position.x - MarbleMazePuzzle.contactDistance) < 1e-6)
    }

    @Test(arguments: tiers)
    func marbleNeverEndsInsideAWall(tier: Tier) {
        for seed in UInt64(0)..<12 {
            var p = puzzle(seed: seed, tier: tier)
            // No holes or goal, so it keeps rolling.
            p = MarbleMazePuzzle(
                columns: p.columns, rows: p.rows, openEast: p.openEast, openSouth: p.openSouth,
                start: p.start, goal: Cell(column: -5, row: -5), solution: p.solution,
                holes: [], laneMargin: p.laneMargin, bonus: nil, bonusSeconds: 3
            )
            var model = MarbleMazeModel(puzzle: p)
            var rng = SeededRNG(seed: seed)
            var tiltX = 0.0, tiltY = 0.0
            for frame in 0..<(120 * 20) {
                // Slam the sticks to new random spots every quarter second.
                if frame % 30 == 0 {
                    tiltX = rng.chance(0.3) ? 0 : (rng.chance(0.5) ? -1 : 1)
                    tiltY = rng.unit() * 2 - 1
                }
                let cellBefore = p.cell(at: model.position)
                model.step(dt: dt, tiltX: tiltX, tiltY: tiltY)
                let wallGap = model.walls.map { $0.distance(to: model.position) }.min()!
                #expect(wallGap >= MarbleMazePuzzle.contactDistance - 1e-6, "seed \(seed) frame \(frame)")
                #expect((0...Double(p.columns)).contains(model.position.x))
                #expect((0...Double(p.rows)).contains(model.position.y))
                // It only ever moves between cells through a passage.
                let cellAfter = p.cell(at: model.position)
                #expect(cellAfter == cellBefore || p.isOpen(cellBefore, cellAfter), "seed \(seed) frame \(frame)")
            }
        }
    }

    @Test func bonusFiresOnce() {
        let bonus = Cell(column: 1, row: 1).center
        var model = MarbleMazeModel(puzzle: handmade(bonus: bonus))
        var flips = 0
        var was = false
        // Roll down onto the coin, back up, down again, then to the goal.
        let middle = Cell(column: 1, row: 0).center
        for target in [middle, bonus, middle, bonus, middle, Cell(column: 2, row: 0).center] {
            drive(&model, through: [target], reach: 0.1) { $0.position.distance(to: target) < 0.1 }
            if model.bonusCollected != was { flips += 1; was = model.bonusCollected }
        }
        #expect(model.bonusCollected)
        #expect(flips == 1)
        #expect(model.outcome == .won)
        // The detour is worth it but not needed: the coin's dead end is off the route.
        #expect(!handmade(bonus: bonus).solution.contains(Cell(column: 1, row: 1)))
    }

    @Test func stepIsDeterministic() {
        let p = puzzle(seed: 11, tier: .four)
        var a = MarbleMazeModel(puzzle: p)
        var b = MarbleMazeModel(puzzle: p)
        for i in 0..<600 {
            let x = sin(Double(i) * 0.05), y = cos(Double(i) * 0.031)
            a.step(dt: dt, tiltX: x, tiltY: y)
            b.step(dt: dt, tiltX: x, tiltY: y)
        }
        #expect(a.position == b.position)
        #expect(a.vx == b.vx && a.vy == b.vy)
    }
}
