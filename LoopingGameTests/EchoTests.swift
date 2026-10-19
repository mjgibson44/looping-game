import CoreGraphics
import Testing
@testable import LoopingGame

struct EchoTests {
    nonisolated static let difficulties: [Double] = [0.2, 0.36, 0.52, 0.68, 0.84, 1.0]

    private func puzzle(seed: UInt64, difficulty: Double) -> EchoPuzzle {
        var rng = SeededRNG(seed: seed)
        return EchoGenerator.make(difficulty: difficulty, rng: &rng)
    }

    private func makeModel(seed: UInt64 = 3, difficulty: Double = 0.2) -> EchoModel {
        EchoModel(puzzle: puzzle(seed: seed, difficulty: difficulty))
    }

    /// Steps the game clock at the game loop's 120 Hz until `time`.
    private func advance(_ model: inout EchoModel, to time: Double) {
        while model.time < time, model.outcome == .playing {
            model.step(dt: 1.0 / 120)
        }
    }

    private func watched(seed: UInt64 = 3, difficulty: Double = 0.2) -> EchoModel {
        var model = makeModel(seed: seed, difficulty: difficulty)
        while model.phase == .watching { model.step(dt: 1.0 / 120) }
        return model
    }

    // MARK: - Generator

    @Test func generatorIsDeterministic() {
        #expect(puzzle(seed: 7, difficulty: 1) == puzzle(seed: 7, difficulty: 1))
        let sequences = Set((0..<50 as Range<UInt64>).map { puzzle(seed: $0, difficulty: 1).sequence })
        #expect(sequences.count > 40, "different seeds give different sequences")
    }

    @Test func tierTableGetsSteadilyHarder() {
        let rows = Tier.allCases.map { EchoGenerator.settings(for: $0) }
        #expect(rows.map(\.length) == [5, 6, 6, 7, 7, 8])
        #expect(rows.map(\.stepDuration) == [0.40, 0.38, 0.35, 0.33, 0.31, 0.29])
        for (easier, harder) in zip(rows, rows.dropFirst()) {
            #expect(harder.length >= easier.length)
            #expect(harder.stepDuration < easier.stepDuration)
        }
    }

    @Test(arguments: difficulties)
    func generatorInvariants(difficulty: Double) {
        let settings = EchoGenerator.settings(difficulty: difficulty)
        for seed in UInt64(0)..<600 {
            let p = puzzle(seed: seed, difficulty: difficulty)
            #expect(p.sequence.count == settings.length)
            #expect(p.stepDuration == settings.stepDuration)
            #expect(p.sequence.allSatisfy { (0..<EchoPuzzle.padCount).contains($0) })
            for i in p.sequence.indices.dropFirst(2) {
                #expect(!(p.sequence[i] == p.sequence[i - 1] && p.sequence[i] == p.sequence[i - 2]), "never three in a row")
            }
        }
    }

    @Test func usesEveryPadAcrossSeeds() {
        var seen = Set<Int>()
        for seed in UInt64(0)..<100 {
            seen.formUnion(puzzle(seed: seed, difficulty: 0.2).sequence)
        }
        #expect(seen == Set(0..<4))
    }

    @Test func padsHaveDistinctNotesAndColours() {
        #expect(EchoPuzzle.padNotes.count == EchoPuzzle.padCount)
        #expect(Set(EchoPuzzle.padNotes).count == EchoPuzzle.padCount)
        #expect(EchoPuzzle.padNotes.allSatisfy { $0 < Sound.noteCount })
        #expect(EchoPalette.colors.count == EchoPuzzle.padCount)
    }

    /// The reward covers the playback, a second to start, ~0.6s per tap and the win pause, at every tier.
    @Test(arguments: difficulties)
    func rewardCoversTheLongestWin(difficulty: Double) {
        let p = puzzle(seed: 1, difficulty: difficulty)
        let winTime = p.playbackDuration + 1.0 + 0.6 * Double(p.sequence.count) + EchoModel.winHold
        #expect(winTime < EchoGame.descriptor.reward - 1, "a clear margin under the reward")
    }

    // MARK: - Playback

