import Charts
import SwiftUI

/// Runs played, a bar per recent run, and every game's plays, win rate and average time.
struct StatsView: View {
    @Environment(\.dismiss) private var dismiss
    @State private var stats: [MiniGameID: GameStats] = GameStatsStore.all()
    @State private var runLog = RunLogStore.load()

    var body: some View {
        VStack(spacing: 16) {
            HStack {
                Text("Stats")
                    .font(.system(.largeTitle, design: .rounded).weight(.heavy))
                Spacer()
                CloseButton { dismiss() }
            }
            if runLog.totalRuns > 0 { runsCard }
            statsTable
        }
        .foregroundStyle(Theme.ink)
        .padding(.horizontal, 24)
        .padding(.top, 24)
        .presentationBackground(Theme.background)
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
                    .foregroundStyle(run.score == HighScoreStore.best(for: run.runMode) ? Theme.highlight : Theme.ink)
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

    /// Every game, best win rate first; games not played yet go last, in registry order.
    private var games: [MiniGameDescriptor] {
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

    /// Plays, win rate and average time from real runs: a row with every game's totals, then a row
    /// per game.
    private var statsTable: some View {
        VStack(spacing: 0) {
            row(name: "Game", plays: "Plays", wins: "Won", time: "Avg", isHeader: true)
                .padding(.bottom, 6)
            Divider()
            ScrollView {
                LazyVStack(spacing: 0, pinnedViews: .sectionHeaders) {
                    Section {
                        ForEach(games) { game in
                            row(symbol: game.id.symbol, name: game.title, stats: stats[game.id] ?? GameStats())
                                .padding(.vertical, 7)
                            Divider()
                        }
                    } header: {
                        VStack(spacing: 0) {
                            row(symbol: "square.grid.2x2.fill", name: "All games",
                                stats: GameStats.total(stats.values), isTotal: true)
                                .padding(.vertical, 8)
                            Divider()
                        }
                        .background(Theme.surface)
                    }
                }
            }
            .scrollIndicators(.hidden)
        }
        .padding(12)
        .card()
    }

    private func row(symbol: String, name: String, stats entry: GameStats, isTotal: Bool = false) -> some View {
        row(
            symbol: symbol,
            name: name,
            plays: entry.plays > 0 ? "\(entry.plays)" : "–",
            wins: entry.winRate.map { "\(Int(($0 * 100).rounded()))%" } ?? "–",
            time: entry.averageSeconds.map { String(format: "%.1fs", $0) } ?? "–",
            winRate: entry.winRate,
            isTotal: isTotal
        )
    }

    private func row(symbol: String? = nil, name: String, plays: String, wins: String, time: String,
                     winRate: Double? = nil, isHeader: Bool = false, isTotal: Bool = false) -> some View {
        HStack(spacing: 8) {
            if let symbol {
                Image(systemName: symbol)
                    .font(.subheadline.weight(.bold))
                    .foregroundStyle(Theme.ink)
                    .frame(width: 26, height: 26)
            } else if isHeader {
                Color.clear.frame(width: 26, height: 1)
            }
            Text(name)
                .fontWeight(isTotal ? .heavy : nil)
                .frame(maxWidth: .infinity, alignment: .leading)
                .lineLimit(1)
                .minimumScaleFactor(0.8)
            Text(plays).frame(width: 44, alignment: .trailing)
            Text(wins)
                .foregroundStyle(isHeader ? Theme.mutedInk : winColor(winRate))
                .frame(width: 48, alignment: .trailing)
            Text(time).frame(width: 52, alignment: .trailing)
        }
        .font(isHeader ? .caption.weight(.semibold) : .subheadline.monospacedDigit().weight(isTotal ? .bold : .regular))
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
