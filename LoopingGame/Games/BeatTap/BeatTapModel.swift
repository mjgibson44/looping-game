import Foundation

/// Notes fall down four lanes; tap a lane as its note crosses the hit line. A tap that finds no
/// note in its window, or a note that slips past, is a miss and costs a heart. Wins when the song
/// ends with a heart left; loses when the hearts run out. Hitting the gold note earns a bonus.
struct BeatTapModel: Equatable {
    enum Outcome: Equatable { case playing, won, lost }
    enum NoteState: Equatable { case pending, hit, missed }
    enum TapResult: Equatable {
        /// Hit `chart.notes[index]`.
        case hit(Int)
        /// No note in the window: a miss.
        case stray
        /// The round is over, or the lane doesn't exist.
        case ignored
    }

    /// The last tap in a lane, for lighting its pad.
    struct LaneTap: Equatable {
        let time: Double
        let hit: Bool
    }

    /// Seconds added for hitting the gold note.
    static let bonusSeconds: Double = 2

    let chart: BeatTapChart
    private(set) var time: Double = 0
    private(set) var states: [NoteState]
    /// When each note was hit or missed.
    private(set) var judgedAt: [Double?]
    private(set) var misses = 0
    private(set) var goldHit = false
    private(set) var lastTaps: [LaneTap?] = Array(repeating: nil, count: BeatTapChart.laneCount)
    private(set) var outcome: Outcome = .playing

    init(chart: BeatTapChart) {
        self.chart = chart
        states = Array(repeating: .pending, count: chart.notes.count)
        judgedAt = Array(repeating: nil, count: chart.notes.count)
    }

    var heartsLeft: Int { max(0, chart.hearts - misses) }

    /// 0 at the start, 1 once the last note has been judged.
    var progress: Double { min(1, time / max(chart.endTime, 0.01)) }

    /// How far a note has fallen: 0 at the top of the lane, 1 on the hit line, more once past it.
    func fall(of index: Int) -> Double {
        let note = chart.notes[index]
        return 1 - (note.time - time) / chart.lookAhead
    }

    mutating func step(dt: Double) {
        guard outcome == .playing else { return }
        time += dt
        for index in states.indices where states[index] == .pending && time > chart.notes[index].time + chart.window {
            states[index] = .missed
            judgedAt[index] = time
            misses += 1
        }
        settle()
    }

    /// A finger landed on `lane`. Judges it against the closest unjudged note in that lane.
    @discardableResult
    mutating func tap(lane: Int) -> TapResult {
        guard outcome == .playing, (0..<BeatTapChart.laneCount).contains(lane) else { return .ignored }
        let candidates = chart.notes.indices.filter { index in
            states[index] == .pending && chart.notes[index].lane == lane
                && abs(chart.notes[index].time - time) <= chart.window
        }
        guard let index = candidates.min(by: { abs(chart.notes[$0].time - time) < abs(chart.notes[$1].time - time) }) else {
            lastTaps[lane] = LaneTap(time: time, hit: false)
            misses += 1
            settle()
            return .stray
        }
        states[index] = .hit
        judgedAt[index] = time
        if chart.notes[index].isGold { goldHit = true }
        lastTaps[lane] = LaneTap(time: time, hit: true)
        settle()
        return .hit(index)
    }

    private mutating func settle() {
        if misses >= chart.hearts {
            outcome = .lost
        } else if !states.contains(.pending) {
            outcome = .won
        }
    }
}
