import SwiftUI

// Multi-duel's screens between games. While a game is on they show who is still playing without
// giving anything away; once everyone is in, the names turn green or red one at a time, then the
// verdict, and after a round's last game the damage and every team's health.

enum DuelsText {
    /// The top bar's line: "Warmup 3 of 6 · Tier 2", "Round 4 · Game 2 · Tier 5".
    static func caption(_ session: PartySession) -> String {
        guard session.stage != .results else { return "Final standings" }
        guard let state = session.duels, session.stage != .intro else { return "Multi-duel" }
        var isBoard = false
        if case .board = session.stage { isBoard = true }
        let isPlaying = session.phase == .countdown || session.phase == .playing
        var parts: [String] = []
        if state.inWarmup || (isBoard && state.warmupJustEnded) {
            parts.append("Warmup \(isBoard ? state.warmupPlayed : state.warmupPlayed + 1) of \(DuelsRules.warmupGames)")
        } else if isBoard {
            // Once a round ends the state has already moved on to the next, unless the match is over.
            parts.append("Round \(state.roundJustEnded && !state.isOver ? state.round - 1 : state.round)")
        } else {
            parts.append("Round \(state.round)")
            parts.append("Game \(state.gameInRound)")
        }
        if isPlaying { parts.append("Tier \(session.currentTier.rawValue)") }
        return parts.joined(separator: " · ")
    }
}

/// What a name shows.
private enum DuelMark {
    /// Still on the game.
    case playing
    /// Finished; how it went is not shown yet.
    case done
    /// Not in this game (away, or dropped).
    case out
    case won
    case lost
}

/// One player's name, which turns green or red when the result is revealed.
private struct DuelName: View {
    let name: String
    let isMe: Bool
    let mark: DuelMark
    /// "T4": the player's tier, shown once it is known.
    var tier: Int?

    private var fill: Color {
        switch mark {
        case .won: .green
        case .lost: Theme.failure
        case .playing, .done, .out: Theme.surface
        }
    }

    private var isRevealed: Bool { mark == .won || mark == .lost }

    var body: some View {
        HStack(spacing: 6) {
            Text(isMe ? "You" : name)
                .font(.system(.body, design: .rounded).weight(.heavy))
                .lineLimit(1)
                .minimumScaleFactor(0.7)
            Spacer(minLength: 2)
            if let tier, mark != .playing {
                Text("T\(tier)")
                    .font(.caption.weight(.heavy).monospacedDigit())
                    .opacity(0.8)
            }
            switch mark {
            case .playing:
                ProgressView().controlSize(.small)
            case .done:
                Image(systemName: "ellipsis").font(.caption.weight(.heavy))
            case .out:
                Text("Away").font(.caption2.weight(.heavy))
            case .won:
                Image(systemName: "checkmark").font(.subheadline.weight(.heavy))
            case .lost:
                Image(systemName: "xmark").font(.subheadline.weight(.heavy))
            }
        }
        .foregroundStyle(isRevealed ? Color.white : isMe ? Theme.accent : Theme.ink)
        .padding(.horizontal, 12)
        .frame(maxWidth: .infinity, minHeight: 44)
        .background(RoundedRectangle(cornerRadius: Theme.cornerRadius, style: .continuous).fill(fill))
        .scaleEffect(isRevealed ? 1 : 0.97)
        .animation(.spring(response: 0.3, dampingFraction: 0.6), value: isRevealed)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(isMe ? "You" : name), \(label)")
    }

    private var label: String {
        switch mark {
        case .playing: "still playing"
        case .done: "finished"
        case .out: "away"
        case .won: "beat the level"
        case .lost: "missed it"
        }
    }
}

/// Multi-duel between games: the warmup's names, a duel's two teams, or the health table.
struct DuelsBoard: View {
    let session: PartySession

    private var isBoard: Bool {
        if case .board = session.stage { return true }
        return false
    }

    /// Seconds since everyone was in; 0 while the game is still on.
    private var elapsed: TimeInterval { isBoard ? session.stageElapsed : 0 }

    private var me: PartyPlayerID { session.me }

    private var gameTitle: String {
        let index = session.gameIndex
        guard let plan = session.plan, plan.games.indices.contains(index) else { return "Game \(index + 1)" }
        return MiniGameRegistry.descriptor(for: plan.games[index]).title
    }

    var body: some View {
        if let state = session.duels {
            let showsTable = isBoard && elapsed >= session.config.duelRevealDuration
                && (state.warmupJustEnded || state.roundJustEnded)
            VStack(spacing: 14) {
                if showsTable {
                    // A full party's table is taller than a small screen.
                    ViewThatFits(in: .vertical) {
                        DuelsTable(session: session, state: state)
                        ScrollView {
                            DuelsTable(session: session, state: state)
                                .padding(.vertical, 12)
                        }
                    }
                    .transition(.opacity)
                } else if state.inWarmup || (isBoard && state.warmupJustEnded) {
                    warmup(state)
                } else {
                    round(state)
                }
            }
            .padding(.horizontal, 16)
            .animation(.easeOut(duration: 0.25), value: showsTable)
        }
    }

