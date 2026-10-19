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

    /// Taps every note the first frame it reaches the hit line, skipping the notes in `skip`.
    private func play(_ model: inout BeatTapModel, skipping skip: Set<Int> = []) {
        for (index, note) in model.chart.notes.enumerated() {
            advance(&model, to: note.time)
            guard model.outcome == .playing else { return }
            if !skip.contains(index) { model.tap(lane: note.lane) }
        }
        advance(&model, to: BeatTapGenerator.songLength)
    }

    // MARK: - Generator

    @Test func tierTableGetsHarder() {
        let rows = Tier.allCases.map { BeatTapGenerator.settings(for: $0) }
        for (easier, harder) in zip(rows, rows.dropFirst()) {
            #expect(harder.beat < easier.beat)
            #expect(harder.lookAhead < easier.lookAhead)
            #expect(harder.window < easier.window)
            #expect(harder.hearts <= easier.hearts)
            #expect(harder.chordChance >= easier.chordChance)
        }
        #expect(rows.map(\.hearts) == [5, 5, 4, 4, 3, 3])
        #expect(rows.prefix(3).allSatisfy { $0.chordChance == 0 }, "no chords before tier 4")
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
            #expect(c.window == settings.window && c.lookAhead == settings.lookAhead && c.hearts == settings.hearts)
            #expect(c.notes.count >= 7, "seed \(seed): only \(c.notes.count) notes")
            #expect(c.notes.first!.time >= c.lookAhead, "the first note starts above the lanes")
            #expect(c.notes.filter(\.isGold).count == 1)
            for note in c.notes {
                #expect((0..<BeatTapChart.laneCount).contains(note.lane))
                #expect(BeatTapGenerator.pitchRange.contains(note.pitch))
                #expect(note.lane == BeatTapGenerator.lane(forPitch: note.pitch))
            }
            // At most two notes at once, in different lanes; the gold note is never in a chord.
            let byTime = Dictionary(grouping: c.notes, by: \.time)
            for group in byTime.values {
                #expect(group.count <= 2)
                #expect(Set(group.map(\.lane)).count == group.count)
                if group.count == 2 {
                    chords += 1
                    let hasGold = group.contains { $0.isGold }
                    #expect(!hasGold)
                }
            }
            // Same-lane notes are far enough apart to tap twice, and their windows never overlap.
            for lane in 0..<BeatTapChart.laneCount {
                let times = c.notes.filter { $0.lane == lane }.map(\.time)
                for (a, b) in zip(times, times.dropFirst()) {
                    #expect(b - a >= BeatTapGenerator.minSameLaneGap - 1e-9)
                    #expect(b - a > 2 * c.window)
                }
            }
            #expect(zip(c.notes, c.notes.dropFirst()).allSatisfy { $0.time <= $1.time }, "sorted by time")
        }
        if tier >= .four { #expect(chords > 0) } else { #expect(chords == 0) }
    }

    // MARK: - Model

    @Test(arguments: tiers)
    func perfectPlayerWinsEveryTier(tier: Tier) {
        for seed in UInt64(0)..<40 {
            var model = BeatTapModel(chart: chart(seed: seed, tier: tier))
            play(&model)
            #expect(model.outcome == .won, "seed \(seed)")
            #expect(model.misses == 0)
            #expect(model.goldHit)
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
                if rng.chance(5.0 / 120) { model.tap(lane: Int.random(in: 0..<4, using: &rng)) }
            }
            #expect(model.outcome == .lost, "seed \(seed)")
        }
    }

    @Test(arguments: tiers)
    func timingWindowBoundaries(tier: Tier) {
        let c = chart(seed: 2, tier: tier)
        let note = c.notes[0]
        let cases: [(offset: Double, hits: Bool)] = [
            (-c.window - 0.002, false), (-c.window + 0.002, true), (0, true),
            (c.window - 0.002, true), (c.window + 0.002, false),
        ]
        for (offset, hits) in cases {
            var model = BeatTapModel(chart: c)
            model.step(dt: note.time + offset)
            let result = model.tap(lane: note.lane)
            #expect((result == .hit(0)) == hits, "offset \(offset)")
            #expect(model.misses == (hits ? 0 : 1) + (offset > c.window ? 1 : 0), "a late note is also let through")
        }
    }

    @Test func strayTapsAndWrongLanesCostAHeart() {
        let c = chart(seed: 5, tier: .one)
        var model = BeatTapModel(chart: c)
        model.step(dt: 0.5)
        #expect(model.tap(lane: 0) == .stray)
        #expect(model.misses == 1)
        #expect(model.lastTaps[0] == BeatTapModel.LaneTap(time: 0.5, hit: false))
        model.step(dt: c.notes[0].time - model.time)
        let wrongLane = (c.notes[0].lane + 1) % BeatTapChart.laneCount
        #expect(model.tap(lane: wrongLane) == .stray)
        #expect(model.tap(lane: c.notes[0].lane) == .hit(0))
        #expect(model.tap(lane: c.notes[0].lane) == .stray, "a note can only be hit once")
        #expect(model.misses == 3)
        #expect(model.tap(lane: 7) == .ignored)
    }

    @Test func fallReachesTheLineOnTime() {
        let c = chart(seed: 1, tier: .three)
        var model = BeatTapModel(chart: c)
        #expect(model.fall(of: 0) <= 0, "the first note starts above the lanes")
        model.step(dt: c.notes[0].time - c.lookAhead)
        #expect(abs(model.fall(of: 0)) < 1e-9)
        model.step(dt: c.lookAhead)
        #expect(abs(model.fall(of: 0) - 1) < 1e-9)
    }
}
