import SwiftUI

/// A match on the TV: the next game's name, then everyone's game side by side, then the scores.
struct TVMatchView: View {
    let host: TVHost

    var body: some View {
        switch host.phase {
        case .intro: intro
        case .playing: lanes
        case .results:
            if host.royale != nil {
                TVRoyaleBoard(host: host)
            } else {
                TVStandingsView(host: host, title: progressTitle, isFinal: false)
            }
        case .finished: TVStandingsView(host: host, title: host.winnerTitle, isFinal: true)
        }
    }

    /// "Game 4 of 15", or in Royale "Round 2 · Game 1 of 3".
    private var progressTitle: String {
        if let royale = host.royale {
            let game = min(royale.gamesInRound + (host.phase == .results ? 0 : 1), royale.gamesPerRound)
            return "Round \(royale.round) · Game \(max(1, game)) of \(royale.gamesPerRound)"
        }
        return "Game \(host.round + 1) of \(host.settings.length.games)"
    }

    private var intro: some View {
        VStack(spacing: 40) {
            Text("\(progressTitle)  ·  Tier \(host.tier.rawValue)")
                .font(.system(size: 40, weight: .bold, design: .rounded))
                .foregroundStyle(Theme.mutedInk)
            Image(systemName: host.gameID.symbol)
                .font(.system(size: 160, weight: .bold))
                .foregroundStyle(Theme.accent)
            Text(host.descriptor.title)
                .font(.system(size: 110, weight: .heavy, design: .rounded))
            if host.plannedGames != nil,
               PartyRules.lateMultiplier(index: host.round, length: host.settings.length) > 1 {
                Text("Double points")
                    .font(.system(size: 44, weight: .heavy, design: .rounded))
                    .foregroundStyle(Theme.warning)
            }
        }
    }

    /// Up to 4 players in a row; 5 to 8 in two rows.
    private var lanes: some View {
        let players = host.playing
        let rows = players.count > 4 ? 2 : 1
        let perRow = max(1, Int((Double(players.count) / Double(rows)).rounded(.up)))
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
            // Keeps the focus engine off the game's own buttons: the remote reaches them through the panel.
            .disabled(true)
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

/// The scores between games and at the end: everyone's totals, and in Teams the two teams'.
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
            if host.settings.format == .teams {
                HStack(spacing: 40) {
                    teamCard(.left)
                    teamCard(.right)
                }
                .frame(maxWidth: 1100)
            }
            VStack(spacing: 14) {
                ForEach(Array(host.standings.enumerated()), id: \.element.id) { place, player in
                    TVBoardRow(place: place + 1, player: player,
                               detail: host.settings.format == .teams ? host.team(of: player).title : nil,
                               gain: isFinal ? 0 : player.roundPoints, total: player.score)
                }
            }
            .frame(maxWidth: 1100)
            if isFinal {
                Label("Press Play on the remote, or Start on a phone, to go again", systemImage: "playpause.fill")
                    .font(.system(size: 34, weight: .heavy, design: .rounded))
                    .foregroundStyle(Theme.accent)
            } else {
                Text(host.settings.format == .teams
                     ? "A game adds each team's average. The last third counts double."
                     : "Up to 100 a game for winning, and winning well. The last third counts double.")
                    .font(.system(size: 30, weight: .semibold, design: .rounded))
                    .foregroundStyle(Theme.mutedInk)
            }
        }
        .padding(50)
    }

    private func teamCard(_ team: PartyTeam) -> some View {
        let leading = host.leadingTeam == team
        return VStack(spacing: 8) {
            Text(team.title)
                .font(.system(size: 40, weight: .heavy, design: .rounded))
            Text("\(host.teamTotal(team))")
                .font(.system(size: 90, weight: .heavy, design: .rounded))
                .monospacedDigit()
            if !isFinal {
                Text("+\(host.teamGamePoints(team))")
                    .font(.system(size: 34, weight: .heavy, design: .rounded))
                    .foregroundStyle(leading ? Theme.background : Theme.accent)
            }
        }
        .foregroundStyle(leading ? Theme.background : Theme.ink)
        .frame(maxWidth: .infinity)
        .padding(.vertical, 24)
        .background(RoundedRectangle(cornerRadius: 28, style: .continuous)
            .fill(leading ? Theme.accent : Theme.surface))
    }
}

