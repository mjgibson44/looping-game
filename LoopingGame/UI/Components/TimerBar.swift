import SwiftUI

/// Run HUD: time bank bar with seconds (or hearts in the Lives style), and the current streak.
struct RunHUD: View {
    /// The bank, or in sudden death the seconds left to win the current game.
    let timeRemaining: TimeInterval
    let score: Int
    let flash: RunSession.TimeFlash?
    /// Bar is full at this many seconds (in sudden death, the current game's limit).
    var fullScale: TimeInterval = 30
    /// The bank ran out mid-game: the bar becomes a red "Sudden death" bar that drains over the game's limit.
    var isSuddenDeath = false
    /// The game on screen would be given away by a running clock (Inner Clock): the bar and seconds
    /// are swapped for a still "Clock hidden" tag.
    var clockHidden = false
    /// Lives style: hearts left, drawn in place of the time bar.
    var lives: Int?
    var maxLives = 3
    /// Shows a pause button at the trailing edge when set.
    var onPause: (() -> Void)?

    @State private var visibleFlash: RunSession.TimeFlash?

    var body: some View {
        HStack(spacing: 12) {
            if let lives {
                hearts(lives)
            } else if clockHidden {
                hiddenClock
            } else {
                if isSuddenDeath {
                    suddenDeathTag
                } else {
                    timeBar
                }
                seconds
            }

            Label {
                Text("\(score)")
            } icon: {
                Image(systemName: "flame.fill").foregroundStyle(Theme.highlight)
            }
                .font(.system(.headline, design: .rounded).weight(.heavy).monospacedDigit())
                .labelStyle(.titleAndIcon)
                .foregroundStyle(Theme.ink)
                .padding(.horizontal, 10)
                .padding(.vertical, 5)
                .background(Capsule().fill(Theme.surface))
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

    private func hearts(_ lives: Int) -> some View {
        HStack(spacing: 6) {
            ForEach(0..<maxLives, id: \.self) { index in
                let isFull = index < lives
                Image(systemName: isFull ? "heart.fill" : "heart")
                    .font(.title3.weight(.bold))
                    .foregroundStyle(isFull ? Theme.ink : Theme.mutedInk.opacity(0.5))
                    .symbolEffect(.bounce, value: isFull)
            }
        }
        .frame(maxWidth: .infinity, minHeight: 30, alignment: .leading)
        .accessibilityElement()
        .accessibilityLabel("\(lives) of \(maxLives) lives")
    }

    private var isLow: Bool { isSuddenDeath || timeRemaining < 5 }

    private var timeBar: some View {
        // The brand bar. When time is short the whole bar turns to the failure colour, track included,
        // since the highlight and failure fills alone are too close to tell apart.
        BrandBar(fraction: timeRemaining / fullScale,
                 fill: isLow ? Theme.failure : Theme.highlight,
                 track: isLow ? Theme.failure.opacity(0.18) : Theme.surfaceStrong)
            .animation(.linear(duration: 0.1), value: timeRemaining)
            .frame(height: 14)
    }

    private var seconds: some View {
        Text(String(format: "%.1f", max(0, timeRemaining)))
            .font(.headline.monospacedDigit())
            .foregroundStyle(isLow ? Theme.failure : Theme.ink)
            .lineLimit(1)
            .fixedSize()
            .frame(minWidth: 48, alignment: .trailing)
            .overlay(alignment: .bottom) {
                if let visibleFlash {
                    Text(String(format: "%+.0fs", visibleFlash.delta))
                        .font(.caption.weight(.bold))
                        .foregroundStyle(visibleFlash.delta > 0 ? Theme.success : Theme.failure)
                        .offset(y: 18)
                        .transition(.opacity)
                }
            }
    }

    /// Stands in for the bar and seconds while the clock is hidden. Nothing on it moves.
    private var hiddenClock: some View {
        Label(isSuddenDeath ? "Sudden death" : "Clock hidden",
              systemImage: isSuddenDeath ? "bolt.fill" : "eye.slash.fill")
            .font(.system(.headline, design: .rounded).weight(.heavy))
            .foregroundStyle(isSuddenDeath ? Theme.failure : Theme.mutedInk)
            .frame(maxWidth: .infinity)
            .frame(height: 30)
            .background(Capsule().fill(isSuddenDeath ? Theme.failure.opacity(0.18) : Theme.surfaceStrong))
            .transition(.opacity)
    }

    /// The label is white over the red fill and red over the empty track, so it reads at any fill.
    private var suddenDeathTag: some View {
        GeometryReader { proxy in
            let fraction = max(0, min(1, timeRemaining / fullScale))
            ZStack(alignment: .leading) {
                Capsule().fill(Theme.failure.opacity(0.18))
                suddenDeathLabel.foregroundStyle(Theme.failure)
                ZStack {
                    Capsule().fill(Theme.failure)
                    suddenDeathLabel.foregroundStyle(Theme.background)
                }
                .mask(alignment: .leading) {
                    Capsule().frame(width: proxy.size.width * fraction)
                }
            }
            .animation(.linear(duration: 0.1), value: fraction)
        }
        .frame(height: 30)
        .transition(.opacity)
    }

    private var suddenDeathLabel: some View {
        Label("Sudden death", systemImage: "bolt.fill")
            .font(.system(.headline, design: .rounded).weight(.heavy))
            .frame(maxWidth: .infinity)
    }
}
