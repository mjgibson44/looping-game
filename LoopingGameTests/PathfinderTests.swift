import Testing
@testable import LoopingGame

struct PathfinderTests {
    nonisolated static let difficulties: [Double] = [0.2, 0.36, 0.52, 0.68, 0.84, 1]  // one per tier

    private func puzzle(seed: UInt64, difficulty: Double) -> PathfinderPuzzle {
        var rng = SeededRNG(seed: seed)
        return PathfinderGenerator.make(difficulty: difficulty, rng: &rng)
    }

    private typealias Cell = PathfinderPuzzle.Cell

    /// A hand-made open grid: start bottom-middle facing up, goal top-middle.
    private func openGrid(columns: Int = 3, rows: Int = 4, rocks: [Cell] = [], limit: Int = 10,
                          heading: PathfinderHeading = .up) -> PathfinderPuzzle {
        var blocked = Array(repeating: false, count: columns * rows)
        for rock in rocks { blocked[rock.row * columns + rock.column] = true }
        return PathfinderPuzzle(columns: columns, rows: rows, blocked: blocked, start: Cell(column: 1, row: rows - 1),
                                startHeading: heading, goal: Cell(column: 1, row: 0), shortest: rows - 1, moveLimit: limit)
    }

    // MARK: - Headings

    @Test func turnsAreRelativeToTheWayYouFace() {
        #expect(PathfinderHeading.up.applying(.left) == .left)
        #expect(PathfinderHeading.up.applying(.right) == .right)
        #expect(PathfinderHeading.down.applying(.left) == .right)
        #expect(PathfinderHeading.down.applying(.right) == .left)
        #expect(PathfinderHeading.left.applying(.left) == .down)
        #expect(PathfinderHeading.right.applying(.forward) == .right)
    }

    // MARK: - Generator

    @Test func generatorIsDeterministic() {
        #expect(puzzle(seed: 3, difficulty: 1) == puzzle(seed: 3, difficulty: 1))
        #expect(puzzle(seed: 3, difficulty: 1) != puzzle(seed: 4, difficulty: 1))
    }

