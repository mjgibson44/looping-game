import SwiftUI

enum FlutterGame {
    static let descriptor = MiniGameDescriptor(
        id: .flutter,
        title: "Flutter",
        reward: 9
    ) { ctx in
        AnyView(PlaceholderGameView(headline: "Fly through the gaps", ctx: ctx))
    }
}
