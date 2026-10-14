import SwiftUI

/// Stand-in for a mini game that hasn't been built yet.
struct PlaceholderGameView: View {
    let headline: String
    let ctx: MiniGameContext

    var body: some View {
        MiniGameScaffold(headline: headline) {
            VStack(spacing: 16) {
                Spacer()
                Text("Coming soon").foregroundStyle(Theme.mutedInk)
                Spacer()
                HStack {
                    PressButton(title: "Lose", tint: Theme.failure) { ctx.finish(.failure) }
                    PressButton(title: "Win", tint: Theme.success) { ctx.finish(.success) }
                }
            }
        }
    }
}
