import Foundation
import Testing
@testable import LoopingGame

struct NumberOrderTests {
    nonisolated static let difficulties: [Double] = [0.2, 0.36, 0.52, 0.68, 0.84, 1]  // one per tier

    private func puzzle(seed: UInt64, difficulty: Double) -> NumberOrderPuzzle {
        var rng = SeededRNG(seed: seed)
        return NumberOrderGenerator.make(difficulty: difficulty, rng: &rng)
    }

    // MARK: - Values

    @Test func valuesFormatAndCompareExactly() {
        #expect(NumberOrderValue.integer(-7).text == "−7")
        #expect(NumberOrderValue.integer(12).text == "12")
        #expect(NumberOrderValue.tenths(5).text == "0.5")
        #expect(NumberOrderValue.tenths(-23).text == "−2.3")
        let half = NumberOrderValue.fraction(-4, 8)
        #expect(half.numerator == -1 && half.denominator == 2)
        #expect(half.text == "−1/2")
        #expect(NumberOrderValue.fraction(3, 4).value == 0.75)
    }

    // MARK: - Generator

    @Test func generatorIsDeterministic() {
        #expect(puzzle(seed: 9, difficulty: 0.75) == puzzle(seed: 9, difficulty: 0.75))
        #expect(puzzle(seed: 9, difficulty: 0.75) != puzzle(seed: 10, difficulty: 0.75))
    }

    @Test func tierTableMatchesSpec() {
        let rows = Tier.allCases.map { NumberOrderGenerator.settings(for: $0) }
        #expect(rows.map(\.count) == [5, 6, 6, 7, 7, 8])
        #expect(rows.map(\.minNegatives) == [0, 2, 2, 2, 3, 3])
        #expect(rows.map(\.fractions) == [0, 0, 2, 2, 3, 3])
        #expect(rows.map(\.decimals) == [0, 0, 0, 2, 2, 3])
        #expect(rows.map(\.speed) == [0.1, 0.13, 0.15, 0.18, 0.2, 0.22])
        #expect(rows.map(\.minGap) == rows.map(\.minGap).sorted(by: >), "values get closer together")
    }

    @Test(arguments: difficulties)
    func generatorInvariants(difficulty: Double) {
        let settings = NumberOrderGenerator.settings(difficulty: difficulty)
        var sawAscending = false, sawDescending = false
        for seed in UInt64(0)..<500 {
            let p = puzzle(seed: seed, difficulty: difficulty)
            #expect(p.count == settings.count)
            let values = p.items.map(\.value)
            #expect(values.filter(\.isNegative).count >= settings.minNegatives, "seed \(seed)")
            #expect(values.filter { $0.style == .fraction }.count == settings.fractions)
            #expect(values.filter { $0.style == .decimal }.count == settings.decimals)
            // No near-ties.
            for i in values.indices {
                for j in values.indices where j > i {
                    #expect(abs(values[i].value - values[j].value) >= settings.minGap - 1e-9, "seed \(seed)")
                }
            }
            for value in values where value.style == .fraction {
                #expect(value.denominator > 1, "fractions are never whole numbers")
                #expect(abs(value.value) < 2)
            }
            for value in values where value.style == .integer {
                #expect(settings.integers.contains(value.numerator))
            }
            // Shapes start inside the field.
            let r = NumberOrderPuzzle.radius
            for item in p.items {
                #expect(item.x >= r - 1e-9 && item.x <= NumberOrderPuzzle.width - r + 1e-9)
                #expect(item.y >= r - 1e-9 && item.y <= NumberOrderPuzzle.height - r + 1e-9)
            }
            // The order really is sorted in the asked direction.
            let ordered = p.order.map { p.items[$0].value.value }
            #expect(ordered == (p.ascending ? ordered.sorted() : ordered.sorted(by: >)))
            if p.ascending { sawAscending = true } else { sawDescending = true }
        }
        #expect(sawAscending && sawDescending)
    }

    @Test func higherTiersUseFractionsAndDecimals() {
        let top = puzzle(seed: 1, difficulty: Tier.six.difficulty)
        #expect(top.items.contains { $0.value.style == .fraction })
        #expect(top.items.contains { $0.value.style == .decimal })
        let bottom = puzzle(seed: 1, difficulty: Tier.one.difficulty)
        #expect(bottom.items.allSatisfy { $0.value.style == .integer && !$0.value.isNegative })
    }

    // MARK: - Model

    @Test func tappingInOrderWins() {
        for difficulty in Self.difficulties {
            var model = NumberOrderModel(puzzle: puzzle(seed: 4, difficulty: difficulty))
            for _ in 0..<120 { model.step(dt: 1.0 / 120) }
            for id in model.order {
                #expect(model.outcome == .playing)
                // Tap where the shape is right now, like a player would.
                let item = model.items[id]
                model.tap(atX: item.x, y: item.y)
                model.step(dt: 1.0 / 120)
            }
            #expect(model.outcome == .won)
            #expect(model.tapped == model.order)
        }
    }

    @Test func wrongTapLoses() {
        var model = NumberOrderModel(puzzle: puzzle(seed: 4, difficulty: 0.35))
        model.tap(item: model.order[1])
        #expect(model.outcome == .lost)
        #expect(model.wrongItem == model.order[1])
        model.tap(item: model.order[0])
        #expect(model.tapped.isEmpty)
    }

    @Test func tappingEmptySpaceIsIgnored() {
        let item = NumberOrderPuzzle.Item(value: .integer(1), x: 0.2, y: 0.2, vx: 0, vy: 0, shape: 0, color: 0)
        var model = NumberOrderModel(puzzle: NumberOrderPuzzle(items: [item], ascending: true))
        model.tap(atX: 0.8, y: 1.0)
        #expect(model.outcome == .playing)
        model.tap(atX: 0.2 + NumberOrderPuzzle.radius, y: 0.2)
        #expect(model.outcome == .won)
    }

    @Test func shapesStayInsideAndKeepTheirEnergy() {
        var model = NumberOrderModel(puzzle: puzzle(seed: 11, difficulty: 1))
        let r = NumberOrderPuzzle.radius
        func energy() -> Double { model.items.map { $0.vx * $0.vx + $0.vy * $0.vy }.reduce(0, +) }
        let startEnergy = energy()
        for _ in 0..<(120 * 20) {
            model.step(dt: 1.0 / 120)
            for item in model.items {
                #expect(item.x >= r - 1e-6 && item.x <= NumberOrderPuzzle.width - r + 1e-6)
                #expect(item.y >= r - 1e-6 && item.y <= NumberOrderPuzzle.height - r + 1e-6)
            }
        }
        // Wall and equal-mass bounces are elastic: nothing grinds to a halt or runs away.
        #expect(abs(energy() - startEnergy) < 1e-9 * max(1, startEnergy))
    }

    @Test func headOnShapesBounceApart() {
        let a = NumberOrderPuzzle.Item(value: .integer(1), x: 0.3, y: 0.6, vx: 0.2, vy: 0, shape: 0, color: 0)
        let b = NumberOrderPuzzle.Item(value: .integer(2), x: 0.7, y: 0.6, vx: -0.2, vy: 0, shape: 0, color: 1)
        var model = NumberOrderModel(puzzle: NumberOrderPuzzle(items: [a, b], ascending: true))
        for _ in 0..<120 { model.step(dt: 1.0 / 120) }
        #expect(model.items[0].vx < 0)
        #expect(model.items[1].vx > 0)
        #expect(model.items[1].x - model.items[0].x >= 2 * NumberOrderPuzzle.radius - 1e-6)
    }
}
