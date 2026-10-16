import Charts
import SwiftUI

/// End of a run: the score, a graph of the time bank, and every game played, grouped by tier.
struct GameOverView: View {
    let score: Int
    let isNewBest: Bool
    let history: RunHistory
    let onPlayAgain: () -> Void
    let onExit: () -> Void

    var body: some View {
        ScrollView {
            VStack(spacing: 24) {
                header
                TimeBankChart(history: history)
                ForEach(history.tiersPlayed) { tier in
                    TierRounds(tier: tier, rounds: history.rounds.filter { $0.tier == tier })
                }
            }
            .padding(.horizontal, 16)
            .padding(.top, 16)
            .padding(.bottom, 8)
        }
        .safeAreaInset(edge: .bottom) {
            HStack(spacing: 12) {
                Button(action: onExit) {
                    Text("Home").font(.title3.weight(.semibold)).frame(maxWidth: .infinity, minHeight: 36)
                }
                .buttonStyle(.bordered)
                if GameCenter.shared.isAuthenticated {
                    Button {
                        GameCenter.shared.showLeaderboard()
                    } label: {
                        Image(systemName: "trophy.fill").font(.title3).frame(minHeight: 36)
                    }
                    .buttonStyle(.bordered)
                    .accessibilityLabel("Leaderboard")
                }
                Button(action: onPlayAgain) {
                    Text("Play again").font(.title3.weight(.bold)).frame(maxWidth: .infinity, minHeight: 36)
                }
                .buttonStyle(.borderedProminent)
            }
            .controlSize(.large)
            .padding(.horizontal, 16)
            .padding(.vertical, 12)
            .background(.ultraThinMaterial)
        }
    }

    private var header: some View {
        VStack(spacing: 6) {
            Text("Time's up")
                .font(.title.weight(.heavy))
            Text("\(score)")
                .font(.system(size: 80, weight: .heavy, design: .rounded))
                .monospacedDigit()
                .foregroundStyle(LinearGradient(colors: [.orange, .pink, .purple], startPoint: .top, endPoint: .bottom))
                .shadow(color: .pink.opacity(0.3), radius: 12, y: 4)
            Text(isNewBest ? "New best!" : "Best: \(HighScoreStore.best)")
                .font(.title3.weight(.semibold))
                .foregroundStyle(isNewBest ? Theme.warning : Theme.mutedInk)
            Text("\(history.rounds.count) \(history.rounds.count == 1 ? "game" : "games") in \(Self.clock(history.playTime))")
                .font(.subheadline)
                .foregroundStyle(Theme.mutedInk)
        }
    }

    /// "1:05" for 65 seconds.
    static func clock(_ seconds: TimeInterval) -> String {
        let whole = Int(seconds.rounded())
        return String(format: "%d:%02d", whole / 60, whole % 60)
    }
}

/// Time left over play time, as a bare line.
private struct TimeBankChart: View {
    let history: RunHistory

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Time left")
                .font(.headline)
            Chart(history.bankSamples) { sample in
                LineMark(x: .value("Played", sample.playTime), y: .value("Time left", sample.bank))
                    .foregroundStyle(Theme.accent)
                    .lineStyle(StrokeStyle(lineWidth: 2.5, lineCap: .round, lineJoin: .round))
            }
            .chartXScale(domain: 0...max(history.playTime, 1))
            .chartXAxis {
                AxisMarks(values: .automatic(desiredCount: 3)) { value in
                    AxisValueLabel {
                        if let seconds = value.as(Double.self) { Text(GameOverView.clock(seconds)) }
                    }
                }
            }
            .chartYAxis {
                AxisMarks(values: .automatic(desiredCount: 3)) { value in
                    AxisValueLabel {
                        if let seconds = value.as(Double.self) { Text("\(Int(seconds))s") }
                    }
                }
            }
            .frame(height: 180)
        }
        .padding(14)
        .background(Theme.surface, in: RoundedRectangle(cornerRadius: Theme.cornerRadius))
    }
}

/// The games played at one tier, in order.
private struct TierRounds: View {
    let tier: Tier
    let rounds: [RunHistory.Round]

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text("Tier \(tier.rawValue)")
                    .font(.headline)
                Spacer()
                Text("\(rounds.filter { $0.outcome == .win }.count) of \(rounds.count) won")
                    .font(.subheadline)
                    .foregroundStyle(Theme.mutedInk)
            }
            VStack(spacing: 0) {
                ForEach(Array(rounds.enumerated()), id: \.element.id) { index, round in
                    if index > 0 { Divider().padding(.leading, 44) }
                    RoundRow(round: round)
                }
            }
            .background(Theme.surface, in: RoundedRectangle(cornerRadius: Theme.cornerRadius))
        }
    }
}

private struct RoundRow: View {
    let round: RunHistory.Round

    var body: some View {
        HStack(spacing: 10) {
            Image(systemName: round.outcome.symbol)
                .font(.title3)
                .foregroundStyle(round.outcome.color)
                .frame(width: 24)
            Text(round.title)
                .font(.body.weight(.medium))
                .lineLimit(1)
            Spacer(minLength: 8)
            if round.outcome == .timeout {
                Text("Out of time")
                    .font(.subheadline)
                    .foregroundStyle(Theme.mutedInk)
            }
            Text(String(format: "%.1fs", round.seconds))
                .font(.body.monospacedDigit())
                .foregroundStyle(Theme.mutedInk)
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 10)
        .accessibilityElement(children: .combine)
        .accessibilityLabel("\(round.title), \(round.outcome.label), \(String(format: "%.1f", round.seconds)) seconds")
    }
}

private extension GameStats.Outcome {
    var symbol: String {
        switch self {
        case .win: "checkmark.circle.fill"
        case .loss: "xmark.circle.fill"
        case .timeout: "clock.fill"
        }
    }

    var color: Color {
        switch self {
        case .win: Theme.success
        case .loss: Theme.failure
        case .timeout: Theme.warning
        }
    }

    var label: String {
        switch self {
        case .win: "won"
        case .loss: "lost"
        case .timeout: "out of time"
        }
    }
}
