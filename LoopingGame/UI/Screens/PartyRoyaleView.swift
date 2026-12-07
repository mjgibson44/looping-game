import SwiftUI

// Royale's screens between games: the round's table, which fills in as players finish, with a line
// above the places that go out. After a round's last game the bottom of the table turns red.

enum RoyaleText {
    /// The top bar's line: "Round 2 · Game 1 of 3 · Tier 2".
    static func caption(_ session: PartySession) -> String {
        guard session.stage != .results else { return "Final standings" }
        guard let state = session.royale, session.stage != .intro else { return session.settings.format.shortTitle }
        var isBoard = false
        if case .board = session.stage { isBoard = true }
        if isBoard, state.roundJustEnded {
            // Once a round ends the state has already moved on to the next, unless the match is over.
            return "Round \(state.isOver ? state.round : state.round - 1)"
        }
        var parts = ["Round \(state.round)",
                     "Game \(isBoard ? state.gamesInRound : state.gamesInRound + 1) of \(state.gamesPerRound)"]
        if session.phase == .countdown || session.phase == .playing { parts.append("Tier \(session.currentTier.rawValue)") }
        return parts.joined(separator: " · ")
    }

    /// "You", "Sam", or in duos "Your team", "Team B".
    static func name(_ entry: RoyaleState.Entry, _ state: RoyaleState, _ session: PartySession) -> String {
        if state.isDuos { return entry.members.contains(session.me) ? "Your team" : DuelsRules.teamName(entry.id) }
        guard let player = entry.members.first else { return "Player" }
        return player == session.me ? "You" : session.name(of: player)
    }

    /// Duos: "You, Sam".
    static func members(_ entry: RoyaleState.Entry, _ state: RoyaleState, _ session: PartySession) -> String? {
        guard state.isDuos else { return nil }
        return entry.members.map { $0 == session.me ? "You" : session.name(of: $0) }.joined(separator: ", ")
    }

    static func cutLine(_ cut: Int, isDuos: Bool) -> String {
        if isDuos { return cut == 1 ? "Bottom team goes out" : "Bottom \(cut) teams go out" }
        return cut == 1 ? "Last place goes out" : "Bottom \(cut) go out"
    }

    static func left(_ count: Int, isDuos: Bool) -> String {
        isDuos ? "\(count) teams left" : "\(count) players left"
    }
}

/// One line of the round's table.
private struct RoyaleRow: Identifiable {
    /// The entry, so a row slides to its new place when the order changes.
    let id: Int
    let name: String
    let detail: String?
    let isMine: Bool
    /// What the game on screen added, once it is in.
    let gamePoints: Int?
    let isPlaying: Bool
    /// The round's points.
    let points: Int
    /// Shown as out.
    let isOut: Bool
    /// In one of the places that go out.
    let inDanger: Bool
}

/// Royale between games: the round's table so far, or once a round is over, who goes out.
struct RoyaleBoard: View {
    let session: PartySession

    /// A finished round's table is shown this long before the bottom of it turns red.
    private static let revealDelay: TimeInterval = 2

    private var isBoard: Bool {
        if case .board = session.stage { return true }
        return false
    }

    private var gameTitle: String {
        let index = session.gameIndex
        guard let plan = session.plan, plan.games.indices.contains(index) else { return "Game \(index + 1)" }
        return MiniGameRegistry.descriptor(for: plan.games[index]).title
    }

    var body: some View {
        if let state = session.royale {
            let ended = isBoard && state.roundJustEnded
            let revealed = ended && session.stageElapsed >= Self.revealDelay
            let lines = rows(state, ended: ended, revealed: revealed)
            VStack(spacing: 14) {
                VStack(spacing: 4) {
                    Text(gameTitle)
                        .font(.system(.title2, design: .rounded).weight(.heavy))
                    Text(subtitle(state, ended: ended))
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(Theme.mutedInk)
                    if let note = spectatorNote(state) {
                        Text(note)
                            .font(.subheadline.weight(.heavy))
                            .foregroundStyle(Theme.mutedInk)
                    }
                }
                // A full party's table is taller than a small screen.
                ViewThatFits(in: .vertical) {
                    RoyaleRows(rows: lines, cutLabel: cutLabel(state, ended: ended))
                    ScrollView {
                        RoyaleRows(rows: lines, cutLabel: cutLabel(state, ended: ended))
                    }
                }
                HStack(spacing: 8) {
                    if !isBoard, !session.stillPlaying.isEmpty { ProgressView() }
                    Text(footer(state, ended: ended, revealed: revealed))
                        .font(.subheadline.weight(.heavy))
                        .foregroundStyle(session.isHolding ? Theme.failure : Theme.mutedInk)
                        .multilineTextAlignment(.center)
                }
            }
            .padding(.horizontal, 16)
        }
    }

