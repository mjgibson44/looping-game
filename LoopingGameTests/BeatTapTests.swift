import Testing
@testable import LoopingGame

struct BeatTapTests {
    nonisolated static let tiers = Tier.allCases

    private func chart(seed: UInt64, tier: Tier) -> BeatTapChart {
        var rng = SeededRNG(seed: seed)
        return BeatTapGenerator.make(difficulty: tier.difficulty, rng: &rng)
    }

    /// Steps the game clock at the game loop's 120 Hz until `time`.
    private func advance(_ model: inout BeatTapModel, to time: Double) {
        while model.time < time, model.outcome == .playing {
            model.step(dt: 1.0 / 120)
        }
    }

    /// Taps every tile on its middle once it's halfway down the lanes, skipping the tiles in `skip`.
    private func play(_ model: inout BeatTapModel, skipping skip: Set<Int> = []) {
        for (index, note) in model.chart.notes.enumerated() {
            advance(&model, to: note.time - model.chart.lookAhead / 2)
            guard model.outcome == .playing else { return }
            if !skip.contains(index) { model.tap(lane: note.lane, at: note.time) }
        }
        advance(&model, to: BeatTapGenerator.songLength)
    }

    // MARK: - Generator

    @Test func tierTableGetsHarder() {
        let rows = Tier.allCases.map { BeatTapGenerator.settings(for: $0) }
        #expect(rows.map(\.leadIn) == [0.6, 0.45, 0.3, 0.3, 0.3, 0.3], "longer to get oriented on tiers 1 and 2")
        for (easier, harder) in zip(rows, rows.dropFirst()) {
            #expect(harder.beat < easier.beat)
            #expect(harder.lookAhead < easier.lookAhead)
            #expect(harder.hearts <= easier.hearts)
            #expect(harder.chordChance >= easier.chordChance)
        }
        #expect(rows.map(\.hearts) == [1, 1, 1, 1, 1, 1], "no mistakes allowed")
        #expect(rows.allSatisfy { $0.chordChance > 0 }, "two-tile rows at every tier")
    }

    @Test func songFitsInsideTheReward() {
        #expect(BeatTapGenerator.songLength <= BeatTapGame.descriptor.reward - 3)
        for tier in Tier.allCases {
            for seed in UInt64(0)..<200 {
                let c = chart(seed: seed, tier: tier)
                #expect(c.endTime + BeatTapGenerator.finishDelay <= BeatTapGenerator.songLength + 1e-9)
            }
        }
    }

    @Test func generatorIsDeterministic() {
        #expect(chart(seed: 3, tier: .four) == chart(seed: 3, tier: .four))
        let songs = Set((0..<50 as Range<UInt64>).map { chart(seed: $0, tier: .four).notes.map(\.lane) })
        #expect(songs.count > 45)
    }

