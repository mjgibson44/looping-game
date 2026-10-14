import SwiftUI

enum GridMathGame {
    static let descriptor = MiniGameDescriptor(
        id: .gridMath,
        title: "Grid Math",
        reward: 5
    ) { ctx in
        AnyView(GridMathView(ctx: ctx))
    }
}
