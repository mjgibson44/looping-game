import SwiftUI

enum PictureSelectGame {
    static let descriptor = MiniGameDescriptor(
        id: .pictureSelect,
        title: "Picture Select",
        reward: 6
    ) { ctx in
        AnyView(PictureSelectView(ctx: ctx))
    }
}
