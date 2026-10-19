import Foundation

enum CubeCountStyle: String, CaseIterable {
    case terraces, pyramid, towers, lShape, steps, blocks
    /// Monotone staircase rising toward the back corner. Always fair; used only as a fallback.
    case staircase

    static let primary: [CubeCountStyle] = [.terraces, .pyramid, .towers, .lShape, .steps, .blocks]
}

/// A heightmap of solid cube columns on a size × size footprint.
struct CubeCountPuzzle: Equatable {
    let size: Int
    /// Row-major: index = y * size + x.
    let heights: [Int]
    let style: CubeCountStyle

    var count: Int { heights.reduce(0, +) }

    /// 0 outside the footprint.
    func height(x: Int, y: Int) -> Int {
        guard x >= 0, y >= 0, x < size, y < size else { return 0 }
        return heights[y * size + x]
    }
}

enum CubeCountGenerator {
    /// Smallest and largest count any tier can produce (two digits on the pad).
    static let absoluteCountRange = 12...36

    struct Parameters: Equatable {
        let size: Int
        let maxHeight: Int
        let countRange: ClosedRange<Int>
        /// Chance a puzzle is forced to the `.towers` style (otherwise every primary style is equally likely).
        let towerBias: Double
        /// Shortest tower the `.towers` style builds.
        let minTowerHeight: Int
    }

    // MARK: - Tier table (tune here)
    //
    // | Tier | Cubes | Base | Max height | Tower bias | Min tower |
    // |------|-------|------|------------|------------|-----------|
    // | 1    | 12–18 | 4×4  | 4          | 0          | 2         |
    // | 2    | 15–22 | 5×5  | 4          | 0          | 2         |
    // | 3    | 18–26 | 5×5  | 5          | 0          | 2         |
    // | 4    | 22–30 | 6×6  | 5          | 0.2        | 3         |
    // | 5    | 25–33 | 6×6  | 6          | 0.3        | 3         |
    // | 6    | 28–36 | 6×6  | 6          | 0.4        | 3         |
    //
    // Counting is player-paced: the top tier's 36 cubes take a quick counter about 8s, inside the 11s reward.
    static func parameters(difficulty: Double) -> Parameters {
        let tier = Tier(difficulty: difficulty)
        return Parameters(
            size: tier.pick(4, 5, 5, 6, 6, 6),
            maxHeight: tier.pick(4, 4, 5, 5, 6, 6),
            countRange: tier.pick(12...18, 15...22, 18...26, 22...30, 25...33, 28...36),
            towerBias: tier.pick(0, 0, 0, 0.2, 0.3, 0.4),
            minTowerHeight: tier.pick(2, 2, 2, 3, 3, 3)
        )
    }

    static let maxAttempts = 40
    /// Swaps `repair` may make before an attempt is given up.
    static let maxRepairs = 16

    static func generate(difficulty: Double, rng: inout SeededRNG) -> CubeCountPuzzle {
        let params = parameters(difficulty: difficulty)
        for _ in 0..<maxAttempts {
            let style: CubeCountStyle = rng.chance(params.towerBias) ? .towers : CubeCountStyle.primary.randomElement(using: &rng)!
            let target = Int.random(in: params.countRange, using: &rng)
            var grid = CubeCountHeightGrid(size: params.size, maxHeight: params.maxHeight)
            build(style, into: &grid, target: target, params: params, rng: &rng)
            grid.adjust(toCount: target, rng: &rng)
            guard grid.count == target, grid.nonEmptyColumns >= 3 else { continue }
            // Fairness depends on which way the pile faces, so try its four mirror images, then
            // repair the first one if none is fair as built.
            let flips = [0, 1, 2, 3].shuffled(using: &rng)
            for flip in flips {
                let puzzle = CubeCountPuzzle(size: params.size, heights: grid.mirrored(flip), style: style)
                if CubeCountFairness.isFair(puzzle) { return puzzle }
            }
            if let puzzle = repaired(CubeCountPuzzle(size: params.size, heights: grid.mirrored(flips[0]), style: style)) {
                return puzzle
            }
        }
        // Fallback: always fair by construction.
        let target = Int.random(in: params.countRange, using: &rng)
        var grid = CubeCountHeightGrid(size: params.size, maxHeight: params.maxHeight)
        buildStaircase(into: &grid, target: target, rng: &rng)
        return CubeCountPuzzle(size: params.size, heights: grid.heights, style: .staircase)
    }

    /// Cells in front of a column (toward the viewer) that can hide it or its foot, nearest first.
    private static let frontOffsets = [(1, 1), (1, 0), (0, 1), (2, 1), (1, 2), (2, 2), (2, 0), (0, 2)]

