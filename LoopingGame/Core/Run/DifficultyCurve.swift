import Foundation

/// Maps progress in a run to a 0...1 difficulty. Held flat for now; ramping comes later.
enum DifficultyCurve {
    static let baseline: Double = 0.35

    static func difficulty(forScore score: Int) -> Double {
        baseline
    }
}
