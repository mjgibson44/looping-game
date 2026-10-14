import SwiftUI

enum AimTrainerGame {
    static let descriptor = MiniGameDescriptor(
        id: .aimTrainer,
        title: "Aim Trainer",
        reward: 6
    ) { ctx in
        AnyView(AimTrainerView(ctx: ctx))
    }
}