    private func rows(_ state: RoyaleState, ended: Bool, revealed: Bool) -> [RoyaleRow] {
        let game = session.table.results(game: session.gameIndex)
        let playing = session.stillPlaying
        func row(_ entry: RoyaleState.Entry, points: Int, isOut: Bool, inDanger: Bool) -> RoyaleRow {
            let scored = entry.members.compactMap { game[$0]?.points }
            return RoyaleRow(id: entry.id, name: RoyaleText.name(entry, state, session),
                             detail: RoyaleText.members(entry, state, session),
                             isMine: entry.members.contains(session.me),
                             gamePoints: scored.isEmpty ? nil : scored.reduce(0, +),
                             isPlaying: entry.members.contains { playing.contains($0) },
                             points: points, isOut: isOut, inDanger: inDanger)
        }
        if ended {
            var result: [RoyaleRow] = []
            for line in state.lastRound {
                guard let entry = state.entry(line.id) else { continue }
                result.append(row(entry, points: line.points, isOut: revealed && line.isOut, inDanger: line.isOut))
            }
            return result
        }
        // The round so far. While a game is on, its results count as they come in.
        var live: [(entry: RoyaleState.Entry, points: Int)] = []
        for entry in state.alive {
            let extra = isBoard ? 0 : entry.members.reduce(0) { $0 + (game[$1]?.points ?? 0) }
            live.append((entry, entry.roundPoints + extra))
        }
        live.sort { a, b in
            if a.points != b.points { return a.points > b.points }
            if a.entry.totalPoints != b.entry.totalPoints { return a.entry.totalPoints > b.entry.totalPoints }
            return a.entry.id < b.entry.id
        }
        let safe = live.count - state.cut
        var result: [RoyaleRow] = []
        for (place, item) in live.enumerated() {
            result.append(row(item.entry, points: item.points, isOut: false, inDanger: place >= safe))
        }
        return result
    }

    private func cutLabel(_ state: RoyaleState, ended: Bool) -> String {
        let cut = ended ? state.lastRound.filter(\.isOut).count : state.cut
        return RoyaleText.cutLine(cut, isDuos: state.isDuos)
    }

    private func subtitle(_ state: RoyaleState, ended: Bool) -> String {
        if ended { return "Round \(state.isOver ? state.round : state.round - 1) is over" }
        return "Round \(state.round) · Game \(isBoard ? state.gamesInRound : state.gamesInRound + 1) of \(state.gamesPerRound)"
    }

    private func spectatorNote(_ state: RoyaleState) -> String? {
        guard session.phase == .waiting else { return nil }
        guard let entry = state.entry(of: session.me) else { return "You're in from the next match" }
        if !entry.isAlive { return state.isDuos ? "Your team is out. Watch the rest" : "You're out. Watch the rest" }
        return "You're in for the next game"
    }

    private func footer(_ state: RoyaleState, ended: Bool, revealed: Bool) -> String {
        if !isBoard {
            let left = session.stillPlaying.count
            return left > 0 ? "\(left == 1 ? "1 player" : "\(left) players") still playing" : "Everyone's in"
        }
        if session.isHolding { return "Waiting for players to come back" }
        if !ended { return "Next: game \(state.gamesInRound + 1) of \(state.gamesPerRound)" }
        if !revealed { return "Who goes out?" }
        if let winner = state.winner {
            if winner.members.contains(session.me) { return state.isDuos ? "Your team wins!" : "You win!" }
            return "\(RoyaleText.name(winner, state, session)) wins"
        }
        return "Round \(state.round) next · Tier \(state.tier.rawValue) · \(RoyaleText.left(state.alive.count, isDuos: state.isDuos))"
    }
}

/// The table: place, name, what the game added and the round's points, with a line above the
/// places that go out.
private struct RoyaleRows: View {
    let rows: [RoyaleRow]
    let cutLabel: String

    var body: some View {
        let firstDanger = rows.firstIndex { $0.inDanger }
        VStack(spacing: 0) {
            ForEach(Array(rows.enumerated()), id: \.element.id) { place, row in
                VStack(spacing: 0) {
                    if place == firstDanger, place > 0 {
                        cutLine
                    } else if place > 0 {
                        Divider().padding(.leading, 44)
                    }
                    line(row, place: place + 1)
                }
            }
        }
        .background(Theme.surface)
        .clipShape(RoundedRectangle(cornerRadius: Theme.cornerRadius, style: .continuous))
        .animation(.spring(response: 0.4, dampingFraction: 0.8), value: rows.map(\.id))
        .animation(.easeOut(duration: 0.3), value: rows.map(\.isOut))
    }

