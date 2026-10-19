import SwiftUI

/// Run HUD: time bank bar with seconds, and the current streak.
struct RunHUD: View {
    let timeRemaining: TimeInterval
    let score: Int
    let flash: RunSession.TimeFlash?
    /// Bar is full at this many seconds.
    var fullScale: TimeInterval = 30
    /// Shows a pause button at the trailing edge when set.
    var onPause: (() -> Void)?

    @State private var visibleFlash: RunSession.TimeFlash?

    var body: some View {
        HStack(spacing: 12) {
            GeometryReader { proxy in
                let fraction = max(0, min(1, timeRemaining / fullScale))
                ZStack(alignment: .leading) {
                    Capsule().fill(Theme.surfaceStrong)
                    Capsule()
                        .fill(timeRemaining < 5 ? Theme.failure : Theme.accent)
                        .frame(width: proxy.size.width * fraction)
                        .animation(.linear(duration: 0.1), value: fraction)
                }
            }
            .frame(height: 16)

            Text(String(format: "%.1f", max(0, timeRemaining)))
                .font(.headline.monospacedDigit())
                .foregroundStyle(timeRemaining < 5 ? Theme.failure : Theme.ink)
                .frame(width: 48, alignment: .trailing)
                .overlay(alignment: .bottom) {
                    if let visibleFlash {
                        Text(String(format: "%+.0fs", visibleFlash.delta))
                            .font(.caption.weight(.bold))
                            .foregroundStyle(visibleFlash.delta > 0 ? Theme.success : Theme.failure)
                            .offset(y: 18)
                            .transition(.opacity)
                    }
                }

            Label("\(score)", systemImage: "flame.fill")
                .font(.system(.headline, design: .rounded).weight(.heavy).monospacedDigit())
                .labelStyle(.titleAndIcon)
                .foregroundStyle(.white)
                .padding(.horizontal, 10)
                .padding(.vertical, 5)
                .background(Capsule().fill(Theme.warning))
                .contentTransition(.numericText(value: Double(score)))
                .animation(.spring, value: score)
                .frame(minWidth: 60, alignment: .trailing)

            if let onPause {
                Button(action: onPause) {
                    Image(systemName: "pause.fill")
                        .font(.headline)
                        .foregroundStyle(Theme.ink)
                        .frame(width: 36, height: 32)
                        .background(Capsule().fill(Theme.surface))
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Pause")
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 8)
        .onChange(of: flash) { _, newFlash in
            guard let newFlash else { return }
            if newFlash.delta > 0 { Sound.play(.bonus) } else { Haptics.warning() }
            withAnimation { visibleFlash = newFlash }
            Task {
                try? await Task.sleep(for: .seconds(0.8))
                if visibleFlash == newFlash { withAnimation { visibleFlash = nil } }
            }
        }
    }
}
