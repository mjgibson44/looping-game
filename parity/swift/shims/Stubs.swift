// Stand-ins for the parts of the app the rules touch but parity doesn't test (sound, haptics).
// The views are stubbed by generate.sh, one empty struct per game.
import Foundation

struct AnyView {
    init(_ view: Any) {}
}

enum Haptics {
    static func tap() {}
    static func thud() {}
    static func success(_ sound: Sound.Effect = .success) {}
    static func failure(_ sound: Sound.Effect = .failure) {}
    static func warning() {}
}

enum Sound {
    enum Effect { case tap, thud, success, failure, tick, pop, whoosh, bonus, tierUp, gameOver, newBest, countdown }
    static func play(_ effect: Effect) {}
}
