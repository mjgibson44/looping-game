import SwiftUI

struct HomeView: View {
    let onPlay: () -> Void
    let onPractice: () -> Void

    var body: some View {
        VStack(spacing: 24) {
            Spacer()
            Image(systemName: "timer")
                .font(.system(size: 72, weight: .bold))
                .foregroundStyle(Theme.accent)
            Text("Looping")
                .font(.system(size: 48, weight: .heavy, design: .rounded))
            Text("Best: \(HighScoreStore.best)")
                .font(.title3.weight(.semibold))
                .foregroundStyle(Theme.mutedInk)
            Spacer()
            Button(action: onPlay) {
                Text("Play")
                    .font(.title2.weight(.bold))
                    .frame(maxWidth: .infinity, minHeight: 56)
            }
            .buttonStyle(.borderedProminent)

            Button(action: onPractice) {
                Text("Practice")
                    .font(.title3.weight(.semibold))
                    .frame(maxWidth: .infinity, minHeight: 48)
            }
            .buttonStyle(.bordered)
        }
        .padding(24)
    }
}
