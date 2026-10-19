import Testing
@testable import LoopingGame

struct UnscrambleTests {
    nonisolated static let difficulties: [Double] = [0.2, 0.36, 0.52, 0.68, 0.84, 1.0]

    private func puzzle(seed: UInt64, difficulty: Double) -> UnscramblePuzzle {
        var rng = SeededRNG(seed: seed)
        return UnscrambleGenerator.make(difficulty: difficulty, rng: &rng)
    }

    private func puzzle(word: String, seed: UInt64 = 1) -> UnscramblePuzzle {
        var rng = SeededRNG(seed: seed)
        return UnscrambleGenerator.make(word: word, rng: &rng)
    }

    /// Taps the scrambled tiles that spell `word`, in order.
    private func spell(_ word: String, in model: inout UnscrambleModel) {
        for letter in word {
            let tile = model.puzzle.letters.indices.first { model.puzzle.letters[$0] == letter && !model.isPlaced($0) }!
            model.tapTile(tile)
        }
    }

    // MARK: - Word list

    @Test func listIsClean() {
        let all = UnscrambleWords.all
        #expect(all.count >= 400)
        #expect(Set(all).count == all.count, "no duplicates")
        for word in all {
            #expect(UnscrambleWords.lengths.contains(word.count), "\(word) is 4-7 letters")
            #expect(word.allSatisfy { ("a"..."z").contains($0) }, "\(word) is lowercase a-z")
        }
        for length in UnscrambleWords.lengths {
            for band in [UnscrambleWords.Band.core, .extra] {
                let words = UnscrambleWords.words(length: length, band: band)
                #expect(words.count >= 40, "enough \(length)-letter \(band) words")
                #expect(words.allSatisfy { $0.count == length })
            }
        }
    }

    @Test func anagramsAreIndexedBySignature() {
        for word in UnscrambleWords.all {
            let anagrams = UnscrambleWords.anagrams(of: word)
            #expect(anagrams.contains(word))
            #expect(anagrams.allSatisfy { UnscrambleWords.signature($0) == UnscrambleWords.signature(word) })
        }
        #expect(UnscrambleWords.anagrams(of: "zzzz") == ["zzzz"])
    }

    // MARK: - Generator

    @Test func generatorIsDeterministic() {
        #expect(puzzle(seed: 7, difficulty: 1) == puzzle(seed: 7, difficulty: 1))
        let words = Set((0..<50 as Range<UInt64>).map { puzzle(seed: $0, difficulty: 0.2).word })
        #expect(words.count > 30, "different seeds give different words")
    }

    @Test func tierTableGetsSteadilyHarder() {
        let rows = Tier.allCases.map { UnscrambleGenerator.settings(for: $0) }
        #expect(rows.map(\.length) == [4, 5, 5, 6, 7, 7])
        for (easier, harder) in zip(rows, rows.dropFirst()) {
            // Longer words, or the same length with the less common words added.
            #expect(harder.length > easier.length || (harder.length == easier.length && harder.bands.count > easier.bands.count))
        }
        for row in rows {
            #expect(UnscrambleGenerator.pool(for: row).count >= 40)
        }
    }

    @Test(arguments: difficulties)
    func scrambleIsNeverSolved(difficulty: Double) {
        let settings = UnscrambleGenerator.settings(difficulty: difficulty)
        for seed in UInt64(0)..<400 {
            let p = puzzle(seed: seed, difficulty: difficulty)
            #expect(p.word.count == settings.length)
            #expect(UnscrambleGenerator.pool(for: settings).contains(p.word))
            #expect(UnscrambleWords.signature(p.scrambled) == UnscrambleWords.signature(p.word), "same letters")
            #expect(p.accepted.contains(p.word))
            #expect(!p.accepted.contains(p.scrambled), "\(p.scrambled) is not already \(p.word)")
            #expect(UnscrambleGenerator.isFairScramble(p.letters, accepted: p.accepted))
        }
    }

    @Test func everyWordScramblesFairly() {
        for word in UnscrambleWords.all {
            for seed in UInt64(0)..<4 {
                let p = puzzle(word: word, seed: seed)
                #expect(UnscrambleGenerator.isFairScramble(p.letters, accepted: p.accepted), "\(word) -> \(p.scrambled)")
                #expect(UnscrambleGenerator.commonPrefix(p.letters, Array(word)) <= 1)
                #expect(p.scrambled != word)
            }
        }
    }

