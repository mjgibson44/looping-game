import SwiftUI

/// Standard layout for every mini game: a short headline at the top, then the game.
struct MiniGameScaffold<Content: View>: View {
    let headline: String
    @ViewBuilder var content: Content

    var body: some View {
        VStack(spacing: 12) {
            Text(headline)
                .font(.system(.title2, design: .rounded).weight(.heavy))
                .multilineTextAlignment(.center)
                .frame(maxWidth: .infinity)
                .contentTransition(.opacity)
                .animation(.default, value: headline)
            content
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .padding(.horizontal, 16)
        .padding(.bottom, 12)
    }
}
