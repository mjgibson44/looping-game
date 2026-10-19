import Testing
@testable import LoopingGame

struct CubeCountTests {
    static let difficulties: [Double] = Tier.allCases.map(\.difficulty)

    @Test func generatorInvariantsHoldOverManySeeds() {
        var styleCounts: [CubeCountStyle: Int] = [:]
        for difficulty in Self.difficulties {
            let params = CubeCountGenerator.parameters(difficulty: difficulty)
            for seed in 0..<150 as Range<UInt64> {
                var rng = SeededRNG(seed: seed &* 7919 &+ UInt64(difficulty * 1000))
                let puzzle = CubeCountGenerator.generate(difficulty: difficulty, rng: &rng)
                styleCounts[puzzle.style, default: 0] += 1
                #expect(puzzle.size == params.size)
                #expect(puzzle.heights.count == puzzle.size * puzzle.size)
                #expect(puzzle.count == puzzle.heights.reduce(0, +))
                #expect(CubeCountGenerator.absoluteCountRange.contains(puzzle.count))
                #expect(params.countRange.contains(puzzle.count))
                #expect(puzzle.heights.allSatisfy { (0...params.maxHeight).contains($0) })
                #expect(puzzle.heights.filter { $0 > 0 }.count >= 3)
                #expect(CubeCountFairness.isFair(puzzle), "seed \(seed) difficulty \(difficulty)")
            }
        }
        // Variety: every primary style shows up, and the fallback is rare.
        let total = styleCounts.values.reduce(0, +)
        print("CubeCount style distribution:", styleCounts.sorted { $0.key.rawValue < $1.key.rawValue })
        for style in CubeCountStyle.primary {
            #expect(styleCounts[style, default: 0] > total / 40, "style \(style) too rare")
        }
        #expect(styleCounts[.staircase, default: 0] < total / 20)
    }

    @Test func generatorIsDeterministic() {
        var a = SeededRNG(seed: 99), b = SeededRNG(seed: 99)
        #expect(CubeCountGenerator.generate(difficulty: 0.35, rng: &a) == CubeCountGenerator.generate(difficulty: 0.35, rng: &b))
    }

    @Test func puzzlesVaryAcrossSeeds() {
        var layouts = Set<[Int]>()
        for seed in 0..<200 as Range<UInt64> {
            var rng = SeededRNG(seed: seed)
            layouts.insert(CubeCountGenerator.generate(difficulty: 0.35, rng: &rng).heights)
        }
        #expect(layouts.count > 190)
    }

    @Test func tierTableMatchesSpec() {
        let tiers = Tier.allCases.map { CubeCountGenerator.parameters(difficulty: $0.difficulty) }
        #expect(tiers.map(\.size) == [4, 5, 5, 6, 6, 6])
        #expect(tiers.map(\.maxHeight) == [4, 4, 5, 5, 6, 6])
        #expect(tiers.map(\.countRange) == [12...18, 15...22, 18...26, 22...30, 25...33, 28...36])
        for params in tiers {
            #expect(params.countRange.lowerBound >= CubeCountGenerator.absoluteCountRange.lowerBound)
            #expect(params.countRange.upperBound <= CubeCountGenerator.absoluteCountRange.upperBound)
        }
        // The top tiers lean on the tall-tower style.
        #expect(tiers.map(\.towerBias) == [0, 0, 0, 0.2, 0.3, 0.4])
        // Steadily harder: never fewer cubes than the tier below.
        for (lower, upper) in zip(tiers, tiers.dropFirst()) {
            #expect(upper.countRange.lowerBound >= lower.countRange.lowerBound)
            #expect(upper.countRange.upperBound >= lower.countRange.upperBound)
        }
    }

    @Test func topTierFavoursTowers() {
        var towers = 0
        for seed in 0..<150 as Range<UInt64> {
            var rng = SeededRNG(seed: seed)
            if CubeCountGenerator.generate(difficulty: 1, rng: &rng).style == .towers { towers += 1 }
        }
        #expect(towers > 150 / 4)
    }

    @Test func staircaseFallbackIsAlwaysFair() {
        for seed in 0..<100 as Range<UInt64> {
            var rng = SeededRNG(seed: seed)
            for difficulty in Self.difficulties {
                let params = CubeCountGenerator.parameters(difficulty: difficulty)
                var grid = CubeCountHeightGrid(size: params.size, maxHeight: params.maxHeight)
                let target = Int.random(in: params.countRange, using: &rng)
                CubeCountGenerator.buildStaircase(into: &grid, target: target, rng: &rng)
                let puzzle = CubeCountPuzzle(size: params.size, heights: grid.heights, style: .staircase)
                #expect(puzzle.count == target)
                #expect(CubeCountFairness.isFair(puzzle))
            }
        }
    }

