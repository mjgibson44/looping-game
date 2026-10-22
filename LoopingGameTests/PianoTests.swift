import Testing
@testable import LoopingGame

struct PianoTests {
    nonisolated static let difficulties: [Double] = [0.2, 0.36, 0.52, 0.68, 0.84, 1]  // one per tier

    private func puzzle(seed: UInt64, difficulty: Double) -> PianoPuzzle {
        var rng = SeededRNG(seed: seed)
        return PianoGenerator.make(difficulty: difficulty, rng: &rng)
    }

    private func makeModel(seed: UInt64 = 3, difficulty: Double = 0.35) -> PianoModel {
        PianoModel(puzzle: puzzle(seed: seed, difficulty: difficulty))
    }

    /// Steps the game clock at the game loop's 120 Hz until `time`.
    private func advance(_ model: inout PianoModel, to time: Double) {
        while model.time < time, model.outcome == .playing {
            model.step(dt: 1.0 / 120)
        }
    }

    private func listened(seed: UInt64 = 3, difficulty: Double = 0.35) -> PianoModel {
        var model = makeModel(seed: seed, difficulty: difficulty)
        while model.phase == .listening { model.step(dt: 1.0 / 120) }
        return model
    }

    // MARK: - Generator

    @Test func generatorIsDeterministic() {
        #expect(puzzle(seed: 7, difficulty: 1) == puzzle(seed: 7, difficulty: 1))
        let tunes = Set((0..<50 as Range<UInt64>).map { puzzle(seed: $0, difficulty: 1).notes })
        #expect(tunes.count > 40, "different seeds give different tunes")
    }

    @Test func tierTableMatchesSpec() {
        let rows = Tier.allCases.map { PianoGenerator.settings(for: $0) }
        #expect(rows.map(\.keys) == [5, 6, 7, 7, 7, 7])
        #expect(rows.map(\.notes) == [5, 5, 6, 7, 8, 9])
        #expect(rows.map(\.noteDuration) == [0.55, 0.5, 0.45, 0.4, 0.37, 0.34])
        for row in rows {
            #expect(row.keys <= Sound.noteCount)
            #expect(row.keys <= PianoGenerator.maxKeys)
        }
    }

    @Test(arguments: difficulties)
    func generatorInvariants(difficulty: Double) {
        let settings = PianoGenerator.settings(difficulty: difficulty)
        for seed in UInt64(0)..<600 {
            let p = puzzle(seed: seed, difficulty: difficulty)
            #expect(p.keyCount == settings.keys)
            #expect(p.notes.count == settings.notes)
            #expect(p.noteDuration == settings.noteDuration)
            #expect(p.notes.allSatisfy { (0..<p.keyCount).contains($0) })
            for i in 2..<p.notes.count {
                #expect(!(p.notes[i] == p.notes[i - 1] && p.notes[i] == p.notes[i - 2]), "never three in a row")
            }
            #expect(p.playbackDuration > 2 && p.playbackDuration < 4)
        }
    }

    @Test func usesEveryKeyAcrossSeeds() {
        var seen = Set<Int>()
        for seed in UInt64(0)..<300 {
            seen.formUnion(puzzle(seed: seed, difficulty: 1).notes)
        }
        #expect(seen == Set(0..<PianoGenerator.maxKeys))
    }

    @Test func listeningFitsInsideTheReward() {
        // The tune plays itself, so the time a win takes beyond the player's own taps is fixed.
        for tier in Tier.allCases {
            for seed in UInt64(0)..<50 {
                let p = puzzle(seed: seed, difficulty: tier.difficulty)
                #expect(p.playbackDuration <= PianoGame.descriptor.reward - 3, "tier \(tier.rawValue)")
            }
        }
    }

    // MARK: - Playback

    @Test func playbackLightsEachNoteInTurnThenSwitchesToInput() {
        var model = makeModel()
        let p = model.puzzle
        #expect(model.phase == .listening)

        advance(&model, to: PianoPuzzle.leadIn / 2)
        #expect(model.litKey == nil, "nothing plays during the lead-in")
        #expect(model.notesStarted == 0)

        let gap = p.noteDuration - p.litDuration
        for (index, note) in p.notes.enumerated() {
            advance(&model, to: p.onset(ofNote: index) + p.litDuration / 2)
            #expect(model.phase == .listening)
            #expect(model.litKey == note)
            #expect(model.notesStarted == index + 1)
            #expect(abs((model.flash?.progress ?? -1) - 0.5) < 0.05)

            advance(&model, to: p.onset(ofNote: index) + p.litDuration + gap / 2)
            #expect(model.litKey == nil, "a dark gap between notes")
        }

        advance(&model, to: p.playbackDuration - 0.02)
        #expect(model.phase == .listening)
        advance(&model, to: p.playbackDuration + 0.02)
        #expect(model.phase == .input)
        #expect(model.notesStarted == p.notes.count)
        #expect(model.litKey == nil)
    }

