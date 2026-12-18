import SwiftUI

/// A match on the TV: the next game's name, then everyone's game side by side, then the scores.
struct TVMatchView: View {
    let host: TVHost

    var body: some View {
        switch host.phase {
        case .intro: intro
        case .playing: lanes
        case .results: TVStandingsView(host: host, title: "After round \(host.round + 1) of \(TVHost.roundCount)", isFinal: false)
        case .finished: TVStandingsView(host: host, title: "\(host.standings.first?.name ?? "") wins!", isFinal: true)
        }
    }

    private var intro: some View {
        VStack(spacing: 40) {
            Text("Round \(host.round + 1) of \(TVHost.roundCount)  ·  Tier \(host.tier.rawValue)")
                .font(.system(size: 40, weight: .bold, design: .rounded))
                .foregroundStyle(Theme.mutedInk)
            Image(systemName: host.gameID.symbol)
                .font(.system(size: 160, weight: .bold))
                .foregroundStyle(Theme.accent)
            Text(host.descriptor.title)
                .font(.system(size: 110, weight: .heavy, design: .rounded))
        }
    }

    /// Up to 4 players in a row; 5 to 8 in two rows.
    private var lanes: some View {
        let players = host.players
        let rows = players.count > 4 ? 2 : 1
        let perRow = Int((Double(players.count) / Double(rows)).rounded(.up))
        return VStack(spacing: 24) {
            ForEach(0..<rows, id: \.self) { row in
                HStack(spacing: 24) {
                    ForEach(players.dropFirst(row * perRow).prefix(perRow)) { player in
                        TVLaneView(host: host, player: player)
                    }
                }
            }
        }
        .padding(.horizontal, 40)
        .padding(.vertical, 30)
    }
}

/// One player's game, drawn at phone proportions and scaled to fit their part of the screen.
struct TVLaneView: View {
    let host: TVHost
    let player: TVPlayer

    /// The size the game is laid out at before it's scaled. tvOS text is bigger than the iPhone's, so
    /// this is a phone screen scaled up by about the same amount.
    private static let canvas = CGSize(width: 560, height: 1040)

    var body: some View {
        VStack(spacing: 12) {
            HStack(spacing: 14) {
                Circle().fill(player.color).frame(width: 28, height: 28)
                Text(player.name)
                    .font(.system(size: 34, weight: .heavy, design: .rounded))
                    .lineLimit(1)
                Spacer()
                Text("\(player.score)")
                    .font(.system(size: 34, weight: .heavy, design: .rounded))
                    .monospacedDigit()
            }
            .padding(.horizontal, 16)
            .frame(height: 56)
            .background(RoundedRectangle(cornerRadius: 16, style: .continuous).fill(player.color.opacity(0.25)))

            GeometryReader { proxy in
                let scale = min(proxy.size.width / Self.canvas.width, proxy.size.height / Self.canvas.height)
                game
                    .frame(width: Self.canvas.width, height: Self.canvas.height)
                    .scaleEffect(scale)
                    .frame(width: proxy.size.width, height: proxy.size.height)
            }
            .overlay { resultOverlay }
        }
    }

    private var game: some View {
        host.descriptor.makeView(host.context(for: player))
            .id("\(host.round)-\(player.id)")
            .environment(\.remotePanel, player.panel)
            .environment(\.gameLoopPaused, host.isReady || host.results[player.id] != nil)
            .allowsHitTesting(false)
    }

    @ViewBuilder
    private var resultOverlay: some View {
        if host.isReady {
            Text("Ready")
                .font(.system(size: 64, weight: .heavy, design: .rounded))
                .padding(.horizontal, 40)
                .padding(.vertical, 16)
                .background(Capsule().fill(Theme.background.opacity(0.9)))
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        } else if let result = host.results[player.id] {
            VStack(spacing: 12) {
                Image(systemName: result.result == .success ? "checkmark.circle.fill" : "xmark.circle.fill")
                    .font(.system(size: 110, weight: .bold))
                    .foregroundStyle(result.result == .success ? Theme.success : Theme.failure)
                Text(result.result == .success ? String(format: "%.1fs", result.seconds) : "Out")
                    .font(.system(size: 48, weight: .heavy, design: .rounded))
                    .monospacedDigit()
            }
            .padding(40)
            .background(RoundedRectangle(cornerRadius: 30, style: .continuous).fill(Theme.background.opacity(0.85)))
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }
}

/// The scores between rounds and at the end.
struct TVStandingsView: View {
    let host: TVHost
    let title: String
    let isFinal: Bool

    var body: some View {
        VStack(spacing: 30) {
            if isFinal {
                BrandMark()
                    .frame(width: 300, height: 180)
            }
            Text(title)
                .font(.system(size: 72, weight: .heavy, design: .rounded))
            VStack(spacing: 16) {
                ForEach(Array(host.standings.enumerated()), id: \.element.id) { place, player in
                    HStack(spacing: 24) {
                        Text("\(place + 1)")
                            .font(.system(size: 40, weight: .heavy, design: .rounded))
                            .foregroundStyle(Theme.mutedInk)
                            .frame(width: 60)
                        Circle().fill(player.color).frame(width: 34, height: 34)
                        Text(player.name)
                            .font(.system(size: 40, weight: .bold, design: .rounded))
                        Spacer()
                        if !isFinal, player.roundPoints > 0 {
                            Text("+\(player.roundPoints)")
                                .font(.system(size: 36, weight: .heavy, design: .rounded))
                                .foregroundStyle(Theme.accent)
                        }
                        Text("\(player.score)")
                            .font(.system(size: 44, weight: .heavy, design: .rounded))
                            .monospacedDigit()
                            .frame(width: 110, alignment: .trailing)
                    }
                    .padding(.horizontal, 30)
                    .frame(height: 76)
                    .background(RoundedRectangle(cornerRadius: 20, style: .continuous).fill(Theme.surface))
                }
            }
            .frame(maxWidth: 1100)
            if isFinal {
                Label("Press Play on the remote, or Start on a phone, to go again", systemImage: "playpause.fill")
                    .font(.system(size: 34, weight: .heavy, design: .rounded))
                    .foregroundStyle(Theme.accent)
            } else {
                Text("A win scores 2. The quickest win scores 1 more.")
                    .font(.system(size: 30, weight: .semibold, design: .rounded))
                    .foregroundStyle(Theme.mutedInk)
            }
        }
        .padding(60)
    }
}
