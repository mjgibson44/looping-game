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

enum Haptics {
    static func tap() { UIImpactFeedbackGenerator(style: .light).impactOccurred() }
    static func thud() { UIImpactFeedbackGenerator(style: .medium).impactOccurred() }
    static func success() { UINotificationFeedbackGenerator().notificationOccurred(.success) }
    static func failure() { UINotificationFeedbackGenerator().notificationOccurred(.error) }
    static func warning() { UINotificationFeedbackGenerator().notificationOccurred(.warning) }
}
