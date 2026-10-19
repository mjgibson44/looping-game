import Charts
import SwiftUI

struct HomeView: View {
    let onPlay: () -> Void
    let onPractice: () -> Void

    @State private var stats: [MiniGameID: GameStats] = GameStatsStore.all()
    @State private var soundOn = Sound.isEnabled
    @State private var runLog = RunLogStore.load()
    @State private var showsLeaderboard = false

    var body: some View {
        VStack(spacing: 16) {
            HStack(spacing: 12) {
                Image(systemName: "arrow.triangle.2.circlepath")
                    .font(.system(size: 34, weight: .heavy))
                    .foregroundStyle(.white)
                    .frame(width: 58, height: 58)
                    .background(RoundedRectangle(cornerRadius: 16, style: .continuous).fill(Theme.accent))
                VStack(alignment: .leading, spacing: 2) {
                    Text("Looping")
                        .font(.system(size: 36, weight: .heavy, design: .rounded))
                        .foregroundStyle(Theme.ink)
                    Label("Best \(HighScoreStore.best)", systemImage: "flame.fill")
                        .font(.system(.headline, design: .rounded).weight(.bold))
                        .foregroundStyle(Theme.warning)
                }
                Spacer()
                VStack(spacing: 8) {
                    iconButton(soundOn ? "speaker.wave.2.fill" : "speaker.slash.fill", label: soundOn ? "Sound on" : "Sound off") {
                        soundOn.toggle()
                        Sound.isEnabled = soundOn
                        Haptics.tap()
                    }
                    iconButton("trophy.fill", label: "Leaderboard") {
                        showsLeaderboard = true
                    }
                }
            }
            .padding(.top, 8)

            if runLog.totalRuns > 0 { runsCard }

            statsTable

            Button(action: onPlay) {
                Label("Play", systemImage: "play.fill")
                    .font(.system(.title2, design: .rounded).weight(.heavy))
                    .foregroundStyle(.white)
                    .frame(maxWidth: .infinity, minHeight: 60)
                    .background(
                        RoundedRectangle(cornerRadius: Theme.cornerRadius, style: .continuous)
                            .fill(Theme.accent)
                    )
            }
            .buttonStyle(.plain)

            Button(action: onPractice) {
                Text("Practice")
                    .font(.system(.title3, design: .rounded).weight(.bold))
                    .foregroundStyle(Theme.ink)
                    .frame(maxWidth: .infinity, minHeight: 48)
                    .card()
            }
            .buttonStyle(.plain)
        }
        .padding(.horizontal, 24)
        .padding(.bottom, 16)
        .onAppear {
            stats = GameStatsStore.all()
            runLog = RunLogStore.load()
        }
        .sheet(isPresented: $showsLeaderboard) { LeaderboardView() }
    }

    /// Thinner bars as the log fills up, so 100 runs still fit.
    private var barWidth: CGFloat {
        switch runLog.recent.count {
        case ..<20: 12
        case ..<50: 5
        default: 2.5
        }
    }