    // MARK: Warmup

    @ViewBuilder
    private func warmup(_ state: DuelsState) -> some View {
        let results = session.table.results(game: session.gameIndex)
        let playing = session.stillPlaying
        let players = session.boardPlayers
        let number = isBoard ? state.warmupPlayed : state.warmupPlayed + 1
        heading(gameTitle, "Warmup \(number) of \(DuelsRules.warmupGames) · win to go up a tier, lose to go down")
        LazyVGrid(columns: [GridItem(.flexible(), spacing: 8), GridItem(.flexible())], spacing: 8) {
            ForEach(Array(players.enumerated()), id: \.element) { position, player in
                let revealed = isBoard && elapsed >= 0.8 + 0.08 * Double(position)
                DuelName(name: session.name(of: player), isMe: player == me,
                         mark: mark(player, result: results[player], isPlaying: playing.contains(player), revealed: revealed),
                         tier: revealed ? state.tier(of: player).rawValue : nil)
            }
        }
        footer(playing.count)
    }

    // MARK: A duel

    @ViewBuilder
    private func round(_ state: DuelsState) -> some View {
        let mine = state.team(of: me)?.id
        let results = session.table.results(game: session.gameIndex)
        let playing = session.stillPlaying
        if isBoard {
            // The game just played: each duel's part of it.
            let outcomes = state.lastOutcomes
            let scores = state.roundJustEnded ? state.finishedDuels : state.duels
            if let featured = outcomes.first(where: { $0.a == mine || $0.b == mine }) ?? outcomes.first {
                let order = members(first: mine == featured.b ? featured.b : featured.a,
                                    then: mine == featured.b ? featured.a : featured.b, state)
                let verdictAt = 0.8 + 0.5 * Double(order.count) + 0.3
                let score = scores.first { $0.a == featured.a }
                heading(gameTitle, "Round \(roundNumber(state)) · Game \(score?.played ?? 1)")
                DuelCard(session: session, state: state, a: featured.a, b: featured.b,
                         winsA: elapsed >= verdictAt ? score?.winsA : nil,
                         winsB: elapsed >= verdictAt ? score?.winsB : nil) { player in
                    let position = order.firstIndex(of: player) ?? 0
                    let revealed = elapsed >= 0.8 + 0.5 * Double(position)
                    return revealed ? (featured.beat.contains(player) ? .won : .lost) : .done
                }
                Text(elapsed >= verdictAt ? verdict(featured, mine: mine, state) : " ")
                    .font(.system(.title3, design: .rounded).weight(.heavy))
                    .multilineTextAlignment(.center)
                if elapsed >= verdictAt {
                    others(outcomes.filter { $0.a != featured.a }.map { ($0.a, $0.b) }, scores: scores, state, live: false)
                }
            }
        } else {
            let open = state.duels.filter { !$0.isDecided }
            if let featured = open.first(where: { $0.a == mine || $0.b == mine }) ?? open.first ?? state.duels.first {
                heading(gameTitle, "Round \(state.round) · Game \(featured.played + 1)")
                if let note = spectatorNote(state, mine: mine) {
                    Text(note)
                        .font(.subheadline.weight(.heavy))
                        .foregroundStyle(Theme.mutedInk)
                }
                DuelCard(session: session, state: state, a: featured.a, b: featured.b,
                         winsA: featured.winsA, winsB: featured.winsB) { player in
                    mark(player, result: results[player], isPlaying: playing.contains(player), revealed: false)
                }
                others(state.duels.filter { $0.a != featured.a }.map { ($0.a, $0.b) }, scores: state.duels, state, live: true)
                footer(playing.count)
            }
        }
    }

    /// The round the last game belonged to. Once a round ends the state has already moved on to
    /// the next, unless the match is over.
    private func roundNumber(_ state: DuelsState) -> Int {
        state.roundJustEnded && !state.isOver ? state.round - 1 : state.round
    }

    private func members(first: Int, then second: Int, _ state: DuelsState) -> [PartyPlayerID] {
        (state.team(first)?.members ?? []) + (state.team(second)?.members ?? [])
    }

    private func mark(_ player: PartyPlayerID, result: PartyResult?, isPlaying: Bool, revealed: Bool) -> DuelMark {
        if revealed, let result { return result.won ? .won : .lost }
        if revealed { return isBoard ? .lost : .out }
        if result != nil { return .done }
        return isPlaying ? .playing : (isBoard ? .done : .out)
    }

