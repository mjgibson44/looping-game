import Foundation

/// Watch phase: the sequence plays itself, one lit pad per step, driven by `step(dt:)`.
/// Repeat phase: the player taps it back. Wins the moment the whole sequence is entered; a wrong
/// pad loses at once.
struct EchoModel: Equatable {
    enum Phase: Equatable { case watching, repeating }
    enum Outcome: Equatable { case playing, won, lost }

    /// Seconds a pad the player tapped stays lit.
    static let pressFlash: Double = 0.25
    /// Seconds between a win and the round reporting (all pads lit). It counts against the bank.
    static let winHold: Double = 0.45

    let puzzle: EchoPuzzle
    private(set) var time: Double = 0
    private(set) var phase: Phase = .watching
    /// How many steps of the sequence have started playing. The view plays a note each time it grows.
    private(set) var stepsStarted = 0
    /// Pads the player has entered correctly so far.
    private(set) var entered: [Int] = []
    /// The pad tapped out of turn, if the round was lost.
    private(set) var wrongPad: Int?
    private(set) var outcome: Outcome = .playing
    private var lastPressPad: Int?
    private var lastPressTime: Double = 0

    init(puzzle: EchoPuzzle) {
        self.puzzle = puzzle
    }

    /// The pad the player should have tapped, once a wrong pad has lost the round.
    var expectedPad: Int? {
        guard outcome == .lost, entered.count < puzzle.sequence.count else { return nil }
        return puzzle.sequence[entered.count]
    }

    /// The pad lit right now: the sequence's current step while watching, the last tap while repeating.
    var litPad: Int? {
        switch phase {
        case .watching:
            return puzzle.litStep(at: time).map { puzzle.sequence[$0] }
        case .repeating:
            guard let pad = lastPressPad, time - lastPressTime < Self.pressFlash else { return nil }
            return pad
        }
    }

    mutating func step(dt: Double) {
        guard outcome == .playing else { return }
        time += dt
        guard phase == .watching else { return }
        while stepsStarted < puzzle.sequence.count, time >= puzzle.onset(ofStep: stepsStarted) {
            stepsStarted += 1
        }
        if time >= puzzle.playbackDuration {
            stepsStarted = puzzle.sequence.count
            phase = .repeating
        }
    }

    /// The player tapped `pad`. Returns false when the tap is ignored (still watching, or the round
    /// is over), so the view only sounds taps that count.
    @discardableResult
    mutating func press(_ pad: Int) -> Bool {
        guard phase == .repeating, outcome == .playing, (0..<EchoPuzzle.padCount).contains(pad) else { return false }
        lastPressPad = pad
        lastPressTime = time
        if pad == puzzle.sequence[entered.count] {
            entered.append(pad)
            if entered.count == puzzle.sequence.count { outcome = .won }
        } else {
            wrongPad = pad
            outcome = .lost
        }
        return true
    }
}

/// Grid geometry shared by the view and its tests.
enum EchoLayout {
    /// The pad under `point` in a square 2×2 grid `side` wide. A touch in the gap between pads goes
    /// to the nearer one.
    static func pad(at point: CGPoint, side: Double) -> Int {
        guard side > 0 else { return 0 }
        let column = point.x < side / 2 ? 0 : 1
        let row = point.y < side / 2 ? 0 : 1
        return row * 2 + column
    }
}
