import Charts
import SwiftUI

struct HomeView: View {
    let onPlay: (RunMode) -> Void
    let onDuel: (DuelConnection, DuelSettings) -> Void
    let onPractice: () -> Void

    @State private var stats: [MiniGameID: GameStats] = GameStatsStore.all()
    @State private var soundOn = Sound.isEnabled
    @State private var runLog = RunLogStore.load()
    @State private var lastMode = RunModeStore.last.normalized
    @State private var showsLeaderboard = false
    @State private var showsSetup = false
    @State private var showsDuelSetup = false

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
                    Label("Best \(HighScoreStore.best(for: lastMode))", systemImage: "flame.fill")
                        .font(.system(.headline, design: .rounded).weight(.bold))
                        .foregroundStyle(Theme.warning)
                    Text(lastMode.title)
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(Theme.mutedInk)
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

            HStack(spacing: 12) {
                playButton("Play Solo", systemImage: "play.fill", tint: Theme.accent) { showsSetup = true }
                playButton("Duel", systemImage: "person.2.fill", tint: Theme.ink) { showsDuelSetup = true }
                    .frame(maxWidth: 140)
            }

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
            lastMode = RunModeStore.last.normalized
        }
        .sheet(isPresented: $showsLeaderboard) { LeaderboardView(mode: lastMode) }
        .sheet(isPresented: $showsDuelSetup) {
            DuelSetupView { connection, settings in
                showsDuelSetup = false
                onDuel(connection, settings)
            }
        }
        .sheet(isPresented: $showsSetup) {
            RunSetupView { mode in
                showsSetup = false
                onPlay(mode)
            }
        }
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
                    .foregroundStyle(run.score == HighScoreStore.best(for: run.runMode) ? Theme.warning : Theme.accent)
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

    private func playButton(_ title: String, systemImage: String, tint: Color, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Label(title, systemImage: systemImage)
                .font(.system(.title2, design: .rounded).weight(.heavy))
                .foregroundStyle(Theme.background)
                .lineLimit(1)
                .minimumScaleFactor(0.8)
                .frame(maxWidth: .infinity, minHeight: 60)
                .background(RoundedRectangle(cornerRadius: Theme.cornerRadius, style: .continuous).fill(tint))
        }
        .buttonStyle(.plain)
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

    /// A pack's games, best win rate first; games not played yet go last, in registry order.
    private func games(in pack: GamePack) -> [MiniGameDescriptor] {
        let order = Dictionary(uniqueKeysWithValues: MiniGameRegistry.all.enumerated().map { ($1.id, $0) })
        return MiniGameRegistry.all.filter { $0.id.pack == pack }.sorted { a, b in
            let rateA = stats[a.id]?.winRate ?? -1
            let rateB = stats[b.id]?.winRate ?? -1
            if rateA != rateB { return rateA > rateB }
            let playsA = stats[a.id]?.plays ?? 0
            let playsB = stats[b.id]?.plays ?? 0
            if playsA != playsB { return playsA > playsB }
            return order[a.id, default: 0] < order[b.id, default: 0]
        }
    }

    /// Plays, win rate and average time from real runs: a row per pack with its games' totals, then
    /// a row per game.
    private var statsTable: some View {
        VStack(spacing: 0) {
            row(name: "Game", plays: "Plays", wins: "Won", time: "Avg", isHeader: true)
                .padding(.bottom, 6)
            Divider()
            ScrollView {
                LazyVStack(spacing: 0, pinnedViews: .sectionHeaders) {
                    ForEach(GamePack.groups) { pack in
                        Section {
                            ForEach(games(in: pack)) { game in
                                row(symbol: game.id.symbol, name: game.title, stats: stats[game.id] ?? GameStats())
                                    .padding(.vertical, 7)
                                Divider()
                            }
                        } header: {
                            VStack(spacing: 0) {
                                row(symbol: pack.symbol, name: pack.title,
                                    stats: GameStats.total(pack.games.compactMap { stats[$0] }), isPack: true)
                                    .padding(.vertical, 8)
                                Divider()
                            }
                            .background(Theme.surface)
                        }
                    }
                }
            }
            .scrollIndicators(.hidden)
        }
        .padding(12)
        .card()
    }

    private func row(symbol: String, name: String, stats entry: GameStats, isPack: Bool = false) -> some View {
        row(
            symbol: symbol,
            name: name,
            plays: entry.plays > 0 ? "\(entry.plays)" : "–",
            wins: entry.winRate.map { "\(Int(($0 * 100).rounded()))%" } ?? "–",
            time: entry.averageSeconds.map { String(format: "%.1fs", $0) } ?? "–",
            winRate: entry.winRate,
            isPack: isPack
        )
    }

    private func row(symbol: String? = nil, name: String, plays: String, wins: String, time: String,
                     winRate: Double? = nil, isHeader: Bool = false, isPack: Bool = false) -> some View {
        HStack(spacing: 8) {
            if let symbol {
                Image(systemName: symbol)
                    .font(.caption.weight(.bold))
                    .foregroundStyle(isPack ? Theme.background : .white)
                    .frame(width: 26, height: 26)
                    .background(RoundedRectangle(cornerRadius: 7, style: .continuous).fill(isPack ? Theme.ink : Theme.accent))
            } else if isHeader {
                Color.clear.frame(width: 26, height: 1)
            }
            Text(name)
                .fontWeight(isPack ? .heavy : nil)
                .frame(maxWidth: .infinity, alignment: .leading)
                .lineLimit(1)
                .minimumScaleFactor(0.8)
            Text(plays).frame(width: 44, alignment: .trailing)
            Text(wins)
                .foregroundStyle(isHeader ? Theme.mutedInk : winColor(winRate))
                .frame(width: 48, alignment: .trailing)
            Text(time).frame(width: 52, alignment: .trailing)
        }
        .font(isHeader ? .caption.weight(.semibold) : .subheadline.monospacedDigit().weight(isPack ? .bold : .regular))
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