    @Test(arguments: tiers)
    func chartsArePlayable(tier: Tier) {
        let settings = BeatTapGenerator.settings(for: tier)
        var chords = 0
        for seed in UInt64(0)..<300 {
            let c = chart(seed: seed, tier: tier)
            #expect(c.lookAhead == settings.lookAhead && c.hearts == settings.hearts)
            #expect(abs(c.tileLength - settings.beat * BeatTapGenerator.tileFraction) < 1e-12)
            #expect(c.notes.count >= 7, "seed \(seed): only \(c.notes.count) notes")
            #expect(c.notes.first!.time - c.tileLength / 2 >= c.lookAhead, "the first tile starts above the lanes")
            for note in c.notes {
                #expect((0..<BeatTapChart.laneCount).contains(note.lane))
            }
            // At most two notes at once, in different lanes.
            let byTime = Dictionary(grouping: c.notes, by: \.time)
            for group in byTime.values {
                #expect(group.count <= 2)
                #expect(Set(group.map(\.lane)).count == group.count)
                if group.count == 2 { chords += 1 }
            }
            // Same-lane tiles are far enough apart to tap twice, never touch, and leave room between
            // their tap areas.
            for lane in 0..<BeatTapChart.laneCount {
                let times = c.notes.filter { $0.lane == lane }.map(\.time)
                for (a, b) in zip(times, times.dropFirst()) {
                    #expect(b - a >= BeatTapGenerator.minSameLaneGap - 1e-9)
                    #expect(b - a > c.tileLength)
                }
            }
            #expect(zip(c.notes, c.notes.dropFirst()).allSatisfy { $0.time <= $1.time }, "sorted by time")
            // Two-tile rows are spread out: never back to back or alternating with single rows.
            let doubles = byTime.filter { $0.value.count == 2 }.keys.sorted()
            #expect(zip(doubles, doubles.dropFirst()).allSatisfy {
                $1 - $0 >= Double(BeatTapGenerator.minRowsBetweenDoubles) * c.beat - 1e-9
            }, "seed \(seed): doubles too close together")
            // Tiles sit on the beat grid, with a tile on every row: no empty rows.
            let rows = Set(c.notes.map(\.time)).sorted()
            #expect(rows.allSatisfy { time in
                let slot = (time - c.firstBeat) / c.beat
                return abs(slot - slot.rounded()) < 1e-6
            })
            #expect(zip(rows, rows.dropFirst()).allSatisfy { abs($1 - $0 - c.beat) < 1e-9 }, "seed \(seed): an empty row")
        }
        #expect(chords > 0)
    }

    @Test func scaleGoesUpAndBackDown() {
        let up = (0..<16).map { BeatTapScale.pitch(root: 60, index: $0, descendingFirst: false) }
        #expect(up == [60, 62, 64, 65, 67, 69, 71, 72, 71, 69, 67, 65, 64, 62, 60, 62])
        let down = (0..<9).map { BeatTapScale.pitch(root: 60, index: $0, descendingFirst: true) }
        #expect(down == [72, 71, 69, 67, 65, 64, 62, 60, 62])
    }

    /// The top tile of each row plays the next note of a major scale, one step from the row before.
    @Test(arguments: tiers)
    func tilesPlayAScale(tier: Tier) {
        for seed in UInt64(0)..<100 {
            let c = chart(seed: seed, tier: tier)
            let melody = Dictionary(grouping: c.notes, by: \.time).sorted { $0.key < $1.key }.map { $0.value.map(\.pitch).max()! }
            let matches = BeatTapScale.roots.contains { root in
                [false, true].contains { descendingFirst in
                    melody.indices.allSatisfy { melody[$0] == BeatTapScale.pitch(root: root, index: $0, descendingFirst: descendingFirst) }
                }
            }
            #expect(matches, "seed \(seed)")
            #expect(melody.allSatisfy { (60...79).contains($0) }, "C4 to G5")
            for (_, group) in Dictionary(grouping: c.notes, by: \.time) where group.count == 2 {
                #expect(group.map(\.pitch).max()! - group.map(\.pitch).min()! == 12, "the harmony is an octave below")
            }
        }
    }

    // MARK: - Model

    @Test(arguments: tiers)
    func perfectPlayerWinsEveryTier(tier: Tier) {
        for seed in UInt64(0)..<40 {
            var model = BeatTapModel(chart: chart(seed: seed, tier: tier))
            play(&model)
            #expect(model.outcome == .won, "seed \(seed)")
            #expect(model.misses == 0)
            #expect(model.states.allSatisfy { $0 == .hit })
            #expect(model.time <= model.chart.endTime + 0.01)
        }
    }

    @Test(arguments: tiers)
    func missesUpToTheLastHeartStillWin(tier: Tier) {
        let c = chart(seed: 8, tier: tier)
        var model = BeatTapModel(chart: c)
        play(&model, skipping: Set(0..<(c.hearts - 1)))
        #expect(model.outcome == .won)
        #expect(model.heartsLeft == 1)

        var losing = BeatTapModel(chart: c)
        play(&losing, skipping: Set(0..<c.hearts))
        #expect(losing.outcome == .lost)
        #expect(losing.heartsLeft == 0)
    }

    @Test(arguments: tiers)
    func idleOrRandomTappingLoses(tier: Tier) {
        for seed in UInt64(0)..<30 {
            var idle = BeatTapModel(chart: chart(seed: seed, tier: tier))
            advance(&idle, to: BeatTapGenerator.songLength)
            #expect(idle.outcome == .lost)

            var model = BeatTapModel(chart: chart(seed: seed, tier: tier))
            var rng = SeededRNG(seed: seed &+ 1000)
            while model.outcome == .playing, model.time < BeatTapGenerator.songLength {
                model.step(dt: 1.0 / 120)
                if rng.chance(5.0 / 120) {
                    let spot = model.time + rng.unit() * model.chart.lookAhead
                    model.tap(lane: Int.random(in: 0..<4, using: &rng), at: spot)
                }
            }
            #expect(model.outcome == .lost, "seed \(seed)")
        }
    }

    @Test(arguments: tiers)
    func aTapCountsAnywhereOnTheTile(tier: Tier) {
        let c = chart(seed: 2, tier: tier)
        let note = c.notes[0]
        let edge = c.tileLength / 2 + BeatTapModel.touchSlop
        let cases: [(offset: Double, hits: Bool)] = [
            (-edge - 0.002, false), (-edge + 0.002, true), (-c.tileLength / 4, true), (0, true),
            (c.tileLength / 4, true), (edge - 0.002, true), (edge + 0.002, false),
        ]
        for (offset, hits) in cases {
            var model = BeatTapModel(chart: c)
            // The tile is halfway down the lanes, well on screen.
            model.step(dt: note.time - c.lookAhead / 2)
            let result = model.tap(lane: note.lane, at: note.time + offset)
            #expect((result == .hit(0)) == hits, "offset \(offset)")
            #expect(model.misses == (hits ? 0 : 1))
        }
    }

    @Test func anyMistakeLoses() {
        let c = chart(seed: 5, tier: .one)
        let note = c.notes[0]

        // A tap on empty space ends the round.
        var stray = BeatTapModel(chart: c)
        stray.step(dt: 0.5)
        #expect(stray.tap(lane: 0, at: 0.6) == .stray)
        #expect(stray.outcome == .lost)
        #expect(stray.lastTaps[0] == BeatTapModel.LaneTap(time: 0.5, hit: false))
        #expect(stray.tap(lane: 0, at: 0.6) == .ignored, "nothing counts after the loss")

        // So does the right row in the wrong lane.
        let wrongLane = (note.lane + 1) % BeatTapChart.laneCount
        if !c.notes.contains(where: { $0.time == note.time && $0.lane == wrongLane }) {
            var wrong = BeatTapModel(chart: c)
            wrong.step(dt: note.time - c.lookAhead / 2)
            #expect(wrong.tap(lane: wrongLane, at: note.time) == .stray)
            #expect(wrong.outcome == .lost)
        }

        // A tile is hit once; tapping the same spot again is a miss.
        var model = BeatTapModel(chart: c)
        model.step(dt: note.time - c.lookAhead / 2)
        #expect(model.tap(lane: note.lane, at: note.time) == .hit(0))
        #expect(model.outcome == .playing)
        #expect(model.tap(lane: note.lane, at: note.time) == .stray, "a tile can only be hit once")
        #expect(model.outcome == .lost)
        #expect(model.tap(lane: 7, at: note.time) == .ignored)
    }

    @Test func aTileIsMissedOnlyOnceItHasLeftTheBottom() {
        let c = chart(seed: 1, tier: .three)
        var model = BeatTapModel(chart: c)
        let gone = c.notes[0].time + c.tileLength / 2
        model.step(dt: gone - 0.01)
        #expect(model.states[0] == .pending, "still partly on screen, so still tappable")
        #expect(model.tap(lane: c.notes[0].lane, at: c.notes[0].time) == .hit(0))

        var late = BeatTapModel(chart: c)
        late.step(dt: gone + 0.01)
        #expect(late.states[0] == .missed)
        #expect(late.misses == 1)
    }

    // MARK: - Points duel

    @Test func earlinessRunsFromFirstSightToLastChance() {
        let c = chart(seed: 4, tier: .two)
        let note = c.notes[3]
        let start = BeatTapModel.firstVisible(note, in: c), end = BeatTapModel.lastHittable(note, in: c)
        #expect(abs(end - start - (c.lookAhead + c.tileLength)) < 1e-12)
        #expect(BeatTapModel.earliness(hitAt: start, note: note, in: c) == 1)
        #expect(BeatTapModel.earliness(hitAt: end, note: note, in: c) == 0)
        #expect(abs(BeatTapModel.earliness(hitAt: (start + end) / 2, note: note, in: c) - 0.5) < 1e-12)
        #expect(BeatTapModel.earliness(hitAt: start - 0.1, note: note, in: c) == 1, "within the touch slop")
    }

    /// Taps each tile as soon as it shows at the top of the lanes, on the spot at the top.
    private func playEarly(_ model: inout BeatTapModel) {
        for note in model.chart.notes {
            advance(&model, to: BeatTapModel.firstVisible(note, in: model.chart))
            guard model.outcome == .playing else { return }
            model.tap(lane: note.lane, at: model.time + model.chart.lookAhead)
        }
        advance(&model, to: BeatTapGenerator.songLength)
    }

    @Test(arguments: tiers)
    func tappingEarlierScoresMore(tier: Tier) {
        for seed in UInt64(0)..<20 {
            var early = BeatTapModel(chart: chart(seed: seed, tier: tier))
            playEarly(&early)
            var halfway = BeatTapModel(chart: chart(seed: seed, tier: tier))
            play(&halfway)
            #expect(early.outcome == .won && halfway.outcome == .won, "seed \(seed)")
            #expect(early.quality > 0.95, "seed \(seed): \(early.quality)")
            // Halfway down the lanes is halfway through each tile's window (less a step's rounding).
            #expect(abs(halfway.quality - 0.5) < 0.02, "seed \(seed): \(halfway.quality)")
            let mean = halfway.chart.notes.indices.map { halfway.earliness(of: $0)! }.reduce(0, +)
                / Double(halfway.chart.notes.count)
            #expect(abs(halfway.quality - mean) < 1e-12)
        }
    }

    @Test func lossQualityIsTheShareHit() {
        let c = chart(seed: 6, tier: .one)
        var model = BeatTapModel(chart: c)
        for note in c.notes.prefix(3) {
            advance(&model, to: note.time - c.lookAhead / 2)
            model.tap(lane: note.lane, at: note.time)
        }
        advance(&model, to: BeatTapGenerator.songLength)
        #expect(model.outcome == .lost)
        #expect(model.hitCount == 3)
        #expect(abs(model.quality - 3 / Double(c.notes.count)) < 1e-12)
    }
}
