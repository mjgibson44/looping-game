import Testing
@testable import LoopingGame

struct SnakeTests {
    private func puzzle(difficulty: Double, seed: UInt64) -> SnakePuzzle {
        var rng = SeededRNG(seed: seed)
        return SnakeGenerator.make(difficulty: difficulty, rng: &rng)
    }

    private func custom(
        start: [SnakeCell], direction: SnakeDirection, obstacles: Set<SnakeCell> = [],
        items: [SnakeItem] = [], toCollect: Int = 3
    ) -> SnakePuzzle {
        SnakePuzzle(
            obstacles: obstacles, start: start, startDirection: direction, itemsToCollect: toCollect,
            concurrentItems: 1, initialItems: items, tickInterval: 0.2, startDelay: 0.6, spawnSeed: 1
        )
    }

    private func c(_ x: Int, _ y: Int) -> SnakeCell { SnakeCell(x: x, y: y) }

    /// Direction of the first step of a shortest path from the head to any item, avoiding
    /// walls, obstacles and the body (the tail is allowed since it moves away).
    private func autopilot(_ model: SnakeModel) -> SnakeDirection? {
        let blocked = Set(model.body.dropLast()).union(model.puzzle.obstacles)
        let targets = Set(model.items.map(\.cell))
        var firstStep: [SnakeCell: SnakeDirection] = [:]
        var queue: [SnakeCell] = []
        for direction in SnakeDirection.allCases where direction != model.heading.opposite {
            let next = model.head + direction
            guard SnakePuzzle.inBounds(next), !blocked.contains(next), firstStep[next] == nil else { continue }
            firstStep[next] = direction
            queue.append(next)
        }
        var index = 0
        while index < queue.count {
            let cell = queue[index]
            index += 1
            if targets.contains(cell) { return firstStep[cell] }
            for next in cell.neighbors where SnakePuzzle.inBounds(next) && !blocked.contains(next) && firstStep[next] == nil {
                firstStep[next] = firstStep[cell]
                queue.append(next)
            }
        }
        return queue.isEmpty ? nil : firstStep[queue[0]]
    }

    @Test func generatorInvariantsAcrossSeeds() {
        for seed in 0..<800 {
            let difficulty = Double(seed % 11) / 10
            let p = puzzle(difficulty: difficulty, seed: UInt64(seed))
            #expect(p.itemsToCollect == Int.lerp(4, 7, difficulty))
            #expect((4...7).contains(p.itemsToCollect))
            #expect(SnakeGenerator.isOpenLayout(p.obstacles), "seed \(seed)")
            #expect(p.obstacles.count >= 3)
            for cell in p.obstacles {
                #expect(cell.x >= 1 && cell.x <= SnakePuzzle.size - 2 && cell.y >= 1 && cell.y <= SnakePuzzle.size - 2)
            }

            // Start: contiguous, in bounds, clear of obstacles, with a free runway ahead.
            #expect(p.start.count == SnakePuzzle.startLength)
            #expect(Set(p.start).count == p.start.count)
            for (a, b) in zip(p.start, p.start.dropFirst()) {
                #expect(abs(a.x - b.x) + abs(a.y - b.y) == 1)
            }
            #expect(p.start[0] + p.startDirection.opposite == p.start[1])
            for cell in p.start {
                #expect(SnakePuzzle.inBounds(cell) && !p.obstacles.contains(cell))
            }
            var cursor = p.start[0]
            for _ in 0..<SnakePuzzle.startRunway {
                cursor = cursor + p.startDirection
                #expect(SnakePuzzle.inBounds(cursor) && !p.obstacles.contains(cursor), "seed \(seed) faces a block")
            }

            // Items: the right number, on free reachable cells.
            #expect(p.initialItems.count == min(p.concurrentItems, p.itemsToCollect))
            let reachable = SnakeGenerator.reachable(from: p.start[0], obstacles: p.obstacles)
            for item in p.initialItems {
                #expect(reachable.contains(item.cell))
                #expect(!p.start.contains(item.cell))
                #expect(!p.obstacles.contains(item.cell))
            }
            #expect(Set(p.initialItems.map(\.cell)).count == p.initialItems.count)
        }
    }

    @Test func generatorIsDeterministic() {
        #expect(puzzle(difficulty: 0.4, seed: 77) == puzzle(difficulty: 0.4, seed: 77))
    }