    /// Totals and a bar per recent run's score.
    private var runsCard: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .firstTextBaseline) {
                Text("\(runLog.totalRuns) \(runLog.totalRuns == 1 ? "run" : "runs")")
                    .font(.system(.headline, design: .rounded).weight(.heavy))
                Text("\(runLog.totalGames) games played")
                    .font(.subheadline)
                    .foregroundStyle(Theme.mutedInk)
                Spacer()
                if runLog.totalRuns > runLog.recent.count {
                    Text("Last \(runLog.recent.count)")
                        .font(.caption)
                        .foregroundStyle(Theme.mutedInk)
                }
            }
            Chart(Array(runLog.recent.enumerated()), id: \.offset) { index, run in
                BarMark(x: .value("Run", Double(index + 1)), y: .value("Score", run.score), width: .fixed(barWidth))
                    .foregroundStyle(run.score == HighScoreStore.best ? Theme.warning : Theme.accent)
            }
            .chartXScale(domain: 0.5...Double(max(runLog.recent.count, 10)) + 0.5)
            .chartXAxis(.hidden)
            .chartYAxis {
                AxisMarks(values: .automatic(desiredCount: 3)) { _ in
                    AxisGridLine()
                    AxisValueLabel()
                }
            }
            .frame(height: 84)
            .accessibilityLabel("Scores of your last \(runLog.recent.count) runs")
        }
        .padding(12)
        .card()
    }

    private func iconButton(_ symbol: String, label: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.headline)
                .foregroundStyle(Theme.accent)
                .frame(width: 40, height: 40)
                .card(cornerRadius: 12)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(label)
    }

    /// Best win rate first; games not played yet go last, in registry order.
    private var gamesByWinRate: [MiniGameDescriptor] {
        let order = Dictionary(uniqueKeysWithValues: MiniGameRegistry.all.enumerated().map { ($1.id, $0) })
        return MiniGameRegistry.all.sorted { a, b in
            let rateA = stats[a.id]?.winRate ?? -1
            let rateB = stats[b.id]?.winRate ?? -1
            if rateA != rateB { return rateA > rateB }
            let playsA = stats[a.id]?.plays ?? 0
            let playsB = stats[b.id]?.plays ?? 0
            if playsA != playsB { return playsA > playsB }
            return order[a.id, default: 0] < order[b.id, default: 0]
        }
    }

    /// One row per game: plays, win rate and average time, from real runs.
    private var statsTable: some View {
        VStack(spacing: 0) {
            row(name: "Game", plays: "Plays", wins: "Won", time: "Avg", isHeader: true)
                .padding(.bottom, 6)
            Divider()
            ScrollView {
                VStack(spacing: 0) {
                    ForEach(gamesByWinRate) { game in
                        let entry = stats[game.id] ?? GameStats()
                        row(
                            game: game.id,
                            name: game.title,
                            plays: entry.plays > 0 ? "\(entry.plays)" : "–",
                            wins: entry.winRate.map { "\(Int(($0 * 100).rounded()))%" } ?? "–",
                            time: entry.averageSeconds.map { String(format: "%.1fs", $0) } ?? "–",
                            winRate: entry.winRate
                        )
                        .padding(.vertical, 7)
                        Divider()
                    }
                }
            }
            .scrollIndicators(.hidden)
        }
        .padding(12)
        .card()
    }

    private func row(game: MiniGameID? = nil, name: String, plays: String, wins: String, time: String,
                     winRate: Double? = nil, isHeader: Bool = false) -> some View {
        HStack(spacing: 8) {
            if let game {
                Image(systemName: game.symbol)
                    .font(.caption.weight(.bold))
                    .foregroundStyle(.white)
                    .frame(width: 26, height: 26)
                    .background(RoundedRectangle(cornerRadius: 7, style: .continuous).fill(Theme.accent))
            } else if isHeader {
                Color.clear.frame(width: 26, height: 1)
            }
            Text(name)
                .frame(maxWidth: .infinity, alignment: .leading)
                .lineLimit(1)
                .minimumScaleFactor(0.8)
            Text(plays).frame(width: 44, alignment: .trailing)
            Text(wins)
                .foregroundStyle(isHeader ? Theme.mutedInk : winColor(winRate))
                .frame(width: 48, alignment: .trailing)
            Text(time).frame(width: 52, alignment: .trailing)
        }
        .font(isHeader ? .caption.weight(.semibold) : .subheadline.monospacedDigit())
        .foregroundStyle(isHeader ? Theme.mutedInk : Theme.ink)
    }

    private func winColor(_ rate: Double?) -> Color {
        guard let rate else { return Theme.mutedInk }
        switch rate {
        case 0.7...: return Theme.success
        case 0.4..<0.7: return Theme.warning
        default: return Theme.failure
        }
    }
}