    @Test func tierTableMatchesSpec() {
        let rows = Tier.allCases.map { PathfinderGenerator.settings(for: $0) }
        #expect(rows.map(\.columns) == [5, 6, 6, 7, 7, 8])
        #expect(rows.map(\.rows) == [6, 7, 8, 8, 9, 9])
        #expect(rows.map(\.slack) == [4, 2, 2, 2, 2, 0])
        #expect(rows.allSatisfy { $0.slack % 2 == 0 }, "every route has the same parity, so odd slack is unusable")
        #expect(rows.map(\.minTurns) == [2, 3, 4, 4, 5, 5])
        #expect(rows.map { $0.startHeadings.contains(.up) } == [true, true, false, true, true, true])
        #expect(rows.filter { $0.start == .bottom }.allSatisfy { !$0.startHeadings.contains(.down) },
                "never start facing the bottom edge")
        #expect(rows.map(\.start) == [.bottom, .bottom, .bottom, .middle, .middle, .middle])
        #expect(rows.map(\.routes) == [.any, .any, .any, .several, .several, .onlyOne])
    }

    @Test(arguments: difficulties)
    func everyGridIsSolvableWithinTheLimit(difficulty: Double) {
        let settings = PathfinderGenerator.settings(difficulty: difficulty)
        for seed in UInt64(0)..<300 {
            let p = puzzle(seed: seed, difficulty: difficulty)
            #expect(p.columns == settings.columns && p.rows == settings.rows)
            switch settings.start {
            case .bottom:
                #expect(p.start.row == p.rows - 1 && p.goal.row == 0)
            case .middle:
                #expect(((p.columns - 1) / 2...p.columns / 2).contains(p.start.column))
                #expect(((p.rows - 1) / 2...p.rows / 2).contains(p.start.row))
                #expect(p.goal.row == 0 || p.goal.row == p.rows - 1 || p.goal.column == 0 || p.goal.column == p.columns - 1)
                #expect(abs(p.goal.column - p.start.column) + abs(p.goal.row - p.start.row) >= PathfinderGenerator.minGoalDistance)
            }
            #expect(settings.startHeadings.contains(p.startHeading))
            #expect(!p.isBlocked(p.start) && !p.isBlocked(p.goal))
            guard let route = PathfinderGenerator.solve(p) else {
                Issue.record("no route, seed \(seed) d \(difficulty)")
                continue
            }
            #expect(route.count == p.shortest)
            #expect(p.moveLimit == p.shortest + settings.slack)
            #expect(PathfinderGenerator.turns(in: route) >= settings.minTurns, "seed \(seed)")
            if settings.start == .bottom {
                #expect(!PathfinderGenerator.headsDown(route, from: p.startHeading), "seed \(seed) d \(difficulty)")
            }
            #expect(PathfinderGenerator.hasRoutes(p, settings.routes), "seed \(seed) d \(difficulty)")
            // There's always a first move that doesn't crash.
            #expect(PathfinderMove.allCases.contains { !p.isBlocked(p.start.moved(p.startHeading.applying($0))) })
            // Replaying the route wins on its last move.
            var model = PathfinderModel(puzzle: p)
            for move in route {
                #expect(model.outcome == .playing)
                model.move(move)
            }
            #expect(model.outcome == .won, "seed \(seed) d \(difficulty)")
            #expect(model.movesLeft == settings.slack)
            #expect(model.madePar && model.canMakePar, "the shortest route makes par")
        }
    }

    @Test func middleTiersOfferSeveralWaysAndTheTopTierJustOne() {
        for seed in UInt64(0)..<200 {
            let several = puzzle(seed: seed, difficulty: 0.68)
            let working = PathfinderGenerator.firstMoveRouteLengths(several).filter { ($0 ?? .max) <= several.moveLimit }
            #expect(working.count >= 2, "tier 4 seed \(seed): at least two first moves still make it")

            let one = puzzle(seed: seed, difficulty: 1)
            let lengths = PathfinderGenerator.firstMoveRouteLengths(one).compactMap { $0 }
            #expect(lengths.filter { $0 <= one.moveLimit }.count == 1, "tier 6 seed \(seed): one first move")
            #expect(PathfinderGenerator.shortestRouteCount(one) == 1, "tier 6 seed \(seed): one route")
            #expect(lengths.contains { $0 > one.moveLimit && $0 <= one.moveLimit + PathfinderGenerator.decoyExtra },
                    "tier 6 seed \(seed): a decoy that's nearly short enough")
        }
    }

    @Test func shortestRouteCountTellsOneRouteFromSeveral() {
        #expect(PathfinderGenerator.shortestRouteCount(openGrid()) == 1, "straight up is the only 3-move route")
        // To the top-left corner from bottom-middle, several 4-move routes turn left at different rows.
        let open = openGrid()
        let corner = PathfinderPuzzle(columns: open.columns, rows: open.rows, blocked: open.blocked, start: open.start,
                                      startHeading: .up, goal: Cell(column: 0, row: 0), shortest: 4, moveLimit: 10)
        #expect(PathfinderGenerator.shortestRouteCount(corner) == 2, "counts stop at 2")
        #expect(PathfinderGenerator.firstMoveRouteLengths(corner) == [4, 4, 6], "left, forward, right")
        let walled = openGrid(rocks: [Cell(column: 0, row: 2), Cell(column: 0, row: 1)])
        #expect(PathfinderGenerator.firstMoveRouteLengths(walled) == [nil, 3, 5])
    }

    @Test func headsDownSpotsADoubleBack() {
        #expect(!PathfinderGenerator.headsDown([.forward, .left, .right, .right, .left], from: .up))
        #expect(PathfinderGenerator.headsDown([.left, .left], from: .up), "two lefts from up face down")
        #expect(PathfinderGenerator.headsDown([.left], from: .left), "a left turn from left faces down")
        #expect(!PathfinderGenerator.headsDown([.right, .right], from: .left), "a hairpin at the top is fine")
    }

    // MARK: - Model

    @Test func steppingIntoARockLoses() {
        var model = PathfinderModel(puzzle: openGrid(rocks: [Cell(column: 1, row: 2)]))
        model.move(.forward)
        #expect(model.outcome == .lost)
        #expect(model.loss == .crashed)
        #expect(model.crashCell == Cell(column: 1, row: 2))
        #expect(model.cell == Cell(column: 1, row: 3))
    }

    @Test func steppingOffTheGridLoses() {
        var model = PathfinderModel(puzzle: openGrid(heading: .down))
        model.move(.forward)
        #expect(model.loss == .crashed)
        var sideways = PathfinderModel(puzzle: openGrid())
        sideways.move(.left)
        #expect(sideways.outcome == .playing)
        #expect(sideways.cell == Cell(column: 0, row: 3))
        sideways.move(.left)
        #expect(sideways.loss == .crashed, "facing left, a left turn points down off the grid")
    }

    @Test func runningOutOfMovesLoses() {
        var model = PathfinderModel(puzzle: openGrid(limit: 4))
        model.move(.left)
        model.move(.right)
        model.move(.right)
        #expect(model.outcome == .playing)
        #expect(model.movesLeft == 1)
        model.move(.left)
        #expect(model.outcome == .lost)
        #expect(model.loss == .outOfMoves)
    }

    @Test func parNeedsTheFewestMoves() {
        // Straight up is par (3). A detour still wins, but loses the bonus as soon as it starts.
        var straight = PathfinderModel(puzzle: openGrid())
        for _ in 0..<3 { straight.move(.forward) }
        #expect(straight.outcome == .won && straight.madePar)

        var detour = PathfinderModel(puzzle: openGrid())
        detour.move(.forward)
        #expect(detour.canMakePar)
        detour.move(.left)
        #expect(!detour.canMakePar)
        detour.move(.right)
        detour.move(.right)
        detour.move(.left)
        #expect(detour.outcome == .won)
        #expect(!detour.madePar)
    }

    @Test func parIsReportedOnlyOnAWin() {
        var model = PathfinderModel(puzzle: openGrid(rocks: [Cell(column: 1, row: 2)]))
        model.move(.forward)
        #expect(model.outcome == .lost)
        #expect(!model.madePar && !model.canMakePar)
    }

    @Test func reachingTheGoalWinsAndFreezes() {
        var model = PathfinderModel(puzzle: openGrid())
        for _ in 0..<3 { model.move(.forward) }
        #expect(model.outcome == .won)
        #expect(model.trail.count == 4)
        model.move(.forward)
        #expect(model.moves == 3)
    }

    // MARK: - Points quality

    @Test func movesQualityFallsFromParToTheLimit() {
        #expect(PathfinderModel.movesQuality(moves: 5, shortest: 5, moveLimit: 9) == 1)
        #expect(PathfinderModel.movesQuality(moves: 7, shortest: 5, moveLimit: 9) == 0.5)
        #expect(PathfinderModel.movesQuality(moves: 9, shortest: 5, moveLimit: 9) == 0)
        #expect(PathfinderModel.movesQuality(moves: 4, shortest: 4, moveLimit: 4) == 1)  // no slack
    }

    @Test func qualityIsReportedForWinsOnly() {
        var straight = PathfinderModel(puzzle: openGrid(limit: 7))
        for _ in 0..<3 { straight.move(.forward) }
        #expect(straight.quality == 1)

        // Par 3, limit 7: a 5-move detour is halfway.
        var detour = PathfinderModel(puzzle: openGrid(limit: 7))
        for move: PathfinderMove in [.forward, .left, .right, .right, .left] { detour.move(move) }
        #expect(detour.outcome == .won)
        #expect(detour.quality == 0.5)

        var crashed = PathfinderModel(puzzle: openGrid(rocks: [Cell(column: 1, row: 2)]))
        crashed.move(.forward)
        #expect(crashed.outcome == .lost)
        #expect(crashed.quality == 0)
    }
}
