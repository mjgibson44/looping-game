import SwiftUI

/// Run HUD: time bank bar with seconds, and the current streak.
struct RunHUD: View {
    let timeRemaining: TimeInterval
    let score: Int
    let flash: RunSession.TimeFlash?
    /// Bar is full at this many seconds.
    var fullScale: TimeInterval = 30

    @State private var visibleFlash: RunSession.TimeFlash?

    var body: some View {
        HStack(spacing: 12) {
            GeometryReader { proxy in
                let fraction = max(0, min(1, timeRemaining / fullScale))
                ZStack(alignment: .leading) {
                    Capsule().fill(Theme.surface)
                    Capsule()
                        .fill(timeRemaining < 5 ? Theme.failure : Theme.accent)
                        .frame(width: proxy.size.width * fraction)
                }
            }
            .frame(height: 14)

            Text(String(format: "%.1f", max(0, timeRemaining)))
                .font(.headline.monospacedDigit())
                .foregroundStyle(timeRemaining < 5 ? Theme.failure : Theme.ink)
                .frame(width: 48, alignment: .trailing)
                .overlay(alignment: .bottom) {
                    if let visibleFlash {
                        Text(String(format: "%+.0fs", visibleFlash.delta))
                            .font(.caption.weight(.bold))
                            .foregroundStyle(Theme.failure)
                            .offset(y: 18)
                            .transition(.opacity)
                    }
                }

            Label("\(score)", systemImage: "flame.fill")
                .font(.headline.monospacedDigit())
                .labelStyle(.titleAndIcon)
                .foregroundStyle(Theme.warning)
                .frame(minWidth: 52, alignment: .trailing)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 8)
        .onChange(of: flash) { _, newFlash in
            guard let newFlash else { return }
            Haptics.warning()
            withAnimation { visibleFlash = newFlash }
            Task {
                try? await Task.sleep(for: .seconds(0.8))
                if visibleFlash == newFlash { withAnimation { visibleFlash = nil } }
            }
        }
    }
}
