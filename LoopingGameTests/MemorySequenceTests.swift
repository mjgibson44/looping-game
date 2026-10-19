import Testing
@testable import LoopingGame

struct MemorySequenceTests {
    static let difficulties: [Double] = Tier.allCases.map(\.difficulty)

    private func isSymbol(_ token: PadToken) -> Bool {
        if case .symbol = token { return true }
        return false
    }

    @Test func generatorInvariantsHoldOverManySeeds() {
        for difficulty in Self.difficulties {
            let params = MemorySequenceGenerator.parameters(difficulty: difficulty)
            for seed in 0..<200 as Range<UInt64> {
                var rng = SeededRNG(seed: seed)
                let puzzle = MemorySequenceGenerator.generate(difficulty: difficulty, rng: &rng)
                let tokens = puzzle.tokens
                #expect(tokens.count == params.length)
                #expect(puzzle.length == params.length)
                #expect(tokens.count <= MemorySequenceGenerator.maxLength)
                #expect(tokens.allSatisfy { MemorySequenceGenerator.alphabet.contains($0) })
                // The one shape is used only as single separators between digit groups of 1...4.
                let symbols = tokens.filter(isSymbol)
                #expect(symbols.count >= 1)
                #expect(Set(symbols) == [.symbol(MemorySequenceGenerator.separator)])
                #expect(!isSymbol(tokens.first!) && !isSymbol(tokens.last!))
                var run = 0
                for token in tokens {
                    if isSymbol(token) {
                        #expect(run >= 1)
                        run = 0
                    } else {
                        run += 1
                        #expect(run <= MemorySequenceGenerator.maxGroup)
                    }
                }
                for i in 2..<tokens.count {
                    #expect(!(tokens[i] == tokens[i - 1] && tokens[i] == tokens[i - 2]))
                }
                #expect(puzzle.studyDuration > 0)
            }
        }
    }

    @Test func tierTableMatchesSpec() {
        let tiers = Tier.allCases.map { MemorySequenceGenerator.parameters(difficulty: $0.difficulty) }
        #expect(tiers.map(\.length) == [7, 8, 9, 10, 11, 12])
        #expect(tiers.map(\.studyDuration) == [5.5, 5.5, 5.0, 5.0, 5.0, 4.5])
        // Steadily harder: never shorter, never more time to study.
        for (lower, upper) in zip(tiers, tiers.dropFirst()) {
            #expect(upper.length >= lower.length)
            #expect(upper.studyDuration <= lower.studyDuration)
        }
    }

    @Test func aWinFitsInsideTheReward() {
        // The whole study time, then a steady 0.4s per token, must beat the reward at every tier.
        let reward = MemorySequenceGame.descriptor.reward
        for tier in Tier.allCases {
            let params = MemorySequenceGenerator.parameters(difficulty: tier.difficulty)
            #expect(params.studyDuration + Double(params.length) * 0.4 < reward, "tier \(tier.rawValue)")
        }
    }

    @Test func groupCountsAlwaysFitTheLength() {
        for length in 6...MemorySequenceGenerator.maxLength {
            for groups in MemorySequenceGenerator.groupCounts(length: length) {
                let digits = length - (groups - 1)
                #expect(groups - 1 >= 1)
                #expect(digits >= groups && digits <= groups * MemorySequenceGenerator.maxGroup)
            }
        }
    }

    @Test func usesEveryTokenAcrossSeeds() {
        var seen = Set<PadToken>()
        for seed in 0..<300 as Range<UInt64> {
            var rng = SeededRNG(seed: seed)
            seen.formUnion(MemorySequenceGenerator.generate(difficulty: 0.35, rng: &rng).tokens)
        }
        #expect(seen.count == 11)
    }

    private func makeModel(seed: UInt64 = 3) -> MemorySequenceModel {
        var rng = SeededRNG(seed: seed)
        return MemorySequenceModel(puzzle: MemorySequenceGenerator.generate(difficulty: 0.35, rng: &rng))
    }

    private func runShowPhase(_ model: inout MemorySequenceModel) {
        while model.phase == .showing { model.step(dt: 1.0 / 120) }
    }

    @Test func sequenceIsShownForTheStudyDurationThenHidden() {
        var model = makeModel()
        #expect(model.studyRemainingFraction == 1)
        model.step(dt: model.puzzle.studyDuration / 2)
        #expect(model.phase == .showing)
        #expect(abs(model.studyRemainingFraction - 0.5) < 0.01)
        runShowPhase(&model)
        #expect(model.phase == .input)
        #expect(model.studyRemainingFraction == 0)
        #expect(abs(model.elapsed - model.puzzle.studyDuration) < 0.02)
    }

    @Test func startingEarlySkipsTheRestOfTheStudyTime() {
        var model = makeModel()
        model.step(dt: 1)
        model.startEarly()
        #expect(model.phase == .input)
        #expect(model.studyRemainingFraction == 0)
        model.enter(model.puzzle.tokens[0])
        #expect(model.entry == [model.puzzle.tokens[0]])
    }

    @Test func inputIsIgnoredWhileShowing() {
        var model = makeModel()
        model.enter(.digit(1))
        #expect(model.entry.isEmpty)
    }

    @Test func correctEntryWinsImmediately() {
        var model = makeModel()
        runShowPhase(&model)
        for token in model.puzzle.tokens.dropLast() {
            model.enter(token)
            #expect(model.outcome == .playing)
        }
        model.enter(model.puzzle.tokens.last!)
        #expect(model.outcome == .won)
    }

    @Test func wrongFullEntryLoses() {
        var model = makeModel()
        runShowPhase(&model)
        var tokens = model.puzzle.tokens
        tokens[4] = tokens[4] == .digit(0) ? .digit(1) : .digit(0)
        for token in tokens { model.enter(token) }
        #expect(model.outcome == .lost)
        model.enter(.digit(5))
        #expect(model.entry.count == model.puzzle.length)
    }

    @Test func deleteFixesAMistake() {
        var model = makeModel()
        runShowPhase(&model)
        let target = model.puzzle.tokens
        model.enter(target[0])
        model.enter(target[1] == .digit(0) ? .digit(1) : .digit(0))
        model.delete()
        #expect(model.entry == [target[0]])
        for token in target.dropFirst() { model.enter(token) }
        #expect(model.outcome == .won)
    }
}
