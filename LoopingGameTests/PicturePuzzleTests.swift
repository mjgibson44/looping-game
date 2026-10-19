import CoreGraphics
import Testing
@testable import LoopingGame

struct PicturePuzzleTests {
    nonisolated static let tiers = Tier.allCases

    private func board(seed: UInt64, tier: Tier) -> PicturePuzzleBoard {
        var rng = SeededRNG(seed: seed)
        return PicturePuzzleGenerator.make(difficulty: tier.difficulty, rng: &rng)
    }

    /// Plays the shortest solution: each swap puts the piece belonging at the first wrong position there.
    private func solve(_ model: inout PicturePuzzleModel) {
        while model.outcome == .playing, let wrong = model.pieces.indices.first(where: { !model.isInPlace($0) }) {
            model.tap(wrong)
            model.tap(model.position(of: wrong))
        }
    }

    // MARK: - Generator

    @Test func minSwapsCountsCycles() {
        #expect(PicturePuzzleGenerator.minSwaps([0, 1, 2, 3]) == 0)
        #expect(PicturePuzzleGenerator.minSwaps([1, 0, 2, 3]) == 1)
        #expect(PicturePuzzleGenerator.minSwaps([1, 2, 0, 3]) == 2)
        #expect(PicturePuzzleGenerator.minSwaps([1, 0, 3, 2]) == 2)
        #expect(PicturePuzzleGenerator.minSwaps([3, 0, 1, 2]) == 3)
        #expect(PicturePuzzleGenerator.minSwaps([1, 2, 3, 4, 5, 0]) == 5)
    }

    @Test func tierTableGetsHarder() {
        let rows = Tier.allCases.map { PicturePuzzleGenerator.settings(for: $0) }
        #expect(rows.map { $0.columns * $0.rows } == [6, 9, 9, 12, 16, 16])
        #expect(rows.map(\.swaps) == [2...3, 3...4, 4...5, 5...6, 5...6, 6...7])
        #expect(rows.map(\.showsReference) == [true, true, false, false, false, false])
        for row in rows {
            #expect(row.swaps.upperBound <= row.columns * row.rows - 1, "a shuffle can need at most n - 1 swaps")
        }
    }

    @Test func rewardBeatsTheSlowestExpectedWin() {
        for tier in Tier.allCases {
            let time = PicturePuzzleGenerator.expectedWinTime(PicturePuzzleGenerator.settings(for: tier))
            #expect(time < PicturePuzzleGame.descriptor.reward, "tier \(tier.rawValue) takes \(time)s")
        }
    }

    @Test func generatorIsDeterministic() {
        #expect(board(seed: 9, tier: .six) == board(seed: 9, tier: .six))
        let shuffles = Set((0..<60 as Range<UInt64>).map { board(seed: $0, tier: .six).start })
        #expect(shuffles.count > 50)
        let scenes = Set((0..<60 as Range<UInt64>).map { board(seed: $0, tier: .one).sceneIndex })
        #expect(scenes.count == PictureCatalog.scenes.count, "every picture comes up")
    }

    @Test(arguments: tiers)
    func shufflesAreNeverSolvedAndNeedTheTiersSwaps(tier: Tier) {
        let settings = PicturePuzzleGenerator.settings(for: tier)
        for seed in UInt64(0)..<400 {
            let b = board(seed: seed, tier: tier)
            #expect(b.columns == settings.columns && b.rows == settings.rows)
            #expect(b.showsReference == settings.showsReference)
            #expect(b.start.sorted() == Array(0..<b.tileCount), "a permutation of the pieces")
            #expect(b.start != Array(0..<b.tileCount), "never starts solved")
            #expect(b.minSwaps == PicturePuzzleGenerator.minSwaps(b.start))
            #expect(settings.swaps.contains(b.minSwaps), "seed \(seed): \(b.minSwaps) swaps")
        }
    }

    // MARK: - Pictures