    /// Moves tall columns away from the viewer until the picture has one reading. Each step finds
    /// the first cell that breaks the fairness rule and swaps its height with the tallest taller
    /// column just in front of it. Swaps keep the count and the set of column heights, and every
    /// one moves cubes strictly backward, so the loop always ends. Nil if it gets stuck.
    static func repaired(_ puzzle: CubeCountPuzzle) -> CubeCountPuzzle? {
        let n = puzzle.size
        var heights = puzzle.heights
        for _ in 0...maxRepairs {
            let current = CubeCountPuzzle(size: n, heights: heights, style: puzzle.style)
            guard let cell = CubeCountFairness.problem(in: current) else { return current }
            let x = cell % n, y = cell / n
            let front = frontOffsets
                .map { (x: x + $0.0, y: y + $0.1) }
                .filter { $0.x < n && $0.y < n }
                .map { $0.y * n + $0.x }
            guard let taller = front.max(by: { heights[$0] < heights[$1] }), heights[taller] > heights[cell] else { return nil }
            heights.swapAt(cell, taller)
        }
        return nil
    }

    // MARK: - Styles

    static func build(
        _ style: CubeCountStyle, into grid: inout CubeCountHeightGrid, target: Int, params: Parameters, rng: inout SeededRNG
    ) {
        switch style {
        case .terraces: buildTerraces(into: &grid, target: target, rng: &rng)
        case .pyramid: buildPyramid(into: &grid, rng: &rng)
        case .towers: buildTowers(into: &grid, minHeight: params.minTowerHeight, rng: &rng)
        case .lShape: buildLShape(into: &grid, rng: &rng)
        case .steps: buildSteps(into: &grid, rng: &rng)
        case .blocks: buildBlocks(into: &grid, target: target, rng: &rng)
        case .staircase: buildStaircase(into: &grid, target: target, rng: &rng)
        }
    }

    /// A random walk that drops a cube wherever it goes: clumpy, organic terraces.
    private static func buildTerraces(into grid: inout CubeCountHeightGrid, target: Int, rng: inout SeededRNG) {
        let n = grid.size
        var x = Int.random(in: 0..<n, using: &rng), y = Int.random(in: 0..<n, using: &rng)
        var guardSteps = 0
        while grid.count < target, guardSteps < 2000 {
            guardSteps += 1
            if grid[x, y] < grid.maxHeight { grid[x, y] += 1 }
            if rng.chance(0.7) {
                let (dx, dy) = [(1, 0), (-1, 0), (0, 1), (0, -1)].randomElement(using: &rng)!
                x = min(n - 1, max(0, x + dx))
                y = min(n - 1, max(0, y + dy))
            }
        }
    }

    /// Pyramid (diamond rings) or ziggurat (square rings) around a peak.
    private static func buildPyramid(into grid: inout CubeCountHeightGrid, rng: inout SeededRNG) {
        let n = grid.size
        let cx = Int.random(in: 0..<n, using: &rng), cy = Int.random(in: 0..<n, using: &rng)
        let peak = Int.random(in: max(2, grid.maxHeight - 1)...grid.maxHeight, using: &rng)
        let ziggurat = rng.chance(0.5)
        for y in 0..<n {
            for x in 0..<n {
                let dx = abs(x - cx), dy = abs(y - cy)
                let distance = ziggurat ? max(dx, dy) : dx + dy
                grid[x, y] = max(0, peak - distance)
            }
        }
    }

    /// A handful of separate towers, each at least `minHeight` tall.
    private static func buildTowers(into grid: inout CubeCountHeightGrid, minHeight: Int, rng: inout SeededRNG) {
        let n = grid.size
        let towerCount = Int.random(in: 3...min(7, n + 1), using: &rng)
        let cells = Array(0..<(n * n)).shuffled(using: &rng).prefix(towerCount)
        for cell in cells {
            grid.heights[cell] = Int.random(in: min(minHeight, grid.maxHeight)...grid.maxHeight, using: &rng)
        }
    }

    /// Two walls meeting at a corner, one or two cubes thick.
    private static func buildLShape(into grid: inout CubeCountHeightGrid, rng: inout SeededRNG) {
        let n = grid.size
        let thickness = Int.random(in: 1...2, using: &rng)
        let cx = Int.random(in: 0...(n - thickness), using: &rng)
        let cy = Int.random(in: 0...(n - thickness), using: &rng)
        let base = Int.random(in: 1...grid.maxHeight, using: &rng)
        let armX = Int.random(in: 2...n, using: &rng)
        let armY = Int.random(in: 2...n, using: &rng)
        let flipX = rng.chance(0.5), flipY = rng.chance(0.5)
        for i in 0..<armX {
            for t in 0..<thickness {
                let x = flipX ? cx - i : cx + i
                let wobble = Int.random(in: -1...1, using: &rng)
                grid.setClamped(x, cy + t, base + wobble)
            }
        }
        for i in 0..<armY {
            for t in 0..<thickness {
                let y = flipY ? cy - i : cy + i
                let wobble = Int.random(in: -1...1, using: &rng)
                grid.setClamped(cx + t, y, base + wobble)
            }
        }
    }

