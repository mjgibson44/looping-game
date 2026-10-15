import SwiftUI

struct HomeView: View {
    let onPlay: () -> Void
    let onPractice: () -> Void

    @State private var stats: [MiniGameID: GameStats] = GameStatsStore.all()

    var body: some View {
        VStack(spacing: 16) {
            HStack(spacing: 12) {
                Image(systemName: "timer")
                    .font(.system(size: 40, weight: .bold))
                    .foregroundStyle(Theme.accent)
                VStack(alignment: .leading, spacing: 2) {
                    Text("Looping")
                        .font(.system(size: 36, weight: .heavy, design: .rounded))
                    Text("Best: \(HighScoreStore.best)")
                        .font(.headline)
                        .foregroundStyle(Theme.mutedInk)
                }
                Spacer()
            }
            .padding(.top, 8)

            statsTable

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
        .padding(.horizontal, 24)
        .padding(.bottom, 16)
        .onAppear { stats = GameStatsStore.all() }
    }

    /// One row per game: plays, win rate and average time, from real runs.
    private var statsTable: some View {
        VStack(spacing: 0) {
            row(name: "Game", plays: "Plays", wins: "Won", time: "Avg", isHeader: true)
                .padding(.bottom, 6)
            Divider()
            ScrollView {
                VStack(spacing: 0) {
                    ForEach(MiniGameRegistry.all) { game in
                        let entry = stats[game.id] ?? GameStats()
                        row(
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
        .background(RoundedRectangle(cornerRadius: Theme.cornerRadius).fill(Theme.surface))
    }

    private func row(name: String, plays: String, wins: String, time: String,
                     winRate: Double? = nil, isHeader: Bool = false) -> some View {
        HStack(spacing: 8) {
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
