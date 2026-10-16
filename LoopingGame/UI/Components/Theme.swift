import SwiftUI
import UIKit

/// Minimal shared palette. Stick to these so the games feel like one app.
enum Theme {
    static let background = Color(.systemBackground)
    static let surface = Color(.secondarySystemBackground)
    static let surfaceStrong = Color(.tertiarySystemFill)
    static let ink = Color.primary
    static let mutedInk = Color.secondary
    static let accent = Color.blue
    static let success = Color.green
    static let failure = Color.red
    static let warning = Color.orange

    static let cornerRadius: CGFloat = 14
}

/// Generators are created once and kept prepared so a haptic never delays the input that triggered it.
/// Each haptic also plays its matching `Sound` effect.
enum Haptics {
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
}
