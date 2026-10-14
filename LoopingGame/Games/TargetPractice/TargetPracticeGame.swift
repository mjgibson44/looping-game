import SwiftUI

enum TargetPracticeGame {
    static let descriptor = MiniGameDescriptor(
        id: .targetPractice,
        title: "Target Practice",
        reward: 7
    ) { ctx in
        AnyView(TargetPracticeView(ctx: ctx))
    }
}