    @Test func litNoteMatchesTheSchedule() {
        let p = puzzle(seed: 11, difficulty: 1)
        #expect(p.litNote(at: 0) == nil)
        #expect(p.litNote(at: PianoPuzzle.leadIn + 0.01) == 0)
        #expect(p.litNote(at: p.onset(ofNote: 2) + 0.01) == 2)
        #expect(p.litNote(at: p.onset(ofNote: 2) + p.litDuration + 0.01) == nil)
        #expect(p.litNote(at: p.playbackDuration + 0.01) == nil)
    }

    @Test func oneLongStepStartsEveryNote() {
        var model = makeModel()
        model.step(dt: 10)
        #expect(model.phase == .input)
        #expect(model.notesStarted == model.puzzle.notes.count)
    }

    // MARK: - Input

    @Test func inputIsIgnoredDuringPlayback() {
        var model = makeModel()
        let first = model.puzzle.notes[0]
        var accepted = model.press(first)
        #expect(!accepted)
        let midFirstNote = model.puzzle.onset(ofNote: 0) + 0.05
        advance(&model, to: midFirstNote)
        accepted = model.press(first)
        #expect(!accepted)
        #expect(model.entered.isEmpty)
        #expect(model.outcome == .playing)
        #expect(model.wrongKey == nil)
    }

    @Test(arguments: difficulties)
    func playingTheTuneBackWins(difficulty: Double) {
        var model = listened(seed: 5, difficulty: difficulty)
        for (index, note) in model.puzzle.notes.enumerated() {
            #expect(model.outcome == .playing)
            let accepted = model.press(note)
            #expect(accepted)
            #expect(model.entered.count == index + 1)
        }
        #expect(model.outcome == .won)
        #expect(model.entered == model.puzzle.notes)
        let afterWin = model.press(0)
        #expect(!afterWin)
    }

    @Test func wrongKeyLosesAtOnceAndShowsTheExpectedKey() {
        var model = listened()
        let notes = model.puzzle.notes
        _ = model.press(notes[0])
        #expect(model.outcome == .playing)
        #expect(model.expectedKey == nil)

        let wrong = (notes[1] + 1) % model.puzzle.keyCount
        let accepted = model.press(wrong)
        #expect(accepted)
        #expect(model.outcome == .lost)
        #expect(model.wrongKey == wrong)
        #expect(model.expectedKey == notes[1])
        #expect(model.entered == [notes[0]])

        let afterLoss = model.press(notes[1])
        #expect(!afterLoss)
        #expect(model.entered == [notes[0]])
    }

    @Test func pressedKeyLightsBrieflyOnTheGameClock() {
        var model = listened()
        let note = model.puzzle.notes[0]
        _ = model.press(note)
        #expect(model.litKey == note)
        let pressedAt = model.time
        advance(&model, to: pressedAt + PianoModel.pressFlash / 2)
        #expect(model.litKey == note)
        advance(&model, to: pressedAt + PianoModel.pressFlash + 0.05)
        #expect(model.litKey == nil)
    }

    @Test func outOfRangeKeysAreIgnored() {
        var model = listened()
        let low = model.press(-1)
        let high = model.press(model.puzzle.keyCount)
        #expect(!low && !high)
        #expect(model.outcome == .playing)
    }

    // MARK: - Layout

    private func key(_ x: Double) -> Int {
        PianoLayout.key(atX: x, width: 300, spacing: 10, count: 5)
    }

    @Test func touchesMapToTheKeyUnderTheFinger() {
        // 5 keys, 52pt wide with 10pt gaps: key 0 is 0...52, key 1 is 62...114, ..., key 4 is 248...300.
        #expect(key(0) == 0)
        #expect(key(56) == 0)
        #expect(key(58) == 1)
        #expect(key(150) == 2)
        #expect(key(299) == 4)
        #expect(key(-5) == 0)
        #expect(key(400) == 4)
    }

    @Test func blackKeysFollowThePianoPattern() {
        #expect((0..<10).filter { PianoLayout.hasBlackKey(after: $0) } == [0, 1, 3, 4, 5, 7, 8])
        #expect(PianoLayout.noteNames.count == Sound.noteCount)
    }
}
