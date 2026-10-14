import Foundation

/// Deterministic SplitMix64 generator. Every puzzle generator takes one of these so a
/// puzzle can be reproduced from its seed (debugging, tests, practice mode).
struct SeededRNG: RandomNumberGenerator {
    private var state: UInt64

    init(seed: UInt64) {
        state = seed
    }

    mutating func next() -> UInt64 {
        state &+= 0x9E37_79B9_7F4A_7C15
        var z = state
        z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
        z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
        return z ^ (z >> 31)
    }

    /// Uniform Double in 0..<1.
    mutating func unit() -> Double {
        Double(next() >> 11) / Double(1 << 53)
    }

    mutating func chance(_ probability: Double) -> Bool {
        unit() < probability
    }
}

extension Double {
    /// Linear interpolation helper used for mapping `difficulty` (0...1) to game parameters.
    static func lerp(_ a: Double, _ b: Double, _ t: Double) -> Double {
        a + (b - a) * Swift.min(Swift.max(t, 0), 1)
    }
}

extension Int {
    /// Linear interpolation that rounds to the nearest integer.
    static func lerp(_ a: Int, _ b: Int, _ t: Double) -> Int {
        Int(Double.lerp(Double(a), Double(b), t).rounded())
    }
}
