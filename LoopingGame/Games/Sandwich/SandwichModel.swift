import Foundation

/// Study phase: the finished sandwich is on screen for `studyDuration`, driven by `step(dt:)`.
/// Build phase: it's hidden and the player taps the fillings in order from the bottom bun up.
/// The top bun goes on by itself after the last filling. A wrong ingredient loses.
struct SandwichModel: Equatable {
    enum Phase: Equatable { case studying, building }
    enum Outcome: Equatable { case playing, won, lost }

    let puzzle: SandwichPuzzle
    private(set) var elapsed: Double = 0
    private(set) var phase: Phase = .studying
    private(set) var built: [SandwichIngredient] = []
    /// The ingredient tapped out of order, if the round was lost that way.
    private(set) var wrong: SandwichIngredient?
    private(set) var outcome: Outcome = .playing

    /// The study phase lasts until `startEarly()` (Puzzle Precision), with no time limit.
    let untimedStudy: Bool

    init(puzzle: SandwichPuzzle, untimedStudy: Bool = false) {
        self.puzzle = puzzle
        self.untimedStudy = untimedStudy
    }

    /// 1 when the sandwich first appears, falling to 0 when it's taken apart.
    var studyRemainingFraction: Double {
        guard phase == .studying else { return 0 }
        return max(0, 1 - elapsed / puzzle.studyDuration)
    }

    mutating func step(dt: Double) {
        guard phase == .studying else { return }
        elapsed += dt
        if !untimedStudy, elapsed >= puzzle.studyDuration { phase = .building }
    }

    /// The player is ready before the study time runs out.
    mutating func startEarly() {
        guard phase == .studying else { return }
        phase = .building
    }

    mutating func tap(_ ingredient: SandwichIngredient) {
        guard phase == .building, outcome == .playing else { return }
        if ingredient == puzzle.layers[built.count] {
            built.append(ingredient)
            if built.count == puzzle.layers.count { outcome = .won }
        } else {
            wrong = ingredient
            outcome = .lost
        }
    }
}
