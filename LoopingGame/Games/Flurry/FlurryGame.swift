import SwiftUI

enum FlurryGame {
    static let descriptor = MiniGameDescriptor(
        id: .flurry,
        title: "Flurry",
        reward: 10
    ) { ctx in
        AnyView(FlurryView(ctx: ctx))
    }
}