    private func verdict(_ outcome: DuelsState.Outcome, mine: Int?, _ state: DuelsState) -> String {
        guard let winner = outcome.winner else { return "Dead level. Nobody takes this game" }
        // Level on players through: say that the points settled it, so it doesn't look arbitrary.
        let throughA = state.team(outcome.a)?.members.filter { outcome.beat.contains($0) }.count ?? 0
        let throughB = state.team(outcome.b)?.members.filter { outcome.beat.contains($0) }.count ?? 0
        let how = throughA == throughB ? " on points" : ""
        if winner == mine { return "Your team takes the game\(how)" }
        return "\(DuelsRules.teamName(winner)) takes the game\(how)"
    }

    private func spectatorNote(_ state: DuelsState, mine: Int?) -> String? {
        guard session.phase == .waiting else { return nil }
        guard let mine, let team = state.team(mine) else { return "You're in from the next match" }
        if !team.isAlive { return "Your team is out. Watch the rest" }
        if state.bye == mine { return "Your team sits this round out" }
        if state.duel(of: mine)?.isDecided == true { return "Your duel is settled. Waiting for the others" }
        return "You're in for the next game"
    }

    /// The round's other duels, one line each.
    @ViewBuilder
    private func others(_ pairs: [(Int, Int)], scores: [DuelsState.Duel], _ state: DuelsState, live: Bool) -> some View {
        if !pairs.isEmpty {
            VStack(spacing: 0) {
                ForEach(Array(pairs.enumerated()), id: \.offset) { index, pair in
                    if index > 0 { Divider().padding(.leading, 12) }
                    let score = scores.first { $0.a == pair.0 }
                    HStack(spacing: 8) {
                        Text(DuelsRules.teamName(pair.0))
                            .frame(maxWidth: .infinity, alignment: .leading)
                        Text("\(score?.winsA ?? 0) – \(score?.winsB ?? 0)")
                            .font(.system(.headline, design: .rounded).weight(.heavy).monospacedDigit())
                        Text(DuelsRules.teamName(pair.1))
                            .frame(maxWidth: .infinity, alignment: .trailing)
                    }
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(live && score?.isDecided == true ? Theme.mutedInk : Theme.ink)
                    .padding(.horizontal, 12)
                    .frame(minHeight: 36)
                }
            }
            .background(Theme.surface, in: RoundedRectangle(cornerRadius: Theme.cornerRadius))
        }
    }

    private func heading(_ title: String, _ subtitle: String) -> some View {
        VStack(spacing: 4) {
            Text(title)
                .font(.system(.title2, design: .rounded).weight(.heavy))
            Text(subtitle)
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(Theme.mutedInk)
                .multilineTextAlignment(.center)
        }
    }

    @ViewBuilder
    private func footer(_ playing: Int) -> some View {
        if !isBoard {
            HStack(spacing: 8) {
                if playing > 0 { ProgressView() }
                Text(playing > 0 ? "\(playing == 1 ? "1 player" : "\(playing) players") still playing" : "Everyone's in")
                    .font(.subheadline.weight(.heavy))
                    .foregroundStyle(Theme.mutedInk)
            }
        }
    }
}

/// Two teams side by side with their players' names and the duel's score between them.
private struct DuelCard: View {
    let session: PartySession
    let state: DuelsState
    let a: Int
    let b: Int
    /// Games won in the duel so far; nil hides the score (during the reveal).
    let winsA: Int?
    let winsB: Int?
    let mark: (PartyPlayerID) -> DuelMark

    var body: some View {
        let mine = state.team(of: session.me)?.id
        HStack(alignment: .top, spacing: 10) {
            column(a, isMine: mine == a)
            VStack(spacing: 2) {
                Text("\(score(winsA)) – \(score(winsB))")
                    .font(.system(.title2, design: .rounded).weight(.heavy).monospacedDigit())
                Text("best of \(DuelsRules.gamesPerRound)")
                    .font(.caption2.weight(.heavy))
                    .foregroundStyle(Theme.mutedInk)
            }
            .padding(.top, 34)
            .fixedSize()
            column(b, isMine: mine == b)
        }
    }

    private func score(_ wins: Int?) -> String {
        wins.map { "\($0)" } ?? "·"
    }

    private func column(_ id: Int, isMine: Bool) -> some View {
        let team = state.team(id)
        return VStack(spacing: 8) {
            VStack(spacing: 0) {
                Text(isMine ? "Your team" : DuelsRules.teamName(id))
                    .font(.system(.headline, design: .rounded).weight(.heavy))
                    .foregroundStyle(isMine ? Theme.accent : Theme.ink)
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
                Label("\(team?.health ?? 0)", systemImage: "heart.fill")
                    .font(.caption.weight(.heavy).monospacedDigit())
                    .foregroundStyle(Theme.mutedInk)
            }
            ForEach(team?.members ?? [], id: \.self) { player in
                DuelName(name: session.name(of: player), isMe: player == session.me, mark: mark(player),
                         tier: state.tier(of: player).rawValue)
            }
        }
        .frame(maxWidth: .infinity)
    }
}