    // MARK: Fairness rule

    private func puzzle(_ rows: [[Int]]) -> CubeCountPuzzle {
        CubeCountPuzzle(size: rows.count, heights: rows.flatMap { $0 }, style: .blocks)
    }

    @Test func lonelyColumnIsFullyVisible() {
        let p = puzzle([[0, 0, 0], [0, 3, 0], [0, 0, 0]])
        let vis = CubeCountVisibility(puzzle: p)
        #expect(vis.fraction(x: 1, y: 1, z: 2, face: .top) > 0.95)
        for z in 0..<3 {
            #expect(vis.fraction(x: 1, y: 1, z: z, face: .left) > 0.95)
            #expect(vis.fraction(x: 1, y: 1, z: z, face: .right) > 0.95)
        }
        // Its foot meets the floor in plain view on both sides.
        #expect(vis.junction(upper: .init(x: 1, y: 1, z: 0, face: .right), lower: CubeCountVisibility.floor(x: 2, y: 1)) > 0.7)
        #expect(vis.junction(upper: .init(x: 1, y: 1, z: 0, face: .left), lower: CubeCountVisibility.floor(x: 1, y: 2)) > 0.7)
    }

    @Test func aCubeCouldHideBehindALoneTower() {
        // (0,0) is empty, but a cube there would sit exactly behind the tower's second cube: unfair.
        let middle = puzzle([[0, 0, 0], [0, 3, 0], [0, 0, 0]])
        #expect(CubeCountVisibility(puzzle: middle).ghostVisibility(x: 0, y: 0) < 0.05)
        #expect(!CubeCountFairness.isFair(middle))
        // In the back corner nothing can hide behind it.
        let corner = puzzle([[3, 0, 0], [0, 0, 0], [0, 0, 0]])
        #expect(CubeCountVisibility(puzzle: corner).ghostVisibility(x: 1, y: 1) > 0.9)
        #expect(CubeCountFairness.isFair(corner))
    }

    @Test func towerWithAHiddenFootIsUnfair() {
        // The playtest case: a tall back-centre tower whose foot is hidden behind the stacks in
        // front. Its top and every side face show, but not where it meets the floor, so it could be
        // a 6 here or a shorter tower further back. The old visible-faces rule accepted it.
        let blocked = puzzle([
            [0, 0, 6, 0, 0],
            [0, 0, 0, 1, 0],
            [0, 0, 1, 0, 0],
            [0, 0, 0, 0, 0],
            [0, 0, 0, 0, 0],
        ])
        let vis = CubeCountVisibility(puzzle: blocked)
        #expect(vis.fraction(x: 2, y: 0, z: 5, face: .top) > 0.95)
        #expect(vis.junction(upper: .init(x: 2, y: 0, z: 0, face: .right), lower: CubeCountVisibility.floor(x: 3, y: 0)) < 0.35)
        #expect(!CubeCountFairness.isFair(blocked))

        // Moving the near stack out of the way shows the foot again.
        let clear = puzzle([
            [0, 0, 6, 0, 0],
            [0, 0, 0, 0, 0],
            [0, 0, 1, 0, 0],
            [0, 0, 0, 0, 0],
            [0, 0, 0, 0, 0],
        ])
        #expect(CubeCountFairness.isFair(clear))
        #expect(CubeCountFairness.isFair(puzzle([[6, 0, 0, 0, 0], [0, 0, 0, 0, 0], [0, 0, 0, 0, 0], [0, 0, 0, 0, 0], [0, 0, 0, 0, 0]])))
        #expect(!CubeCountFairness.isFair(puzzle([[6, 0, 0, 0, 0], [0, 1, 1, 0, 0], [0, 1, 0, 0, 0], [0, 0, 0, 0, 0], [0, 0, 0, 0, 0]])))
    }

    @Test func repairMakesAnUnfairLayoutFairWithTheSameCount() {
        // The tower can hide a cube at (0,0); repair moves it into the back corner.
        let blocked = puzzle([[0, 0, 0], [0, 3, 1], [0, 2, 0]])
        let fixed = CubeCountGenerator.repaired(blocked)
        #expect(fixed != nil)
        if let fixed {
            #expect(CubeCountFairness.isFair(fixed))
            #expect(fixed.count == blocked.count)
            #expect(fixed.heights.sorted() == blocked.heights.sorted())
        }
    }

