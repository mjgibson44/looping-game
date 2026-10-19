import SwiftUI

enum TargetPracticeGame {
    static let descriptor = MiniGameDescriptor(
        id: .targetPractice,
        title: "Target Practice",
        reward: 9
    ) { ctx in
        AnyView(TargetPracticeView(ctx: ctx))
    }
}
