import SwiftUI

/// A duel in progress: both players' standing at the top, then the game, the round results and
/// the summary.
struct DuelView: View {
    @State private var session: DuelSession
    let onExit: () -> Void
    @State private var confirmsLeave = false

    init(connection: DuelConnection, settings: DuelSettings, onExit: @escaping () -> Void) {
        _session = State(initialValue: DuelSession(connection: connection, config: DuelConfig(settings: settings)))
        self.onExit = onExit
    }

    var body: some View {
        VStack(spacing: 0) {
            DuelHUD(session: session, onLeave: session.phase == .over ? nil : { confirmsLeave = true })

            ZStack {
                content
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .animation(.easeOut(duration: 0.15), value: session.phase)
        }
        .background(AppBackground())
        .onAppear { session.startClock() }
        .onDisappear { session.stopClock() }
        .confirmationDialog("Leave the duel?", isPresented: $confirmsLeave, titleVisibility: .visible) {
            Button("Leave and lose", role: .destructive, action: leave)
        } message: {
            Text("\(session.opponentName) wins if you leave.")
        }
        .onChange(of: session.phase) { _, phase in
            switch phase {
            case .gameResult(.success): Haptics.success()
            case .gameResult(.failure), .out: Haptics.failure()
            case .roundResult(let round):
                if round.winner == session.side { Haptics.success(.tierUp) } else { Haptics.warning() }
            case .over:
                if session.didWin { Haptics.success(.tierUp) } else { Haptics.failure(.gameOver) }
            default: break
            }
        }
    }

    private func leave() {
        session.leave()
        onExit()
    }

    @ViewBuilder
    private var content: some View {
        switch session.phase {
        case .connecting:
            VStack(spacing: 14) {
                ProgressView().controlSize(.large)
                Text(session.matchNumber == 0 ? "Connecting to \(session.opponentName)…" : "Starting…")
                    .font(.system(.title3, design: .rounded).weight(.bold))
                    .foregroundStyle(Theme.mutedInk)
            }
        case .intro:
            DuelIntro(session: session)
                .transition(.scale(scale: 0.9).combined(with: .opacity))
        case .ready, .playing:
            if let game = session.current {
                let isReady = session.phase == .ready
                game.makeView(session.context())
                    .id(session.play)
                    .environment(\.gameLoopPaused, isReady)
                    .allowsHitTesting(!isReady)
                    .overlay {
                        if isReady { ReadyBadge(game: game) }
                    }
                    .transition(.opacity)
            }
        case .gameResult(let result):
            if session.format == .points {
                PointsCard(result: result, points: session.lastPoints, total: session.myScore,
                           played: session.myGames, of: session.roundGames.count)
                    .transition(.scale(scale: 0.9).combined(with: .opacity))
            } else {
                ResultCard(result: result, delta: session.lastGain)
                    .transition(.scale(scale: 0.9).combined(with: .opacity))
            }
        case .out:
            DuelOutCard(session: session)
                .transition(.opacity)
        case .roundResult(let round):
            DuelRoundCard(session: session, round: round)
                .transition(.scale(scale: 0.9).combined(with: .opacity))
        case .over:
            DuelSummaryView(session: session, onPlayAgain: { session.requestRematch() }, onHome: leave)
                .transition(.opacity)
        }
    }
}

// MARK: - HUD

/// The top bar: both players' standing in place of the time bar. Showdown shows each player's
/// score this round and rounds won; Tug of War shows the shared bank split between them.
private struct DuelHUD: View {
    let session: DuelSession
    let onLeave: (() -> Void)?