    @Test func autopilotCollectsEverythingAcrossSeeds() {
        for seed in 0..<400 {
            let difficulty = Double(seed % 6) / 5
            var model = SnakeModel(puzzle: puzzle(difficulty: difficulty, seed: UInt64(seed) &+ 5_000))
            for _ in 0..<2_000 where model.outcome == .playing {
                if let direction = autopilot(model) { model.turn(direction) }
                model.tick()
                // Never more items on the board than allowed, and they never sit on the snake or a block.
                #expect(model.items.count <= model.puzzle.concurrentItems)
                for item in model.items {
                    #expect(!model.body.contains(item.cell))
                    #expect(!model.puzzle.obstacles.contains(item.cell))
                }
            }
            #expect(model.outcome == .won, "seed \(seed) difficulty \(difficulty)")
            #expect(model.collected.count == model.puzzle.itemsToCollect)
            #expect(model.body.count == SnakePuzzle.startLength + model.puzzle.itemsToCollect)
        }
    }

    @Test func waitsBeforeMoving() {
        var model = SnakeModel(puzzle: custom(start: [c(5, 5), c(4, 5), c(3, 5)], direction: .right))
        model.step(dt: 0.55)
        #expect(model.head == c(5, 5))
        model.step(dt: 0.06 + 0.2)
        #expect(model.head == c(6, 5))
    }

    @Test func reversalsAndRepeatsAreIgnored() {
        var model = SnakeModel(puzzle: custom(start: [c(5, 5), c(4, 5), c(3, 5)], direction: .right))
        model.turn(.left)
        model.turn(.right)
        #expect(model.queuedTurns.isEmpty)
        model.turn(.up)
        model.turn(.down)  // reversal of the queued up
        model.turn(.left)
        #expect(model.queuedTurns == [.up, .left])
        model.turn(.down)  // queue is full
        #expect(model.queuedTurns == [.up, .left])
        model.tick()
        #expect(model.head == c(5, 4))
        model.tick()
        #expect(model.head == c(4, 4))
    }

    @Test func hittingTheWallLoses() {
        let edge = SnakePuzzle.size - 1
        var model = SnakeModel(puzzle: custom(start: [c(edge - 2, 5), c(edge - 3, 5), c(edge - 4, 5)], direction: .right))
        model.tick()
        model.tick()
        #expect(model.outcome == .playing)
        model.tick()
        #expect(model.outcome == .lost)
        #expect(model.crashCell == c(SnakePuzzle.size, 5))
    }

    @Test func hittingAnObstacleLoses() {
        var model = SnakeModel(puzzle: custom(start: [c(5, 5), c(4, 5), c(3, 5)], direction: .right, obstacles: [c(7, 5)]))
        model.tick()
        #expect(model.outcome == .playing)
        model.tick()
        #expect(model.outcome == .lost)
    }

    @Test func hittingItselfLoses() {
        let body = [c(4, 4), c(5, 4), c(5, 5), c(4, 5), c(3, 5), c(2, 5)]
        var model = SnakeModel(puzzle: custom(start: body, direction: .left))
        model.turn(.down)
        model.tick()
        #expect(model.outcome == .lost)
    }

    @Test func chasingTheTailIsAllowed() {
        let body = [c(4, 4), c(5, 4), c(5, 5), c(4, 5)]
        var model = SnakeModel(puzzle: custom(start: body, direction: .left))
        model.turn(.down)
        model.tick()
        #expect(model.outcome == .playing)
        #expect(model.head == c(4, 5))
    }

    @Test func eatingGrowsAndWins() {
        let items = [SnakeItem(cell: c(7, 5), kind: .star)]
        var model = SnakeModel(puzzle: custom(start: [c(5, 5), c(4, 5), c(3, 5)], direction: .right, items: items, toCollect: 2))
        model.tick()
        model.tick()
        #expect(model.collected == [.star])
        #expect(model.body.count == 4)
        #expect(model.items.count == 1)  // the next one spawned
        #expect(model.items[0].kind != .star)
        for _ in 0..<200 where model.outcome == .playing {
            if let direction = autopilot(model) { model.turn(direction) }
            model.tick()
        }
        #expect(model.outcome == .won)
        #expect(model.body.count == 5)
        #expect(model.items.isEmpty)
    }
}