/// One line of a scoreboard.
struct TVBoardRow: View {
    let place: Int
    let player: TVPlayer
    var detail: String?
    var gain = 0
    let total: Int
    var isOut = false

    var body: some View {
        HStack(spacing: 24) {
            Text("\(place)")
                .font(.system(size: 36, weight: .heavy, design: .rounded))
                .foregroundStyle(Theme.mutedInk)
                .frame(width: 60)
            Circle().fill(player.color).frame(width: 32, height: 32)
            Text(player.name)
                .font(.system(size: 38, weight: .bold, design: .rounded))
                .strikethrough(isOut)
            if let detail {
                Text(detail)
                    .font(.system(size: 28, weight: .semibold, design: .rounded))
                    .foregroundStyle(Theme.mutedInk)
            }
            Spacer()
            if gain > 0 {
                Text("+\(gain)")
                    .font(.system(size: 34, weight: .heavy, design: .rounded))
                    .foregroundStyle(Theme.accent)
            }
            Text("\(total)")
                .font(.system(size: 42, weight: .heavy, design: .rounded))
                .monospacedDigit()
                .frame(width: 120, alignment: .trailing)
        }
        .padding(.horizontal, 30)
        .frame(height: 70)
        .background(RoundedRectangle(cornerRadius: 20, style: .continuous).fill(Theme.surface))
        .opacity(isOut ? 0.5 : 1)
    }
}

/// Royale between games: this round's points for everyone still in, and at a round's end who went out.
struct TVRoyaleBoard: View {
    let host: TVHost

    var body: some View {
        let royale = host.royale
        let ended = royale?.roundJustEnded == true
        VStack(spacing: 28) {
            Text(ended ? "End of round \(lastRound)" : "Round \(royale?.round ?? 1) · Game \(royale?.gamesInRound ?? 0) of \(royale?.gamesPerRound ?? 0)")
                .font(.system(size: 64, weight: .heavy, design: .rounded))
            VStack(spacing: 14) {
                ForEach(Array(rows.enumerated()), id: \.element.id) { place, row in
                    TVBoardRow(place: place + 1, player: row.player,
                               detail: row.isOut ? "Out" : nil,
                               gain: row.player.roundPoints, total: row.points, isOut: row.isOut)
                }
            }
            .frame(maxWidth: 1100)
            Text(ended
                 ? "The bottom \(host.settings.format == .royaleDuos ? "team goes" : "2 go") out. A tie goes to total points, then the quicker. Next round is a tier harder."
                 : "Round points so far. The bottom of the round goes out.")
                .font(.system(size: 30, weight: .semibold, design: .rounded))
                .foregroundStyle(Theme.mutedInk)
        }
        .padding(50)
    }

    private var lastRound: Int {
        guard let royale = host.royale else { return 1 }
        return royale.isOver ? royale.round : royale.round - 1
    }

    /// The round's table: at its end, as it finished, with who went out; during it, the points so far.
    private struct Row: Identifiable {
        let player: TVPlayer
        let points: Int
        let isOut: Bool
        var id: UUID { player.id }
    }

    private var rows: [Row] {
        guard let royale = host.royale else { return [] }
        if royale.roundJustEnded {
            var rows: [Row] = []
            for line in royale.lastRound {
                let members = royale.entry(line.id)?.members ?? []
                for player in host.players where members.contains(player.key) {
                    rows.append(Row(player: player, points: line.points, isOut: line.isOut))
                }
            }
            return rows
        }
        return host.standings.filter { royale.plays($0.key) }.map { player in
            Row(player: player, points: royale.entry(of: player.key)?.roundPoints ?? 0, isOut: false)
        }
    }
}