    var body: some View {
        HStack(spacing: 12) {
            switch session.format {
            case .showdown: showdown
            case .points: points
            case .tugOfWar: tug
            }
            if let onLeave {
                Button(action: onLeave) {
                    Image(systemName: "xmark")
                        .font(.headline)
                        .foregroundStyle(Theme.ink)
                        .frame(width: 36, height: 32)
                        .background(Capsule().fill(Theme.surface))
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Leave duel")
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 8)
        .frame(minHeight: 50)
    }

    private var showdown: some View {
        HStack(spacing: 8) {
            player("You", score: session.myScore, isOut: session.myEntry != nil, wins: session.myRoundWins,
                   color: Theme.accent, alignment: .leading)
            Text("R\(session.roundIndex)")
                .font(.caption.weight(.heavy))
                .foregroundStyle(Theme.mutedInk)
            player(session.opponentName, score: session.opponentScore, isOut: session.opponentEntry != nil,
                   wins: session.opponentRoundWins, color: Theme.ink, alignment: .trailing)
        }
    }

    /// Each player's points this round, games played as pips, and rounds won.
    private var points: some View {
        HStack(spacing: 8) {
            player("You", score: session.myScore, isOut: false, wins: session.myRoundWins,
                   color: Theme.accent, alignment: .leading, played: session.myGames)
            Text("R\(session.roundIndex)")
                .font(.caption.weight(.heavy))
                .foregroundStyle(Theme.mutedInk)
            player(session.opponentName, score: session.opponentScore, isOut: false,
                   wins: session.opponentRoundWins, color: Theme.ink, alignment: .trailing, played: session.opponentGames)
        }
    }

    private func player(_ name: String, score: Int, isOut: Bool, wins: Int, color: Color,
                        alignment: HorizontalAlignment, played: Int? = nil) -> some View {
        let isLeading = alignment == .leading
        return VStack(alignment: alignment, spacing: 3) {
            HStack(spacing: 6) {
                if !isLeading { outTag(isOut) }
                Text(name)
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(Theme.mutedInk)
                    .lineLimit(1)
                Text("\(score)")
                    .font(.system(.title3, design: .rounded).weight(.heavy).monospacedDigit())
                    .foregroundStyle(isOut ? Theme.mutedInk : color)
                    .contentTransition(.numericText(value: Double(score)))
                    .animation(.spring, value: score)
                if isLeading { outTag(isOut) }
            }
            HStack(spacing: 4) {
                ForEach(0..<DuelRounds.toWin, id: \.self) { index in
                    Capsule()
                        .fill(index < wins ? Theme.warning : Theme.surfaceStrong)
                        .frame(width: 18, height: 6)
                }
                if let played {
                    // Games played this round.
                    HStack(spacing: 3) {
                        ForEach(0..<PointsRules.gamesPerRound, id: \.self) { index in
                            Circle()
                                .fill(index < played ? color : Theme.surfaceStrong)
                                .frame(width: 6, height: 6)
                        }
                    }
                    .padding(.leading, 4)
                }
            }
            .environment(\.layoutDirection, isLeading ? .leftToRight : .rightToLeft)
        }
        .frame(maxWidth: .infinity, alignment: isLeading ? .leading : .trailing)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(name): \(score)\(isOut ? ", out" : "")\(played.map { ", \($0) games played" } ?? ""), \(wins) rounds won")
    }

    @ViewBuilder
    private func outTag(_ isOut: Bool) -> some View {
        if isOut {
            Text("OUT")
                .font(.caption2.weight(.heavy))
                .foregroundStyle(.white)
                .padding(.horizontal, 5)
                .padding(.vertical, 1)
                .background(Capsule().fill(Theme.failure))
        }
    }

    /// The bank as one bar: your side from the left, theirs from the right.
    private var tug: some View {
        let mine = session.rope.side(session.side)
        let theirs = session.rope.side(session.side.other)
        return VStack(spacing: 4) {
            HStack {
                Text("You \(Int(mine.rounded()))s")
                    .foregroundStyle(Theme.accent)
                Spacer()
                Text("Tier \(session.tier.rawValue)")
                    .font(.caption2.weight(.heavy))
                    .foregroundStyle(Theme.mutedInk)
                Spacer()
                if let game = session.opponentGame {
                    Image(systemName: game.symbol)
                        .font(.caption2.weight(.bold))
                        .foregroundStyle(Theme.mutedInk)
                }
                Text("\(session.opponentName) \(Int(theirs.rounded()))s")
                    .foregroundStyle(Theme.ink)
                    .lineLimit(1)
            }
            .font(.caption.weight(.bold).monospacedDigit())
            GeometryReader { proxy in
                let fraction = mine / TugRope.total
                ZStack(alignment: .leading) {
                    Capsule().fill(Theme.ink.opacity(0.75))
                    Capsule()
                        .fill(Theme.accent)
                        .frame(width: max(0, proxy.size.width * fraction))
                    // The middle, where the bank started.
                    Rectangle()
                        .fill(Theme.background)
                        .frame(width: 2)
                        .offset(x: proxy.size.width / 2 - 1)
                }
                .animation(.spring(response: 0.4, dampingFraction: 0.7), value: fraction)
            }
            .frame(height: 14)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("You \(Int(mine)) seconds, \(session.opponentName) \(Int(theirs)) seconds")
    }
}

// MARK: - Cards

private struct DuelIntro: View {
    let session: DuelSession

    var body: some View {
        VStack(spacing: 14) {
            if session.format == .points {
                Text(session.attempt > 1 ? "Round \(session.roundIndex) · Replay" : "Round \(session.roundIndex)")
                    .font(.title2.weight(.bold))
                    .foregroundStyle(Theme.mutedInk)
                HStack(spacing: 10) {
                    ForEach(Array(session.roundGames.enumerated()), id: \.offset) { _, game in
                        Image(systemName: game.symbol)
                            .font(.title3.weight(.bold))
                            .foregroundStyle(.white)
                            .frame(width: 52, height: 52)
                            .background(Circle().fill(Theme.accent))
                    }
                }
                Text("5 games, up to 100 points each")
                    .font(.system(size: 26, weight: .heavy, design: .rounded))
                    .multilineTextAlignment(.center)
                Text("Tier \(session.tier.rawValue) · Score more than \(session.opponentName)")
                    .font(.headline)
                    .foregroundStyle(Theme.mutedInk)
            } else if session.isShowdown, let game = session.current {
                Text(session.attempt > 1 ? "Round \(session.roundIndex) · Replay" : "Round \(session.roundIndex)")
                    .font(.title2.weight(.bold))
                    .foregroundStyle(Theme.mutedInk)
                Image(systemName: game.id.symbol)
                    .font(.system(size: 44, weight: .bold))
                    .foregroundStyle(.white)
                    .frame(width: 96, height: 96)
                    .background(Circle().fill(Theme.accent))
                Text(game.title)
                    .font(.system(size: 34, weight: .heavy, design: .rounded))
                Text("Last longer than \(session.opponentName)")
                    .font(.headline)
                    .foregroundStyle(Theme.mutedInk)
            } else {
                Image(systemName: DuelFormat.tugOfWar.symbol)
                    .font(.system(size: 44, weight: .bold))
                    .foregroundStyle(.white)
                    .frame(width: 96, height: 96)
                    .background(Circle().fill(Theme.accent))
                Text("Tug of War")
                    .font(.system(size: 34, weight: .heavy, design: .rounded))
                Text("Win games to take time off \(session.opponentName)'s side")
                    .font(.headline)
                    .foregroundStyle(Theme.mutedInk)
                    .multilineTextAlignment(.center)
            }
        }
        .padding(.horizontal, 24)
    }
}

/// Showdown: out of the round, watching to see whether the opponent passes the score. Points: done
/// with the round's games, waiting for the opponent to finish theirs.
private struct DuelOutCard: View {
    let session: DuelSession

    private var waitingText: String {
        guard session.opponentEntry == nil else { return "Waiting for the result" }
        if session.format == .points {
            return "\(session.opponentName) has \(session.opponentScore) after \(session.opponentGames) of \(session.roundGames.count) games"
        }
        return "\(session.opponentName) is on \(session.opponentScore) and still going"
    }

    var body: some View {
        VStack(spacing: 14) {
            Text(session.format == .points ? "Round done" : "Out")
                .font(.system(size: 40, weight: .heavy, design: .rounded))
                .foregroundStyle(session.format == .points ? Theme.ink : Theme.failure)
            Text(session.format == .points ? "You scored \(session.myScore) points" : "You scored \(session.myScore)")
                .font(.title2.weight(.bold))
            Text(waitingText)
                .font(.headline)
                .foregroundStyle(Theme.mutedInk)
                .multilineTextAlignment(.center)
            if session.opponentEntry == nil {
                ProgressView().padding(.top, 4)
            }
        }
        .padding(.horizontal, 24)
    }
}

private struct DuelRoundCard: View {
    let session: DuelSession
    let round: DuelRound

    private var title: String {
        switch round.winner {
        case nil: "Tie! Replay"
        case session.side: "You win round \(round.index)"
        default: "\(session.opponentName) wins round \(round.index)"
        }
    }

    var body: some View {
        VStack(spacing: 18) {
            Text(title)
                .font(.system(size: 30, weight: .heavy, design: .rounded))
                .foregroundStyle(round.winner == session.side ? Theme.success : round.winner == nil ? Theme.warning : Theme.failure)
                .multilineTextAlignment(.center)
            HStack(spacing: 24) {
                column("You", entry: round.entry(session.side), color: Theme.accent)
                column(session.opponentName, entry: round.entry(session.side.other), color: Theme.ink)
            }
            Text("\(session.myRoundWins) – \(session.opponentRoundWins)")
                .font(.title2.weight(.bold).monospacedDigit())
                .foregroundStyle(Theme.mutedInk)
        }
        .padding(.horizontal, 24)
    }

    private func column(_ name: String, entry: DuelEntry, color: Color) -> some View {
        VStack(spacing: 4) {
            Text(name)
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(Theme.mutedInk)
                .lineLimit(1)
            Text("\(entry.score)")
                .font(.system(size: 54, weight: .heavy, design: .rounded).monospacedDigit())
                .foregroundStyle(color)
            Text(GameOverView.clock(entry.seconds))
                .font(.subheadline.monospacedDigit())
                .foregroundStyle(Theme.mutedInk)
        }
        .frame(minWidth: 110)
    }
}

// MARK: - Summary

private struct DuelSummaryView: View {
    let session: DuelSession
    let onPlayAgain: () -> Void
    let onHome: () -> Void

    private var headline: String {
        if session.matchNumber == 0 { return "\(session.opponentName) left" }
        return session.didWin ? "You win!" : "\(session.opponentName) wins"
    }

    var body: some View {
        ScrollView {
            VStack(spacing: 22) {
                VStack(spacing: 6) {
                    Text(headline)
                        .font(.system(size: 40, weight: .heavy, design: .rounded))
                        .foregroundStyle(session.didWin ? Theme.success : Theme.ink)
                    Text(session.settings.title)
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(Theme.mutedInk)
                    if session.opponentLeft, session.matchNumber > 0 {
                        Text("\(session.opponentName) left the duel")
                            .font(.subheadline)
                            .foregroundStyle(Theme.mutedInk)
                    }
                }
                if session.playsRounds { roundsTable } else { tugTotals }
            }
            .padding(.horizontal, 16)
            .padding(.top, 20)
        }
        .safeAreaInset(edge: .bottom) {
            VStack(spacing: 8) {
                if let status { Text(status).font(.subheadline.weight(.semibold)).foregroundStyle(Theme.mutedInk) }
                HStack(spacing: 12) {
                    Button(action: onHome) {
                        Text("Home").font(.title3.weight(.semibold)).frame(maxWidth: .infinity, minHeight: 36)
                    }
                    .buttonStyle(.bordered)
                    Button(action: onPlayAgain) {
                        Text("Play again").font(.title3.weight(.bold)).frame(maxWidth: .infinity, minHeight: 36)
                    }
                    .buttonStyle(.borderedProminent)
                    .disabled(session.opponentLeft || session.wantsRematch)
                }
                .controlSize(.large)
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 12)
            .background(.ultraThinMaterial)
        }
    }

    private var status: String? {
        if session.opponentLeft { return "\(session.opponentName) has gone" }
        if session.wantsRematch { return "Waiting for \(session.opponentName)…" }
        if session.opponentWantsRematch { return "\(session.opponentName) wants a rematch" }
        return nil
    }

    private var roundsTable: some View {
        VStack(spacing: 12) {
            Text("\(session.myRoundWins) – \(session.opponentRoundWins)")
                .font(.system(size: 64, weight: .heavy, design: .rounded).monospacedDigit())
                .foregroundStyle(Theme.accent)
            VStack(spacing: 0) {
                HStack {
                    Text("Round").frame(maxWidth: .infinity, alignment: .leading)
                    Text("You").frame(width: 56, alignment: .trailing)
                    Text(session.opponentName).lineLimit(1).frame(width: 72, alignment: .trailing)
                }
                .font(.caption.weight(.semibold))
                .foregroundStyle(Theme.mutedInk)
                .padding(.horizontal, 12)
                .padding(.vertical, 8)
                ForEach(session.rounds) { round in
                    Divider()
                    roundRow(round)
                }
            }
            .background(Theme.surface, in: RoundedRectangle(cornerRadius: Theme.cornerRadius))
        }
    }

    private func roundRow(_ round: DuelRound) -> some View {
        let mine = round.entry(session.side)
        let theirs = round.entry(session.side.other)
        let symbol = round.winner == nil ? "equal.circle.fill" : round.winner == session.side ? "checkmark.circle.fill" : "xmark.circle.fill"
        let color = round.winner == nil ? Theme.warning : round.winner == session.side ? Theme.success : Theme.failure
        return HStack(spacing: 10) {
            Image(systemName: symbol).foregroundStyle(color)
            Text(round.games.count == 1 ? MiniGameRegistry.descriptor(for: round.games[0]).title : "Round \(round.index)")
                .lineLimit(1)
                .frame(maxWidth: .infinity, alignment: .leading)
            Text("\(mine.score)").frame(width: 46, alignment: .trailing)
            Text("\(theirs.score)").frame(width: 72, alignment: .trailing)
        }
        .font(.body.monospacedDigit())
        .padding(.horizontal, 12)
        .padding(.vertical, 10)
    }

    private var tugTotals: some View {
        let mine = session.rope.side(session.side)
        let theirs = session.rope.side(session.side.other)
        return VStack(spacing: 12) {
            Text("\(Int(mine.rounded()))s – \(Int(theirs.rounded()))s")
                .font(.system(size: 54, weight: .heavy, design: .rounded).monospacedDigit())
                .foregroundStyle(Theme.accent)
            Text("You won \(session.gamesWon) of \(session.gamesPlayed) games, up to tier \(session.tier.rawValue)")
                .font(.headline)
                .foregroundStyle(Theme.mutedInk)
                .multilineTextAlignment(.center)
        }
    }
}

/// Points: what the game just scored, between games.
private struct PointsCard: View {
    let result: MiniGameResult
    let points: Int
    let total: Int
    let played: Int
    let of: Int

    @State private var appeared = false

    private var color: Color { result == .success ? Theme.success : Theme.failure }

    var body: some View {
        VStack(spacing: 14) {
            ZStack {
                Circle()
                    .fill(color.opacity(0.18))
                    .frame(width: 150, height: 150)
                    .scaleEffect(appeared ? 1 : 0.5)
                Circle()
                    .fill(color)
                    .frame(width: 104, height: 104)
                Image(systemName: result == .success ? "checkmark" : "xmark")
                    .font(.system(size: 50, weight: .heavy))
                    .foregroundStyle(.white)
                    .scaleEffect(appeared ? 1 : 0.3)
            }
            Text("+\(points)")
                .font(.system(size: 48, weight: .heavy, design: .rounded).monospacedDigit())
                .foregroundStyle(color)
            Text("\(total) points · \(played) of \(of) games")
                .font(.headline.monospacedDigit())
                .foregroundStyle(Theme.mutedInk)
        }
        .onAppear {
            withAnimation(.spring(response: 0.35, dampingFraction: 0.55)) { appeared = true }
        }
    }
}
