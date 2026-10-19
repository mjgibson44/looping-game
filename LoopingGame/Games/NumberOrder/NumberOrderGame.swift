import SwiftUI

enum NumberOrderGame {
    static let descriptor = MiniGameDescriptor(
        id: .numberOrder,
        title: "Number Order",
        reward: 8
    ) { ctx in
        AnyView(NumberOrderView(ctx: ctx))
    }
}
