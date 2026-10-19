import SwiftUI

enum PictureSelectGame {
    static let descriptor = MiniGameDescriptor(
        id: .pictureSelect,
        title: "Picture Select",
        reward: 8
    ) { ctx in
        AnyView(PictureSelectView(ctx: ctx))
    }
}
