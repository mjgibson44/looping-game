import SwiftUI
import UIKit

/// The shared palette: warm paper, white cards, near-black ink, and one vermillion highlight. Stick
/// to these roles so the games feel like one app. Every colour has a light and a dark value.
enum Theme {
    /// The page behind everything: warm off-white.
    static let background = dynamic(light: 0xF6F1E7, dark: 0x16140F)
    /// Cards and play areas.
    static let surface = dynamic(light: 0xFFFFFF, dark: 0x25221C)
    /// Secondary areas inside a play area (a road, a lane, empty cells).
    static let surfaceStrong = dynamic(light: 0xE7E0D0, dark: 0x3A362D)
    static let ink = dynamic(light: 0x1D1B16, dark: 0xF6F1E7)
    static let mutedInk = dynamic(light: 0x7A7466, dark: 0xA39C8C)
    /// The thing the player controls: the brand vermillion, so you are always the one orange-red thing.
    static let accent = dynamic(light: 0xD55E00, dark: 0xF07A2A)
    /// Goals, targets and correct feedback: ink, so a game is paper, ink and one vermillion.
    static let success = dynamic(light: 0x1D1B16, dark: 0xF6F1E7)
    /// What went wrong: a deep red, darker than the accent so a hit still reads.
    static let failure = dynamic(light: 0x9E1B14, dark: 0xE5483C)
    /// Bonus targets and the one extra highlight inside a game: a warm ochre.
    static let warning = dynamic(light: 0xC98A00, dark: 0xE8B030)
    /// The brand colour: the logo's cuffs and sparks, the run's time bar and the player's best score. Menus only; games use
    /// `warning`, so a highlight is never mistaken for `failure`.
    static let highlight = dynamic(light: 0xD55E00, dark: 0xF07A2A)

    /// Near-black in both modes: a mark drawn on an accent fill (Pathfinder's goal flag).
    static let onAccent = dynamic(light: 0x1D1B16, dark: 0x16140F)

    static let cornerRadius: CGFloat = 14

    /// Nonisolated, with a `@Sendable` provider: SwiftUI resolves colours on its render threads too, and
    /// a main-actor closure called from there trips the isolation check and crashes.
    private nonisolated static func dynamic(light: UInt32, dark: UInt32) -> Color {
        Color(UIColor { @Sendable traits in
            let hex = traits.userInterfaceStyle == .dark ? dark : light
            return UIColor(red: CGFloat((hex >> 16) & 0xFF) / 255, green: CGFloat((hex >> 8) & 0xFF) / 255,
                           blue: CGFloat(hex & 0xFF) / 255, alpha: 1)
        })
    }
}

/// Generators are created once and kept prepared so a haptic never delays the input that triggered it.
/// Each haptic also plays its matching `Sound` effect.
enum Haptics {
    #if os(iOS)
    private static let light = UIImpactFeedbackGenerator(style: .light)
    private static let medium = UIImpactFeedbackGenerator(style: .medium)
    private static let notification = UINotificationFeedbackGenerator()

    static func tap() { fire(light) { $0.impactOccurred() }; Sound.play(.tap) }
    static func thud() { fire(medium) { $0.impactOccurred() }; Sound.play(.thud) }
    static func success(_ sound: Sound.Effect = .success) { fire(notification) { $0.notificationOccurred(.success) }; Sound.play(sound) }
    static func failure(_ sound: Sound.Effect = .failure) { fire(notification) { $0.notificationOccurred(.error) }; Sound.play(sound) }
    static func warning() { fire(notification) { $0.notificationOccurred(.warning) }; Sound.play(.tick) }

    private static func fire<G: UIFeedbackGenerator>(_ generator: G, _ action: (G) -> Void) {
        action(generator)
        generator.prepare()
    }
    #else
    // The Apple TV has nothing to buzz: only the sounds play.
    static func tap() { Sound.play(.tap) }
    static func thud() { Sound.play(.thud) }
    static func success(_ sound: Sound.Effect = .success) { Sound.play(sound) }
    static func failure(_ sound: Sound.Effect = .failure) { Sound.play(sound) }
    static func warning() { Sound.play(.tick) }
    #endif
}