/// Every team's health, most first. After the warmup it shows the levels that were set; after a
/// round, the damage that round did; on the results screen, how the match ended.
struct DuelsTable: View {
    let session: PartySession
    let state: DuelsState
    /// The results screen: no heading and nothing about what comes next.
    var isFinal = false

    private var mine: Int? { state.team(of: session.me)?.id }
    private var fullHealth: Int { DuelsRules.health(session.settings.length) }

    var body: some View {
        VStack(spacing: 12) {
            if !isFinal {
                Text(title)
                    .font(.system(.title2, design: .rounded).weight(.heavy))
                if !state.blows.isEmpty { blows }
            }
            VStack(spacing: 0) {
                ForEach(Array(state.ranking.enumerated()), id: \.element.id) { index, team in
                    if index > 0 { Divider().padding(.leading, 12) }
                    row(team, place: index + 1)
                }
            }
            .background(Theme.surface, in: RoundedRectangle(cornerRadius: Theme.cornerRadius))
            if !isFinal, let next {
                Text(next)
                    .font(.subheadline.weight(.heavy))
                    .foregroundStyle(Theme.mutedInk)
                    .multilineTextAlignment(.center)
            }
        }
    }

    private var title: String {
        if state.warmupJustEnded { return "Levels are set" }
        return state.isOver ? "Round \(state.round)" : "Round \(state.round - 1)"
    }

    /// What the round's duels did: "Team A beat Team C 2–0", "−15".
    private var blows: some View {
        VStack(spacing: 0) {
            ForEach(Array(state.blows.enumerated()), id: \.element.id) { index, blow in
                if index > 0 { Divider().padding(.leading, 12) }
                HStack(spacing: 8) {
                    Text("\(name(blow.winner)) beat \(name(blow.loser)) \(blow.winnerGames)–\(blow.loserGames)")
                        .font(.subheadline.weight(.semibold))
                        .lineLimit(1)
                        .minimumScaleFactor(0.8)
                    Spacer(minLength: 4)
                    Text(blow.knockedOut ? "Out" : "−\(blow.damage)")
                        .font(.system(.headline, design: .rounded).weight(.heavy).monospacedDigit())
                        .foregroundStyle(Theme.failure)
                }
                .padding(.horizontal, 12)
                .frame(minHeight: 38)
            }
        }
        .background(Theme.surface, in: RoundedRectangle(cornerRadius: Theme.cornerRadius))
    }

    private func name(_ team: Int) -> String {
        team == mine ? "Your team" : DuelsRules.teamName(team)
    }

    private func row(_ team: DuelsState.Team, place: Int) -> some View {
        let isMine = team.id == mine
        return VStack(alignment: .leading, spacing: 5) {
            HStack(spacing: 8) {
                Text(team.name)
                    .font(.system(.headline, design: .rounded).weight(.heavy))
                    .foregroundStyle(isMine ? Theme.accent : Theme.ink)
                Text(team.members.map(member).joined(separator: ", "))
                    .font(.footnote.weight(.semibold))
                    .foregroundStyle(Theme.mutedInk)
                    .lineLimit(1)
                Spacer(minLength: 4)
                if team.isAlive {
                    Label("\(team.health)", systemImage: "heart.fill")
                        .font(.system(.headline, design: .rounded).weight(.heavy).monospacedDigit())
                } else {
                    Text("Out")
                        .font(.system(.headline, design: .rounded).weight(.heavy))
                        .foregroundStyle(Theme.failure)
                }
            }
            BrandBar(fraction: Double(team.health) / Double(max(fullHealth, 1)),
                     fill: isMine ? Theme.accent : Theme.ink)
                .frame(height: 8)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 9)
        .opacity(team.isAlive ? 1 : 0.55)
        .animation(.spring, value: team.health)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(place). \(team.name), \(team.isAlive ? "\(team.health) health" : "out")")
    }

    /// "You T4", "Sam T2".
    private func member(_ player: PartyPlayerID) -> String {
        "\(player == session.me ? "You" : session.name(of: player)) T\(state.tier(of: player).rawValue)"
    }

    private var next: String? {
        if state.isOver { return nil }
        guard let mine, let team = state.team(mine) else { return "Round \(state.round) next" }
        if !team.isAlive { return "Your team is out" }
        if state.bye == mine { return "Round \(state.round): your team sits it out" }
        if let duel = state.duel(of: mine) {
            return "Round \(state.round): you play \(DuelsRules.teamName(duel.opponent(of: mine)))"
        }
        return "Round \(state.round) next"
    }
}
