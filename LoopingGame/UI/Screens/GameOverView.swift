import Charts
import SwiftUI

/// End of a run: the score, a graph of the time bank, and every game played, grouped by tier.
struct GameOverView: View {
    let mode: RunMode
    let score: Int
    let isNewBest: Bool
    let history: RunHistory
    /// The daily challenge the run was a try at, if it was one.
    var daily: DailyChallenge?
    let onPlayAgain: () -> Void
    let onExit: () -> Void

    @State private var showsLeaderboard = false

    private var triesLeft: Int { daily.map { DailyStore.triesLeft($0) } ?? 0 }

    var body: some View {
        ScrollView {
            VStack(spacing: 24) {
                header
                // A one-life daily has no bank to chart.
                if mode.style == .timed, daily?.kind.isOneLife != true { TimeBankChart(history: history) }
                ForEach(history.levelsPlayed, id: \.self) { level in
                    TierRounds(level: level, rounds: history.rounds.filter { $0.level == level })
                }
            }
            .padding(.horizontal, 16)
            .padding(.top, 16)
            .padding(.bottom, 8)
        }
        .safeAreaInset(edge: .bottom) {
            HStack(spacing: 12) {
                Button(action: onExit) {
                    Text("Home").frame(maxWidth: .infinity, minHeight: 56)
                }
                .buttonStyle(SecondaryButtonStyle())
                if let daily {
                    ShareLink(item: "Two Thumbs Up \(daily.title): \(score)") {
                        Image(systemName: "square.and.arrow.up").frame(minHeight: 56)
                    }
                    .buttonStyle(SecondaryButtonStyle())
                    .accessibilityLabel("Share your score")
                    if GameCenter.shared.isAuthenticated { leaderboardButton }
                    if triesLeft > 0 {
                        Button(action: onPlayAgain) {
                            Text("Try again").frame(maxWidth: .infinity, minHeight: 56)
                        }
                        .buttonStyle(PrimaryButtonStyle())
                    }
                } else {
                    if GameCenter.shared.isAuthenticated { leaderboardButton }
                    Button(action: onPlayAgain) {
                        Text("Play again").frame(maxWidth: .infinity, minHeight: 56)
                    }
                    .buttonStyle(PrimaryButtonStyle())
                }
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 12)
            .background(Theme.background)
        }
        .sheet(isPresented: $showsLeaderboard) { LeaderboardView(daily.map { .daily($0.kind) } ?? .run(mode)) }
    }

    private var leaderboardButton: some View {
        Button {
            showsLeaderboard = true
        } label: {
            Image(systemName: "trophy.fill").frame(minHeight: 56)
        }
        .buttonStyle(SecondaryButtonStyle())
        .accessibilityLabel("Leaderboard")
    }

    private var header: some View {
        VStack(spacing: 6) {
            Text(headline)
                .font(.system(.title, design: .rounded).weight(.heavy))
            Text(daily?.title ?? mode.title)
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(Theme.mutedInk)
            Text("\(score)")
                .font(.system(size: 96, weight: .heavy, design: .rounded))
                .monospacedDigit()
                .foregroundStyle(isNewBest ? Theme.highlight : Theme.ink)
            Text(bestLine)
                .font(.title3.weight(.semibold))
                .foregroundStyle(isNewBest ? Theme.highlight : Theme.mutedInk)
            if daily != nil {
                Text(triesLeft == 0 ? "No tries left today" : triesLeft == 1 ? "1 try left today" : "\(triesLeft) tries left today")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(Theme.mutedInk)
            }
            Text("\(history.rounds.count) \(history.rounds.count == 1 ? "game" : "games") in \(Self.clock(history.playTime))")
                .font(.subheadline)
                .foregroundStyle(Theme.mutedInk)
            if history.suddenDeathStart != nil, daily?.kind.isOneLife != true {
                let wins = history.suddenDeathWins
                Label("\(wins) won in sudden death", systemImage: "bolt.fill")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(Theme.failure)
            }
        }
    }

    private var bestLine: String {
        if let daily {
            return isNewBest ? "Best today!" : "Best today: \(DailyStore.record(for: daily).best)"
        }
        return isNewBest ? "New best!" : "Best: \(HighScoreStore.best(for: mode))"
    }

    private var headline: String {
        switch mode.style {
        case .timed: "Time's up"
        case .lives: "Out of lives"
        }
    }

    /// "1:05" for 65 seconds.
    static func clock(_ seconds: TimeInterval) -> String {
        let whole = Int(seconds.rounded())
        return String(format: "%d:%02d", whole / 60, whole % 60)
    }
}

/// Time left over the run. The x-axis runs over play time but is labelled with the score reached,
/// with a vertical line where each new tier began.
private struct TimeBankChart: View {
    let history: RunHistory

    /// A few evenly spaced scores to label, so the axis never crowds.
    private var labelledScores: [RunHistory.ScoreMark] {
        let marks = history.scoreMarks
        let final = marks.count - 1
        guard final > 0 else { return marks }
        let step = [1, 2, 5, 10, 20, 25, 50, 100, 200].first { final / $0 <= 4 } ?? 500
        return marks.filter { $0.score % step == 0 }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Time left")
                .font(.headline)
            Chart {
                if let start = history.suddenDeathStart {
                    RectangleMark(xStart: .value("Sudden death", start), xEnd: .value("End", history.playTime))
                        .foregroundStyle(Theme.failure.opacity(0.12))
                        .annotation(position: .overlay, alignment: .topLeading) {
                            Text("Sudden death")
                                .font(.caption2.weight(.bold))
                                .foregroundStyle(Theme.failure)
                                .padding(4)
                        }
                }
                ForEach(history.levelStarts) { start in
                    RuleMark(x: .value("Tier", start.playTime))
                        .foregroundStyle(Theme.mutedInk.opacity(0.7))
                        .lineStyle(StrokeStyle(lineWidth: 1.5, dash: [4, 4]))
                        .annotation(position: .top, alignment: .leading, spacing: 2) {
                            Text("T\(start.level)")
                                .font(.caption2.weight(.bold))
                                .foregroundStyle(Theme.mutedInk)
                        }
                }
                ForEach(history.bankSamples) { sample in
                    LineMark(x: .value("Played", sample.playTime), y: .value("Time left", sample.bank))
                        .foregroundStyle(Theme.highlight)
                        .lineStyle(StrokeStyle(lineWidth: 3, lineCap: .round, lineJoin: .round))
                }
            }
            .chartXScale(domain: 0...max(history.playTime, 1))
            .chartXAxis {
                AxisMarks(values: labelledScores.map(\.playTime)) { value in
                    AxisGridLine()
                    AxisValueLabel {
                        if let index = value.index as Int?, labelledScores.indices.contains(index) {
                            Text("\(labelledScores[index].score)")
                        }
                    }
                }
            }
            .chartXAxisLabel("Score", alignment: .center)
            .chartYAxis {
                AxisMarks(values: .automatic(desiredCount: 3)) { value in
                    AxisValueLabel {
                        if let seconds = value.as(Double.self) { Text("\(Int(seconds))s") }
                    }
                }
            }
            .frame(height: 190)
        }
        .padding(14)
        .background(Theme.surface, in: RoundedRectangle(cornerRadius: Theme.cornerRadius))
    }
}

/// The games played at one tier, in order.
private struct TierRounds: View {
    /// The tier's number, or past tier 6 the level's (`RunLevel`).
    let level: Int
    let rounds: [RunHistory.Round]

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text("Tier \(level)")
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