    @Test func columnHiddenBehindTallerFrontColumnIsUnfair() {
        // (0,0) height 1 sits directly behind (1,1) height 4 along the view direction.
        let p = puzzle([[1, 0, 0], [0, 4, 0], [0, 0, 0]])
        let vis = CubeCountVisibility(puzzle: p)
        #expect(vis.fraction(x: 0, y: 0, z: 0, face: .top) < 0.1)
        #expect(!CubeCountFairness.isFair(p))
    }

    @Test func backColumnPeekingOverEqualWallIsFair() {
        // (0,0) height 3 rises one cube above a wall of 2s; that top cube's sides are in plain view.
        let p = puzzle([[3, 2, 0], [2, 2, 0], [0, 0, 0]])
        let vis = CubeCountVisibility(puzzle: p)
        #expect(vis.fraction(x: 0, y: 0, z: 2, face: .top) > 0.95)
        #expect(vis.fraction(x: 0, y: 0, z: 2, face: .left) > 0.95)
        #expect(CubeCountFairness.isFair(p))
    }

    @Test func topVisibleButSidesHiddenIsUnfair() {
        // (0,0) height 4 shows its top, but the diagonal 3-tower hides the lower side faces it would
        // need to be measured against its 1-high neighbours, so its height is ambiguous.
        let q = puzzle([[4, 1, 0], [1, 3, 0], [0, 0, 0]])
        let vis = CubeCountVisibility(puzzle: q)
        #expect(vis.fraction(x: 0, y: 0, z: 3, face: .top) > 0.95)
        #expect(vis.fraction(x: 0, y: 0, z: 1, face: .right) < 0.1)
        #expect(!CubeCountFairness.isFair(q))
    }

    @Test func monotoneStaircaseIsFair() {
        #expect(CubeCountFairness.isFair(puzzle([[4, 3, 2, 1], [3, 3, 2, 1], [2, 2, 1, 0], [1, 1, 0, 0]])))
    }

    @Test func exposedFacesAreInPainterOrder() {
        let p = puzzle([[2, 1], [1, 3]])
        let faces = CubeIso.exposedFaces(p)
        let depths = faces.map { $0.x + $0.y + $0.z }
        #expect(depths == depths.sorted())
        // Hidden internal faces are not drawn: (0,0) level 0 right face touches (1,0).
        #expect(!faces.contains(CubeIso.FaceRef(x: 0, y: 0, z: 0, face: .right)))
        #expect(faces.contains(CubeIso.FaceRef(x: 0, y: 0, z: 1, face: .right)))
    }

    // MARK: Model

    private func model(count: Int) -> CubeCountModel {
        var heights = Array(repeating: 0, count: 16)
        var remaining = count
        var i = 0
        while remaining > 0 { let add = min(4, remaining); heights[i] = add; remaining -= add; i += 1 }
        return CubeCountModel(puzzle: CubeCountPuzzle(size: 4, heights: heights, style: .blocks))
    }

    @Test func typingTheRightDigitsWins() {
        var m = model(count: 23)
        m.press(.digit(2))
        #expect(m.outcome == .playing)  // a right first digit waits for the next
        m.press(.digit(3))
        #expect(m.outcome == .won)
    }

    @Test func aWrongFirstDigitLosesStraightAway() {
        var m = model(count: 23)
        m.press(.digit(3))
        #expect(m.outcome == .lost)
        m.press(.digit(2))
        #expect(m.entry == [.digit(3)])  // locked after the result
    }

    @Test func aWrongSecondDigitLoses() {
        var m = model(count: 23)
        m.press(.digit(2))
        m.press(.digit(4))
        #expect(m.outcome == .lost)
    }

    @Test func singleDigitCountsWinOnOneKey() {
        var m = model(count: 9)
        m.press(.symbol(.circle))
        #expect(m.entry.isEmpty)
        m.press(.digit(9))
        #expect(m.outcome == .won)
    }

    @Test func digitAnswerVerdicts() {
        #expect(DigitAnswer.check([.digit(1)], against: 12) == .partial)
        #expect(DigitAnswer.check([.digit(1), .digit(2)], against: 12) == .correct)
        #expect(DigitAnswer.check([.digit(2)], against: 12) == .wrong)
        #expect(DigitAnswer.check([.digit(0)], against: 12) == .wrong)
        #expect(DigitAnswer.check([.digit(1)], against: 1) == .correct)
        #expect(DigitAnswer.check([.digit(1), .digit(0)], against: 1) == .wrong)
        #expect(DigitAnswer.check([], against: 7) == .partial)
    }
}