    private var cutLine: some View {
        HStack(spacing: 8) {
            Rectangle().fill(Theme.failure).frame(height: 1.5)
            Text(cutLabel)
                .font(.caption2.weight(.heavy))
                .foregroundStyle(Theme.failure)
                .fixedSize()
            Rectangle().fill(Theme.failure).frame(height: 1.5)
        }
        .padding(.horizontal, 12)
        .frame(height: 18)
    }

    private func line(_ row: RoyaleRow, place: Int) -> some View {
        HStack(spacing: 8) {
            Text("\(place)")
                .font(.system(.headline, design: .rounded).weight(.heavy).monospacedDigit())
                .foregroundStyle(row.isOut ? Color.white : Theme.mutedInk)
                .frame(width: 28, alignment: .trailing)
            VStack(alignment: .leading, spacing: 0) {
                Text(row.name)
                    .font(.body.weight(row.isMine ? .heavy : .medium))
                    .foregroundStyle(row.isOut ? Color.white : row.isMine ? Theme.accent : Theme.ink)
                    .lineLimit(1)
                if let detail = row.detail {
                    Text(detail)
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(row.isOut ? Color.white : Theme.mutedInk)
                        .lineLimit(1)
                }
            }
            Spacer(minLength: 4)
            if row.isOut {
                Text("Out")
                    .font(.caption.weight(.heavy))
                    .foregroundStyle(Color.white)
            } else if let gamePoints = row.gamePoints {
                Text("+\(gamePoints)")
                    .font(.subheadline.weight(.semibold).monospacedDigit())
                    .foregroundStyle(Theme.mutedInk)
                    .transition(.scale(scale: 0.5).combined(with: .opacity))
            } else if row.isPlaying {
                Text("Playing")
                    .font(.caption.weight(.heavy))
                    .foregroundStyle(Theme.accent)
            }
            Text("\(row.points)")
                .font(.system(.headline, design: .rounded).weight(.heavy).monospacedDigit())
                .foregroundStyle(row.isOut ? Color.white : Theme.ink)
                .contentTransition(.numericText(value: Double(row.points)))
                .frame(minWidth: 52, alignment: .trailing)
        }
        .padding(.horizontal, 12)
        .frame(minHeight: row.detail == nil ? 40 : 48)
        .background(row.isOut ? Theme.failure : Color.clear)
        .animation(.spring, value: row.points)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(place). \(row.name), \(row.points) points\(row.isOut ? ", out" : "")")
    }
}

/// The results screen's table: everyone in finishing order and the round that put them out.
struct RoyaleTable: View {
    let session: PartySession
    let state: RoyaleState

    var body: some View {
        VStack(spacing: 0) {
            ForEach(Array(state.ranking.enumerated()), id: \.element.id) { index, entry in
                if index > 0 { Divider().padding(.leading, 44) }
                row(entry, place: index + 1)
            }
        }
        .background(Theme.surface, in: RoundedRectangle(cornerRadius: Theme.cornerRadius))
    }

    private func row(_ entry: RoyaleState.Entry, place: Int) -> some View {
        let isMine = entry.members.contains(session.me)
        return HStack(spacing: 8) {
            Text("\(place)")
                .font(.system(.headline, design: .rounded).weight(.heavy).monospacedDigit())
                .foregroundStyle(place <= 3 ? Theme.warning : Theme.mutedInk)
                .frame(width: 28, alignment: .trailing)
            VStack(alignment: .leading, spacing: 0) {
                Text(RoyaleText.name(entry, state, session))
                    .font(.body.weight(isMine ? .heavy : .medium))
                    .foregroundStyle(isMine ? Theme.accent : Theme.ink)
                    .lineLimit(1)
                if let detail = RoyaleText.members(entry, state, session) {
                    Text(detail)
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(Theme.mutedInk)
                        .lineLimit(1)
                }
            }
            Spacer(minLength: 4)
            Text(entry.outIn.map { "Out in round \($0)" } ?? "Winner")
                .font(.caption.weight(.heavy))
                .foregroundStyle(entry.isAlive ? Theme.accent : Theme.mutedInk)
            Text("\(entry.totalPoints)")
                .font(.system(.headline, design: .rounded).weight(.heavy).monospacedDigit())
                .frame(minWidth: 52, alignment: .trailing)
        }
        .padding(.horizontal, 12)
        .frame(minHeight: state.isDuos ? 48 : 40)
        .accessibilityElement(children: .combine)
    }
}
