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
        #expect(rows.map(\.slack) == [4, 2, 2, 2, 2, 2])
        #expect(rows.allSatisfy { $0.slack % 2 == 0 }, "every route has the same parity, so odd slack is unusable")
        #expect(rows.map(\.minTurns) == [2, 3, 4, 5, 6, 7])
        #expect(rows.map { $0.startHeadings.contains(.up) } == [true, true, false, false, false, false])
        #expect(rows.allSatisfy { !$0.startHeadings.contains(.down) }, "never start facing the bottom edge")
    }

    @Test(arguments: difficulties)
    func everyGridIsSolvableWithinTheLimit(difficulty: Double) {
        let settings = PathfinderGenerator.settings(difficulty: difficulty)
        for seed in UInt64(0)..<400 {
            let p = puzzle(seed: seed, difficulty: difficulty)
            #expect(p.columns == settings.columns && p.rows == settings.rows)
            #expect(p.start.row == p.rows - 1 && p.goal.row == 0)
            #expect(settings.startHeadings.contains(p.startHeading))
            #expect(!p.isBlocked(p.start) && !p.isBlocked(p.goal))
            guard let route = PathfinderGenerator.solve(p) else {
                Issue.record("no route, seed \(seed) d \(difficulty)")
                continue
            }
            #expect(route.count == p.shortest)
            #expect(p.moveLimit == p.shortest + settings.slack)
            #expect(PathfinderGenerator.turns(in: route) >= settings.minTurns, "seed \(seed)")
            #expect(!PathfinderGenerator.headsDown(route, from: p.startHeading), "seed \(seed) d \(difficulty)")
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