    @Test func fairnessRejectsGiveaways() {
        let accepted: Set<String> = ["planet"]
        #expect(!UnscrambleGenerator.isFairScramble(Array("planet"), accepted: accepted))
        #expect(!UnscrambleGenerator.isFairScramble(Array("plnate"), accepted: accepted), "long correct prefix")
        #expect(!UnscrambleGenerator.isFairScramble(Array("anelpt"), accepted: accepted), "right last letter")
        #expect(UnscrambleGenerator.isFairScramble(Array("tenalp"), accepted: accepted))
    }

    /// Reading (1.5s), working it out (~0.6s a letter), tapping (~0.6s a letter) and the win pause
    /// stay under the reward at every tier.
    @Test(arguments: difficulties)
    func rewardCoversAWin(difficulty: Double) {
        let letters = Double(UnscrambleGenerator.settings(difficulty: difficulty).length)
        let winTime = 1.5 + 0.6 * letters + 0.6 * letters + UnscrambleModel.winHold
        #expect(winTime < UnscrambleGame.descriptor.reward)
    }

    // MARK: - Model

    @Test func tappingMovesTilesUpInOrderAndBackOnUndo() {
        var model = UnscrambleModel(puzzle: puzzle(word: "planet"))
        #expect(model.slots == Array(repeating: nil, count: 6))
        let r1 = model.tapTile(3)
        #expect(r1)
        let r2 = model.tapTile(0)
        #expect(r2)
        #expect(model.slots[0] == 3 && model.slots[1] == 0)
        #expect(model.isPlaced(3) && model.isPlaced(0))
        let r3 = model.tapTile(3)
        #expect(!r3, "a placed tile can't be placed again")

        // Undo the first slot: it empties, and the next tile fills that gap first.
        let r4 = model.tapSlot(0)
        #expect(r4)
        #expect(!model.isPlaced(3))
        #expect(model.slots[0] == nil && model.slots[1] == 0)
        let r5 = model.tapSlot(0)
        #expect(!r5, "nothing to undo in an empty slot")
        let r6 = model.tapTile(5)
        #expect(r6)
        #expect(model.slots[0] == 5)
        #expect(model.answer == String([model.puzzle.letters[5], model.puzzle.letters[0]]))
        let r7 = model.tapTile(99)
        #expect(!r7)
    }

    @Test(arguments: difficulties)
    func spellingTheWordWins(difficulty: Double) {
        var model = UnscrambleModel(puzzle: puzzle(seed: 9, difficulty: difficulty))
        spell(model.puzzle.word, in: &model)
        #expect(model.outcome == .won)
        #expect(model.wrongAttempts == 0)
        let r8 = model.tapSlot(0)
        #expect(!r8, "locked after the win")
    }

    @Test func anyListedAnagramWins() {
        // A made-up puzzle whose letters spell two accepted words.
        let p = UnscramblePuzzle(word: "lemon", letters: Array("nolme"), accepted: ["lemon", "melon"])
        var model = UnscrambleModel(puzzle: p)
        spell("melon", in: &model)
        #expect(model.outcome == .won)
    }

    @Test func aWrongWordCostsASecondThenClears() {
        var model = UnscrambleModel(puzzle: puzzle(word: "planet"))
        spell("platen", in: &model)
        #expect(model.outcome == .playing)
        #expect(model.wrongAttempts == 1)
        #expect(model.isShowingWrong)
        #expect(!model.slots.contains(nil), "the wrong word stays up for a moment")
        let r9 = model.tapSlot(0)
        #expect(!r9, "input is locked while it shows")
        let r10 = model.tapTile(0)
        #expect(!r10)

        model.step(dt: UnscrambleModel.wrongHold / 2)
        #expect(model.isShowingWrong)
        model.step(dt: UnscrambleModel.wrongHold / 2 + 0.01)
        #expect(!model.isShowingWrong)
        #expect(model.slots.allSatisfy { $0 == nil }, "every tile goes back to the scramble")

        spell("planet", in: &model)
        #expect(model.outcome == .won)
        #expect(model.wrongAttempts == 1)
        #expect(UnscrambleModel.wrongPenalty == 1)
    }
}
