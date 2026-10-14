import SwiftUI

enum SpotDifferenceGame {
    static let descriptor = MiniGameDescriptor(
        id: .spotDifference,
        title: "Spot the Match",
        reward: 6
    ) { ctx in
        AnyView(SpotDifferenceView(ctx: ctx))
    }
}
