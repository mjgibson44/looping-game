import Foundation

/// Tiles stream down four lanes, Piano Tiles style: tap each tile anywhere on it while it's on
/// screen. A tap on empty space, or a tile that scrolls off the bottom untapped, is a miss and costs
/// a heart. Wins once every tile is dealt with and a heart is left; loses when the hearts run out.
/// There's no bonus tile: every tile has to be hit anyway, so a bonus on one would be free time.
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

    /// A tap this close (in song time) beyond a tile's edge still counts, for fingers that land
    /// just off it.
    static let touchSlop: Double = 0.05

    let chart: BeatTapChart
    private(set) var time: Double = 0
    private(set) var states: [NoteState]
    /// When each note was hit or missed.
    private(set) var judgedAt: [Double?]
    private(set) var misses = 0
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
        lastTaps[lane] = LaneTap(time: time, hit: true)
        settle()
        return .hit(index)
    }

    // MARK: - Points duel

    /// The first moment tile `note` can be seen: its bottom edge reaches the top of the lanes.
    static func firstVisible(_ note: BeatTapNote, in chart: BeatTapChart) -> Double {
        note.time - chart.tileLength / 2 - chart.lookAhead
    }

    /// The last moment tile `note` can still be hit: its top edge leaves the bottom of the lanes
    /// (any later and `step` counts it missed).
    static func lastHittable(_ note: BeatTapNote, in chart: BeatTapChart) -> Double {
        note.time + chart.tileLength / 2
    }

    /// How early a tile hit at `time` was: 1 the moment it first shows at the top of the lanes,
    /// falling linearly to 0 at the last moment it can be hit. A tile can be tapped anywhere while
    /// it's on screen, so this is the whole window it's tappable in.
    static func earliness(hitAt time: Double, note: BeatTapNote, in chart: BeatTapChart) -> Double {
        let start = firstVisible(note, in: chart), end = lastHittable(note, in: chart)
        return min(1, max(0, (end - time) / (end - start)))
    }

    /// How early tile `index` was hit, or nil if it wasn't.
    func earliness(of index: Int) -> Double? {
        guard states[index] == .hit, let time = judgedAt[index] else { return nil }
        return Self.earliness(hitAt: time, note: chart.notes[index], in: chart)
    }

    var hitCount: Int { states.filter { $0 == .hit }.count }

    /// Points duel quality: on a win, the average earliness over the tiles; otherwise the share of
    /// tiles hit.
    var quality: Double {
        guard !chart.notes.isEmpty else { return 0 }
        let count = Double(chart.notes.count)
        guard outcome == .won else { return Double(hitCount) / count }
        return chart.notes.indices.reduce(0) { $0 + (earliness(of: $1) ?? 0) } / count
    }

    private mutating func settle() {
        if misses >= chart.hearts {
            outcome = .lost
        } else if !states.contains(.pending) {
            outcome = .won
        }
    }
}