    /// A staircase along one axis or the diagonal, over a sub-rectangle of the footprint.
    private static func buildSteps(into grid: inout CubeCountHeightGrid, rng: inout SeededRNG) {
        let n = grid.size
        let w = Int.random(in: 2...n, using: &rng), d = Int.random(in: 2...n, using: &rng)
        let ox = Int.random(in: 0...(n - w), using: &rng), oy = Int.random(in: 0...(n - d), using: &rng)
        let axis = Int.random(in: 0...2, using: &rng)
        let ascending = rng.chance(0.5)
        let start = Int.random(in: 1...2, using: &rng)
        for y in 0..<d {
            for x in 0..<w {
                var t: Int
                switch axis {
                case 0: t = x
                case 1: t = y
                default: t = (x + y) / 2
                }
                let span = axis == 0 ? w - 1 : (axis == 1 ? d - 1 : (w + d - 2) / 2)
                if !ascending { t = span - t }
                grid.setClamped(ox + x, oy + y, start + t)
            }
        }
    }

    /// Rectangular boxes stacked on each other.
    private static func buildBlocks(into grid: inout CubeCountHeightGrid, target: Int, rng: inout SeededRNG) {
        let n = grid.size
        var guardSteps = 0
        while grid.count < target, guardSteps < 40 {
            guardSteps += 1
            let w = Int.random(in: 1...min(3, n), using: &rng), d = Int.random(in: 1...min(3, n), using: &rng)
            let ox = Int.random(in: 0...(n - w), using: &rng), oy = Int.random(in: 0...(n - d), using: &rng)
            let boxHeight = Int.random(in: 1...2, using: &rng)
            for y in oy..<(oy + d) {
                for x in ox..<(ox + w) {
                    grid.setClamped(x, y, grid[x, y] + boxHeight)
                }
            }
        }
    }

    /// Heights never increase toward the viewer (+x, +y), so every top and every exposed side is in
    /// plain sight. Grown one cube at a time to hit the exact target.
    static func buildStaircase(into grid: inout CubeCountHeightGrid, target: Int, rng: inout SeededRNG) {
        let n = grid.size
        while grid.count < target {
            var candidates: [Int] = []
            for y in 0..<n {
                for x in 0..<n {
                    let h = grid[x, y]
                    guard h < grid.maxHeight else { continue }
                    if x > 0, grid[x - 1, y] <= h { continue }
                    if y > 0, grid[x, y - 1] <= h { continue }
                    candidates.append(y * n + x)
                }
            }
            guard let cell = candidates.randomElement(using: &rng) else { return }
            grid.heights[cell] += 1
        }
    }
}

/// Mutable heightmap used while building a puzzle.
struct CubeCountHeightGrid {
    let size: Int
    let maxHeight: Int
    var heights: [Int]

    init(size: Int, maxHeight: Int) {
        self.size = size
        self.maxHeight = maxHeight
        heights = Array(repeating: 0, count: size * size)
    }

    var count: Int { heights.reduce(0, +) }
    var nonEmptyColumns: Int { heights.filter { $0 > 0 }.count }

    subscript(x: Int, y: Int) -> Int {
        get { heights[y * size + x] }
        set { heights[y * size + x] = newValue }
    }

    /// Mirror image: bit 0 flips x, bit 1 flips y. (Swapping x and y never changes fairness: the view is symmetric.)
    func mirrored(_ flip: Int) -> [Int] {
        var result = heights
        for y in 0..<size {
            for x in 0..<size {
                let sx = flip & 1 != 0 ? size - 1 - x : x
                let sy = flip & 2 != 0 ? size - 1 - y : y
                result[y * size + x] = heights[sy * size + sx]
            }
        }
        return result
    }

    mutating func setClamped(_ x: Int, _ y: Int, _ value: Int) {
        guard x >= 0, y >= 0, x < size, y < size else { return }
        self[x, y] = min(maxHeight, max(0, value))
    }

    /// Nudges single cubes on or off until the total matches, keeping the overall shape.
    mutating func adjust(toCount target: Int, rng: inout SeededRNG) {
        while count > target {
            let filled = heights.indices.filter { heights[$0] > 0 }
            // Prefer trimming the tallest columns so the silhouette stays tidy.
            let tallest = filled.map { heights[$0] }.max() ?? 0
            let pool = rng.chance(0.6) ? filled.filter { heights[$0] == tallest } : filled
            guard let cell = pool.randomElement(using: &rng) else { return }
            heights[cell] -= 1
        }
        while count < target {
            let growable = heights.indices.filter { cell in
                guard heights[cell] < maxHeight else { return false }
                if heights[cell] > 0 { return true }
                let x = cell % size, y = cell / size
                return [(1, 0), (-1, 0), (0, 1), (0, -1)].contains { dx, dy in
                    let nx = x + dx, ny = y + dy
                    return nx >= 0 && ny >= 0 && nx < size && ny < size && self[nx, ny] > 0
                }
            }
            let pool = growable.isEmpty ? heights.indices.filter { heights[$0] < maxHeight } : growable
            guard let cell = pool.randomElement(using: &rng) else { return }
            heights[cell] += 1
        }
    }
}