    /// Every tile of every picture, at every grid size used, looks clearly different from every other
    /// tile, so there is only one right answer.
    @Test func everyTileIsDistinct() {
        let grids = Set(Tier.allCases.map { tier in
            let s = PicturePuzzleGenerator.settings(for: tier)
            return [s.columns, s.rows]
        })
        for scene in PictureCatalog.scenes {
            for grid in grids {
                let (columns, rows) = (grid[0], grid[1])
                let signatures = (0..<(columns * rows)).map {
                    PictureTiles.signature(of: scene, tile: $0, columns: columns, rows: rows)
                }
                for a in signatures.indices {
                    for b in signatures.indices where b > a {
                        let difference = PictureTiles.difference(signatures[a], signatures[b])
                        #expect(difference >= 16, "\(scene.name) \(columns)x\(rows): tiles \(a) and \(b) differ in only \(difference) samples")
                    }
                }
            }
        }
    }

    @Test func shapesHitTest() {
        #expect(PictureShape.circle(x: 0.5, y: 0.5, radius: 0.1).contains(CGPoint(x: 0.55, y: 0.5)))
        #expect(!PictureShape.circle(x: 0.5, y: 0.5, radius: 0.1).contains(CGPoint(x: 0.65, y: 0.5)))
        let triangle = PictureShape.polygon([CGPoint(x: 0, y: 0), CGPoint(x: 1, y: 0), CGPoint(x: 0, y: 1)])
        #expect(triangle.contains(CGPoint(x: 0.2, y: 0.2)))
        #expect(!triangle.contains(CGPoint(x: 0.8, y: 0.8)))
        let rounded = PictureShape.rect(x: 0, y: 0, width: 1, height: 1, corner: 0.2)
        #expect(rounded.contains(CGPoint(x: 0.5, y: 0.02)))
        #expect(!rounded.contains(CGPoint(x: 0.01, y: 0.01)), "outside the rounded corner")
        let line = PictureShape.line(from: CGPoint(x: 0, y: 0.5), to: CGPoint(x: 1, y: 0.5), width: 0.1)
        #expect(line.contains(CGPoint(x: 0.5, y: 0.54)))
        #expect(!line.contains(CGPoint(x: 0.5, y: 0.6)))
    }

    // MARK: - Model

    @Test func selectDeselectAndSwap() {
        var model = PicturePuzzleModel(board: board(seed: 4, tier: .one))
        let start = model.pieces
        #expect(model.tap(0) == .selected)
        #expect(model.selected == 0)
        #expect(model.tap(0) == .deselected)
        #expect(model.selected == nil)
        #expect(model.pieces == start && model.swaps == 0)
        #expect(model.tap(1) == .selected)
        #expect(model.tap(3) == .swapped)
        #expect(model.selected == nil)
        #expect(model.swaps == 1)
        #expect(model.pieces[1] == start[3] && model.pieces[3] == start[1])
        #expect(model.tap(99) == .ignored)
    }

    @Test(arguments: tiers)
    func shortestSolutionWinsWithTheBonus(tier: Tier) {
        for seed in UInt64(0)..<60 {
            var model = PicturePuzzleModel(board: board(seed: seed, tier: tier))
            solve(&model)
            #expect(model.outcome == .won)
            #expect(model.swaps == model.board.minSwaps)
            #expect(model.earnedBonus)
            #expect(model.tap(0) == .ignored, "no input after the win")
        }
    }

    @Test func aWastedSwapLosesTheBonusButStillWins() {
        var model = PicturePuzzleModel(board: board(seed: 11, tier: .three))
        #expect(model.bonusAvailable)
        // Swap two tiles and swap them straight back: two swaps for nothing (tier 3 needs at least 4).
        model.tap(0)
        model.tap(1)
        model.tap(0)
        model.tap(1)
        #expect(model.swaps == 2)
        #expect(!model.bonusAvailable)
        solve(&model)
        #expect(model.outcome == .won)
        #expect(!model.earnedBonus)
    }

    @Test func eachUsefulSwapLowersTheSwapsNeeded() {
        var model = PicturePuzzleModel(board: board(seed: 5, tier: .six))
        var needed = model.swapsNeeded
        while model.outcome == .playing, let wrong = model.pieces.indices.first(where: { !model.isInPlace($0) }) {
            model.tap(wrong)
            model.tap(model.position(of: wrong))
            #expect(model.isInPlace(wrong))
            #expect(model.swapsNeeded == needed - 1)
            #expect(model.bonusAvailable)
            needed -= 1
        }
        #expect(needed == 0)
    }
}