    @Test func playbackLightsEachPadInTurnThenSwitchesToRepeat() {
        var model = makeModel(difficulty: 1)
        let p = model.puzzle
        #expect(model.phase == .watching)

        advance(&model, to: EchoPuzzle.leadIn / 2)
        #expect(model.litPad == nil, "nothing plays during the lead-in")
        #expect(model.stepsStarted == 0)

        let gap = p.stepDuration - p.litDuration
        for (index, pad) in p.sequence.enumerated() {
            advance(&model, to: p.onset(ofStep: index) + p.litDuration / 2)
            #expect(model.phase == .watching)
            #expect(model.litPad == pad)
            #expect(model.stepsStarted == index + 1)

            advance(&model, to: p.onset(ofStep: index) + p.litDuration + gap / 2)
            #expect(model.litPad == nil, "a dark gap between steps")
        }

        advance(&model, to: p.playbackDuration - 0.02)
        #expect(model.phase == .watching)
        advance(&model, to: p.playbackDuration + 0.02)
        #expect(model.phase == .repeating)
        #expect(model.stepsStarted == p.sequence.count)
        #expect(model.litPad == nil)
    }

    @Test func oneLongStepStartsEveryStep() {
        var model = makeModel()
        model.step(dt: 10)
        #expect(model.phase == .repeating)
        #expect(model.stepsStarted == model.puzzle.sequence.count)
    }

    // MARK: - Input

    @Test func tapsAreIgnoredWhileWatching() {
        var model = makeModel()
        let first = model.puzzle.sequence[0]
        advance(&model, to: model.puzzle.onset(ofStep: 0) + 0.05)
        let accepted = model.press(first)
        #expect(!accepted)
        #expect(model.entered.isEmpty)
        #expect(model.outcome == .playing)
    }

    @Test(arguments: difficulties)
    func repeatingTheSequenceWins(difficulty: Double) {
        var model = watched(seed: 5, difficulty: difficulty)
        for (index, pad) in model.puzzle.sequence.enumerated() {
            #expect(model.outcome == .playing)
            let accepted = model.press(pad)
            #expect(accepted)
            #expect(model.entered.count == index + 1)
            #expect(model.litPad == pad, "a tapped pad lights")
        }
        #expect(model.outcome == .won)
        let afterWin = model.press(0)
        #expect(!afterWin)
    }

    @Test func wrongPadLosesAtOnceAndShowsTheExpectedPad() {
        var model = watched(difficulty: 1)
        let sequence = model.puzzle.sequence
        model.press(sequence[0])
        #expect(model.outcome == .playing)
        #expect(model.expectedPad == nil)

        let wrong = (sequence[1] + 1) % EchoPuzzle.padCount
        model.press(wrong)
        #expect(model.outcome == .lost)
        #expect(model.wrongPad == wrong)
        #expect(model.expectedPad == sequence[1])
        #expect(model.entered == [sequence[0]])
        let afterLoss = model.press(sequence[1])
        #expect(!afterLoss)
    }

    @Test func tappedPadLightsBrieflyOnTheGameClock() {
        var model = watched()
        let pad = model.puzzle.sequence[0]
        model.press(pad)
        let pressedAt = model.time
        advance(&model, to: pressedAt + EchoModel.pressFlash / 2)
        #expect(model.litPad == pad)
        advance(&model, to: pressedAt + EchoModel.pressFlash + 0.05)
        #expect(model.litPad == nil)
    }

    @Test func outOfRangePadsAreIgnored() {
        var model = watched()
        let low = model.press(-1)
        let high = model.press(EchoPuzzle.padCount)
        #expect(!low && !high)
        #expect(model.outcome == .playing)
    }

    // MARK: - Layout

    @Test func touchesMapToTheQuadrant() {
        #expect(EchoLayout.pad(at: CGPoint(x: 10, y: 10), side: 300) == 0)
        #expect(EchoLayout.pad(at: CGPoint(x: 290, y: 10), side: 300) == 1)
        #expect(EchoLayout.pad(at: CGPoint(x: 10, y: 290), side: 300) == 2)
        #expect(EchoLayout.pad(at: CGPoint(x: 290, y: 290), side: 300) == 3)
        #expect(EchoLayout.pad(at: CGPoint(x: 149, y: 151), side: 300) == 2, "a gap touch goes to the nearer pad")
    }
}
