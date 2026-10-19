import Foundation

/// Tiles stream down four lanes, Piano Tiles style: tap each tile anywhere on it while it's on
/// screen. A tap on empty space, or a tile that scrolls off the bottom untapped, is a miss and costs
/// a heart. Wins once every tile is dealt with and a heart is left; loses when the hearts run out.
/// Hitting the gold tile earns a bonus.
struct BeatTapModel: Equatable {
    enum Outcome: Equatable { case playing, won, lost }
    enum NoteState: Equatable { case pending, hit, missed }
    enum TapResult: Equatable {
        /// Hit `chart.notes[index]`.
        case hit(Int)
        /// Empty space: a miss.
        case stray
        /// The round is over, or the lane doesn't exist.
        case ignored
    }

    /// The last tap in a lane, for flashing it.
    struct LaneTap: Equatable {
        let time: Double
        let hit: Bool
    }

    /// Seconds added for hitting the gold note.
    static let bonusSeconds: Double = 2
    /// A tap this close (in song time) beyond a tile's edge still counts, for fingers that land
    /// just off it.
    static let touchSlop: Double = 0.05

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

    mutating func step(dt: Double) {
        guard outcome == .playing else { return }
        time += dt
        // A tile is missed once it has scrolled fully off the bottom.
        for index in states.indices where states[index] == .pending && time > chart.notes[index].time + chart.tileLength / 2 {
            states[index] = .missed
            judgedAt[index] = time
            misses += 1
        }
        settle()
    }

    /// A finger landed on `lane`, on the spot that `songTime` is scrolling past (the bottom of the
    /// lanes is the current time, the top is `lookAhead` later). Hits the unjudged tile there.
    @discardableResult
    mutating func tap(lane: Int, at songTime: Double) -> TapResult {
        guard outcome == .playing, (0..<BeatTapChart.laneCount).contains(lane) else { return .ignored }
        let reach = chart.tileLength / 2 + Self.touchSlop
        let candidates = chart.notes.indices.filter { index in
            states[index] == .pending && chart.notes[index].lane == lane
                && abs(chart.notes[index].time - songTime) <= reach
        }
        let notes = chart.notes
        guard let index = candidates.min(by: { abs(notes[$0].time - songTime) < abs(notes[$1].time - songTime) }) else {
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
