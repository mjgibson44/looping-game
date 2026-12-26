import SwiftUI
import UIKit

/// A party: the lobby, then matches of the same games for everyone, started together, with a
/// scoreboard between games.
struct PartyView: View {
    let room: PartyRoom
    let onExit: () -> Void

    @Environment(\.scenePhase) private var scenePhase
    @State private var showsMenu = false
    @State private var confirm: PartyConfirm?

    private var session: PartySession { room.session }

    var body: some View {
        VStack(spacing: 0) {
            PartyHUD(session: session, onMenu: { showsMenu = true })

            ZStack {
                content
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .animation(.easeOut(duration: 0.15), value: session.phase)
            .overlay {
                if showsMenu {
                    PartyMenu(session: session, onResume: { showsMenu = false }, onConfirm: { confirm = $0 })
                        .transition(.opacity)
                }
            }
            .animation(.easeOut(duration: 0.15), value: showsMenu)
        }
        .overlay(alignment: .top) { noticeBanner }
        .animation(.easeOut(duration: 0.2), value: session.notice)
        .background(AppBackground())
        .onAppear {
            room.open()
            // Nobody touches the screen while they wait for the others; don't let it sleep.
            UIApplication.shared.isIdleTimerDisabled = true
        }
        .onDisappear {
            session.stopClock()
            UIApplication.shared.isIdleTimerDisabled = false
        }
        .onChange(of: scenePhase) { _, phase in
            session.setAway(phase == .background)
        }
        .onChange(of: session.phase) { _, phase in
            switch phase {
            case .done:
                if session.lastResult?.won == true { Haptics.success() } else { Haptics.failure() }
            case .results:
                if session.didWin { Haptics.success(.tierUp) } else { Haptics.failure(.gameOver) }
            case .lobby, .disconnected:
                showsMenu = false
            default:
                break
            }
        }
        .confirmationDialog(
            confirm?.title ?? "", isPresented: isConfirming, titleVisibility: .visible, presenting: confirm
        ) { item in
            Button(item.action, role: .destructive) { perform(item) }
        } message: { item in
            Text(message(for: item))
        }
    }

    private var isConfirming: Binding<Bool> {
        Binding(get: { confirm != nil }, set: { if !$0 { confirm = nil } })
    }

    private func message(for item: PartyConfirm) -> String {
        switch item {
        case .leave:
            if session.isHost, session.players.count > 1 { return "The next player in line becomes the host." }
            return session.stage == .lobby ? "You can come back with the code \(session.code)." : "You drop out of this match."
        case .restart:
            return "Everyone's scores are wiped and a new match starts."
        case .lobby:
            return "The match ends for everyone."
        }
    }

    private func perform(_ item: PartyConfirm) {
        showsMenu = false
        switch item {
        case .leave: leave()
        case .restart: session.startMatch()
        case .lobby: session.backToLobby()
        }
    }

    private func leave() {
        room.close()
        onExit()
    }

    @ViewBuilder
    private var noticeBanner: some View {
        if let notice = session.notice {
            Text(notice.text)
                .font(.system(.subheadline, design: .rounded).weight(.heavy))
                .foregroundStyle(Theme.background)
                .padding(.horizontal, 16)
                .padding(.vertical, 8)
                .background(Capsule().fill(Theme.ink))
                .padding(.top, 54)
                .id(notice.id)
                .transition(.move(edge: .top).combined(with: .opacity))
                .allowsHitTesting(false)
        }
    }

    @ViewBuilder
    private var content: some View {
        switch session.phase {
        case .searching:
            PartySearching(session: session, onCancel: leave)
        case .lobby:
            PartyLobby(session: session)
        case .intro:
            PartyIntro(session: session)
                .transition(.scale(scale: 0.9).combined(with: .opacity))
        case .countdown, .playing:
            if let game = session.current {
                let isReady = session.phase == .countdown
                game.makeView(session.context())
                    .id(session.play)
                    .environment(\.gameLoopPaused, isReady)
                    .allowsHitTesting(!isReady)
                    .overlay {
                        if isReady { ReadyBadge(game: game) }
                    }
                    .transition(.opacity)
            }
        case .done, .board:
            // One branch for both, so the scoreboard that fills in while the others finish stays on
            // screen when the game is over for everyone.
            if session.settings.format == .duels {
                DuelsBoard(session: session)
                    .transition(.opacity)
            } else if session.settings.format.isRoyale {
                RoyaleBoard(session: session)
                    .transition(.opacity)
            } else {
                PartyBoard(session: session)
                    .transition(.opacity)
            }
        case .waiting:
            // Multi-duel: a team that sits a game out watches the duels that are still on.
            if session.duels != nil {
                DuelsBoard(session: session)
                    .transition(.opacity)
            } else if session.royale != nil {
                // Royale: so does a player who is out.
                RoyaleBoard(session: session)
                    .transition(.opacity)
            } else {
                PartyWaiting(session: session)
                    .transition(.opacity)
            }
        case .results:
            PartyResults(session: session,
                         onPlayAgain: { session.startMatch() },
                         onLobby: { session.backToLobby() },
                         onLeave: { confirm = .leave })
                .transition(.opacity)
        case .disconnected:
            PartyDisconnected(session: session, onLeave: leave)
                .transition(.opacity)
        }
    }
}

/// The actions that ask first.
private enum PartyConfirm: Identifiable {
    case leave, restart, lobby

    var id: Self { self }

    var title: String {
        switch self {
        case .leave: "Leave the party?"
        case .restart: "Restart the match?"
        case .lobby: "Back to the lobby?"
        }
    }

    var action: String {
        switch self {
        case .leave: "Leave party"
        case .restart: "Restart match"
        case .lobby: "End match"
        }
    }
}

private enum PartyText {
    /// "1st", "2nd", "3rd".
    static func ordinal(_ number: Int) -> String {
        let formatter = NumberFormatter()
        formatter.numberStyle = .ordinal
        return formatter.string(from: NSNumber(value: number)) ?? "\(number)"
    }

    static func players(_ count: Int) -> String { count == 1 ? "1 player" : "\(count) players" }
}

// MARK: - HUD

/// The top bar: which game the match is on, the time left for it, the score, and the menu.
private struct PartyHUD: View {
    let session: PartySession
    let onMenu: () -> Void

    private var inMatch: Bool { session.start != nil && session.stage != .lobby }

    private var showsClock: Bool {
        (session.phase == .countdown || session.phase == .playing) && session.current?.hidesClock != true
    }

    var body: some View {
        HStack(spacing: 12) {
            if inMatch {
                VStack(alignment: .leading, spacing: 4) {
                    Text(caption)
                        .font(.caption.weight(.heavy))
                        .foregroundStyle(Theme.mutedInk)
                        .lineLimit(1)
                    if showsClock {
                        let limit = max(session.currentLimit, 1)
                        let left = max(0, limit - session.gameElapsed)
                        BrandBar(fraction: left / limit,
                                 fill: left < 5 ? Theme.failure : Theme.highlight,
                                 track: left < 5 ? Theme.failure.opacity(0.18) : Theme.surfaceStrong)
                            .frame(height: 12)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                score
            } else {
                Text("Party \(session.code)")
                    .font(.system(.headline, design: .rounded).weight(.heavy))
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            Button(action: onMenu) {
                Image(systemName: "line.3.horizontal")
                    .font(.headline)
                    .foregroundStyle(Theme.ink)
                    .frame(width: 36, height: 32)
                    .background(Capsule().fill(Theme.surface))
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Menu")
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 8)
        .frame(minHeight: 50)
    }

    private var caption: String {
        if session.settings.format == .duels { return DuelsText.caption(session) }
        if session.settings.format.isRoyale { return RoyaleText.caption(session) }
        guard session.stage != .results else { return "Final scores" }
        let index = session.gameIndex
        var parts: [String] = []
        if session.isSuddenDeath {
            parts.append("Sudden death")
        } else {
            parts.append("Game \(index + 1) of \(session.gameCount)")
        }
        parts.append("Tier \(session.currentTier.rawValue)")
        if PartyRules.lateMultiplier(index: index, length: session.settings.length) > 1 { parts.append("Double") }
        return parts.joined(separator: " · ")
    }

    @ViewBuilder
    private var score: some View {
        switch session.settings.format {
        case .teams:
            let mine = session.myTeam ?? .left
            HStack(spacing: 4) {
                teamScore(.left, isMine: mine == .left)
                Text("–").foregroundStyle(Theme.mutedInk)
                teamScore(.right, isMine: mine == .right)
            }
            .font(.system(.title3, design: .rounded).weight(.heavy).monospacedDigit())
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("Team Left \(session.teamTotal(.left)), Team Right \(session.teamTotal(.right))")
        case .freeForAll:
            HStack(spacing: 6) {
                if let standing = session.myStanding {
                    Text(PartyText.ordinal(standing.rank))
                        .font(.caption.weight(.heavy))
                        .foregroundStyle(Theme.mutedInk)
                }
                let total = session.table.total(session.me)
                Text("\(total)")
                    .font(.system(.title3, design: .rounded).weight(.heavy).monospacedDigit())
                    .foregroundStyle(Theme.accent)
                    .contentTransition(.numericText(value: Double(total)))
                    .animation(.spring, value: total)
            }
        case .duels:
            if let team = session.duels?.team(of: session.me) {
                Label("\(team.health)", systemImage: "heart.fill")
                    .font(.system(.title3, design: .rounded).weight(.heavy).monospacedDigit())
                    .foregroundStyle(team.isAlive ? Theme.accent : Theme.mutedInk)
                    .contentTransition(.numericText(value: Double(team.health)))
                    .animation(.spring, value: team.health)
                    .accessibilityLabel("Your team's health, \(team.health)")
            }
        case .royale, .royaleDuos:
            if let state = session.royale {
                let isIn = state.entry(of: session.me)?.isAlive ?? false
                Label("\(state.alive.count)", systemImage: state.isDuos ? "person.2.fill" : "person.fill")
                    .font(.system(.title3, design: .rounded).weight(.heavy).monospacedDigit())
                    .foregroundStyle(isIn ? Theme.accent : Theme.mutedInk)
                    .contentTransition(.numericText(value: Double(state.alive.count)))
                    .animation(.spring, value: state.alive.count)
                    .accessibilityLabel(RoyaleText.left(state.alive.count, isDuos: state.isDuos))
            }
        }
    }

    private func teamScore(_ team: PartyTeam, isMine: Bool) -> some View {
        let total = session.teamTotal(team)
        return Text("\(total)")
            .foregroundStyle(isMine ? Theme.accent : Theme.ink)
            .contentTransition(.numericText(value: Double(total)))
            .animation(.spring, value: total)
    }
}

// MARK: - Menu

/// The menu anyone can open at any time. The match is shared, so it never pauses.
private struct PartyMenu: View {
    let session: PartySession
    let onResume: () -> Void
    let onConfirm: (PartyConfirm) -> Void

    private var inMatch: Bool { session.stage != .lobby }
    private var isLive: Bool { session.phase == .countdown || session.phase == .playing }

    var body: some View {
        VStack(spacing: 14) {
            Text("Party \(session.code)")
                .font(.system(size: 34, weight: .heavy, design: .rounded))
            Text(isLive ? "The game keeps going while this is open" : PartyText.players(session.players.count))
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(Theme.mutedInk)
                .padding(.bottom, 10)
            PressButton(title: "Resume", systemImage: "play.fill", onPress: onResume)
            if session.isHost, inMatch {
                Button { onConfirm(.restart) } label: {
                    Label("Restart match", systemImage: "arrow.counterclockwise").frame(maxWidth: .infinity, minHeight: 64)
                }
                .buttonStyle(SecondaryButtonStyle())
                .disabled(!session.canStart)
                .opacity(session.canStart ? 1 : 0.4)
                Button { onConfirm(.lobby) } label: {
                    Label("Back to lobby", systemImage: "person.3.fill").frame(maxWidth: .infinity, minHeight: 64)
                }
                .buttonStyle(SecondaryButtonStyle())
            }
            Button { onConfirm(.leave) } label: {
                Label("Leave party", systemImage: "rectangle.portrait.and.arrow.right")
                    .foregroundStyle(Theme.failure)
                    .frame(maxWidth: .infinity, minHeight: 64)
            }
            .buttonStyle(SecondaryButtonStyle())
        }
        .padding(.horizontal, 32)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Theme.background)
    }
}

// MARK: - Before the match

private struct PartySearching: View {
    let session: PartySession
    let onCancel: () -> Void

    /// The search has run long enough that something is probably wrong.
    @State private var isSlow = false

    var body: some View {
        VStack(spacing: 14) {
            ProgressView().controlSize(.large)
            Text("Looking for party \(session.code)")
                .font(.system(.title2, design: .rounded).weight(.heavy))
            Text(progress)
                .font(.subheadline)
                .foregroundStyle(Theme.mutedInk)
                .multilineTextAlignment(.center)
            if let trouble = session.linkTrouble {
                PartyTrouble(text: trouble)
            }
            Button("Cancel", action: onCancel)
                .buttonStyle(SecondaryButtonStyle())
                .padding(.top, 6)
            PartyJournal(session: session, lines: 14)
                .padding(.top, 10)
        }
        .padding(.horizontal, 32)
        .task {
            try? await Task.sleep(for: .seconds(20))
            isSlow = !Task.isCancelled
        }
    }

    private var progress: String {
        if !session.peers.isEmpty { return "Found players. Waiting for the host." }
        if session.isLinking { return "Found the party. Connecting." }
        if isSlow {
            return Relay.isOn
                ? "Still looking. Check the code with the host. Both phones need the same version of the app. This is build \(AppBuild.number)."
                : "Still looking. Check the code with the host. Each phone needs its own Game Center account and the same build of the app. This is build \(AppBuild.number)."
        }
        return "This can take a moment."
    }
}

/// TEMPORARY (builds 137 on, until party joining is proven on phones; out again before the app
/// goes to App Review): the connection's journal, so a screenshot says where joining stops.
private struct PartyJournal: View {
    let session: PartySession
    let lines: Int

    var body: some View {
        TimelineView(.periodic(from: .now, by: 1)) { _ in
            let journal = session.linkJournal.suffix(lines)
            if !session.linkStanding.isEmpty {
                VStack(alignment: .leading, spacing: 1) {
                    Text(session.linkStanding)
                    ForEach(Array((NetCheck.shared.lines + LinkJournal.lastError).enumerated()), id: \.offset) { _, line in
                        Text(line)
                    }
                    ForEach(Array(journal.enumerated()), id: \.offset) { _, line in
                        Text(line)
                    }
                }
                .font(.system(size: 10, design: .monospaced))
                .foregroundStyle(Theme.mutedInk)
                .lineLimit(1)
                .minimumScaleFactor(0.7)
                .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
    }
}

/// What Game Center said when it refused, on the screens that wait for it.
private struct PartyTrouble: View {
    let text: String

    var body: some View {
        Label(text, systemImage: "exclamationmark.triangle.fill")
            .font(.footnote.weight(.semibold))
            .foregroundStyle(Theme.failure)
            .multilineTextAlignment(.center)
    }
}

private struct PartyDisconnected: View {
    let session: PartySession
    let onLeave: () -> Void

    var body: some View {
        VStack(spacing: 14) {
            Image(systemName: "wifi.slash")
                .font(.system(size: 40, weight: .bold))
                .foregroundStyle(Theme.mutedInk)
            Text("Connection lost")
                .font(.system(.title, design: .rounded).weight(.heavy))
            Text("The party carries on. Your score is kept if you get back in.")
                .font(.subheadline)
                .foregroundStyle(Theme.mutedInk)
                .multilineTextAlignment(.center)
            Button { session.rejoin() } label: {
                Text("Rejoin").frame(maxWidth: .infinity, minHeight: 56)
            }
            .buttonStyle(PrimaryButtonStyle())
            .padding(.top, 6)
            Button(action: onLeave) {
                Text("Leave").frame(maxWidth: .infinity, minHeight: 56)
            }
            .buttonStyle(SecondaryButtonStyle())
        }
        .padding(.horizontal, 32)
    }
}

/// The lobby: the code to share, who is in, the settings (the host's to change) and Start.
private struct PartyLobby: View {
    let session: PartySession

    private var settings: PartySettings { session.settings }

    var body: some View {
        ScrollView {
            VStack(spacing: 18) {
                code
                switch settings.format {
                case .freeForAll, .royale: everyone
                case .teams: teams
                case .duels, .royaleDuos: pairs
                }
                PartySettingsCard(session: session)
            }
            .padding(.horizontal, 16)
            .padding(.top, 8)
            .padding(.bottom, 12)
        }
        .safeAreaInset(edge: .bottom) { footer }
    }

    private var code: some View {
        VStack(spacing: 8) {
            HStack(spacing: 8) {
                ForEach(Array(session.code.enumerated()), id: \.offset) { _, letter in
                    Text(String(letter))
                        .font(.system(size: 40, weight: .heavy, design: .rounded))
                        .foregroundStyle(Theme.background)
                        .frame(width: 56, height: 64)
                        .background(RoundedRectangle(cornerRadius: Theme.cornerRadius, style: .continuous).fill(Theme.ink))
                }
            }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("Party code \(session.code)")
            HStack(spacing: 10) {
                Text("Multiplayer, Party, Join, then this code")
                    .font(.footnote.weight(.semibold))
                    .foregroundStyle(Theme.mutedInk)
                ShareLink(item: "Join my Two Thumbs Up party. Tap Multiplayer, Party, Join and type \(session.code).") {
                    Image(systemName: "square.and.arrow.up")
                        .font(.footnote.weight(.heavy))
                        .foregroundStyle(Theme.ink)
                        .frame(width: 32, height: 28)
                        .background(Capsule().fill(Theme.surface))
                }
                .accessibilityLabel("Share the code")
            }
            // A host nobody can reach should know why.
            if let trouble = session.linkTrouble {
                PartyTrouble(text: trouble)
            } else if session.isLinking {
                Text("A player is connecting")
                    .font(.footnote.weight(.semibold))
                    .foregroundStyle(Theme.mutedInk)
            }
            PartyJournal(session: session, lines: 16)
        }
    }

    private var everyone: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(PartyText.players(session.players.count))
                .font(.headline)
            VStack(spacing: 0) {
                ForEach(Array(session.players.enumerated()), id: \.element.id) { index, player in
                    if index > 0 { Divider().padding(.leading, 12) }
                    PartyPlayerRow(session: session, player: player)
                }
            }
            .background(Theme.surface, in: RoundedRectangle(cornerRadius: Theme.cornerRadius))
        }
    }

    private var teams: some View {
        VStack(spacing: 10) {
            HStack(alignment: .top, spacing: 10) {
                ForEach(PartyTeam.allCases) { team in
                    teamColumn(team)
                }
            }
            HStack(spacing: 10) {
                Button { session.switchTeam() } label: {
                    Label("Switch team", systemImage: "arrow.left.arrow.right").frame(maxWidth: .infinity)
                }
                .buttonStyle(SecondaryButtonStyle())
                if session.isHost {
                    Button { session.rebalance() } label: {
                        Label("Deal teams", systemImage: "shuffle").frame(maxWidth: .infinity)
                    }
                    .buttonStyle(SecondaryButtonStyle())
                }
            }
        }
    }

    /// Multi-duel and Royale duos: the teams of two, in a grid.
    private var pairs: some View {
        // Teams are lettered in order, whatever gaps players who left have made.
        let ids = Set(session.players.map(\.pair)).sorted()
        return VStack(spacing: 10) {
            LazyVGrid(columns: [GridItem(.flexible(), spacing: 10, alignment: .top), GridItem(.flexible(), alignment: .top)],
                      spacing: 12) {
                ForEach(Array(ids.enumerated()), id: \.element) { position, id in
                    pairColumn(name: DuelsRules.teamName(position), members: session.players.filter { $0.pair == id })
                }
            }
            HStack(spacing: 10) {
                Button { session.switchTeam() } label: {
                    Label("Switch team", systemImage: "arrow.left.arrow.right").frame(maxWidth: .infinity)
                }
                .buttonStyle(SecondaryButtonStyle())
                if session.isHost {
                    Button { session.rebalance() } label: {
                        Label("Deal teams", systemImage: "shuffle").frame(maxWidth: .infinity)
                    }
                    .buttonStyle(SecondaryButtonStyle())
                }
            }
        }
    }

    private func pairColumn(name: String, members: [PartyPlayer]) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(name)
                .font(.headline)
                .lineLimit(1)
            VStack(spacing: 0) {
                ForEach(Array(members.enumerated()), id: \.element.id) { index, player in
                    if index > 0 { Divider().padding(.leading, 12) }
                    PartyPlayerRow(session: session, player: player)
                }
                if members.count < DuelsRules.teamSize {
                    if !members.isEmpty { Divider().padding(.leading, 12) }
                    Text("Needs 1 more")
                        .font(.subheadline)
                        .foregroundStyle(Theme.mutedInk)
                        .frame(maxWidth: .infinity, minHeight: 44)
                }
            }
            .background(Theme.surface, in: RoundedRectangle(cornerRadius: Theme.cornerRadius))
        }
        .frame(maxWidth: .infinity, alignment: .topLeading)
    }

    private var startHint: String {
        switch settings.format {
        case .freeForAll, .royale: "Waiting for another player"
        case .teams: "Each team needs a player"
        case .duels, .royaleDuos: session.players.count < 2 * DuelsRules.teamSize ? "Needs at least 4 players" : "Every team needs 2 players"
        }
    }

    private func teamColumn(_ team: PartyTeam) -> some View {
        let members = session.players.filter { $0.team == team }
        return VStack(alignment: .leading, spacing: 8) {
            Text("\(team.title) · \(members.count)")
                .font(.headline)
                .lineLimit(1)
                .minimumScaleFactor(0.8)
            VStack(spacing: 0) {
                if members.isEmpty {
                    Text("Nobody yet")
                        .font(.subheadline)
                        .foregroundStyle(Theme.mutedInk)
                        .frame(maxWidth: .infinity, minHeight: 44)
                }
                ForEach(Array(members.enumerated()), id: \.element.id) { index, player in
                    if index > 0 { Divider().padding(.leading, 12) }
                    PartyPlayerRow(session: session, player: player)
                }
            }
            .background(Theme.surface, in: RoundedRectangle(cornerRadius: Theme.cornerRadius))
        }
        .frame(maxWidth: .infinity, alignment: .topLeading)
    }

    private var footer: some View {
        VStack(spacing: 8) {
            if session.isHost {
                if !session.canStart {
                    Text(startHint)
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(Theme.mutedInk)
                }
                Button { session.startMatch() } label: {
                    Text("Start")
                        .font(.system(.title2, design: .rounded).weight(.heavy))
                        .foregroundStyle(Theme.background)
                        .frame(maxWidth: .infinity, minHeight: 64)
                        .background(RoundedRectangle(cornerRadius: 18, style: .continuous).fill(Theme.accent))
                        .opacity(session.canStart ? 1 : 0.35)
                }
                .buttonStyle(.plain)
                .disabled(!session.canStart)
            } else {
                Text("Waiting for \(session.hostName) to start")
                    .font(.system(.headline, design: .rounded).weight(.heavy))
                    .foregroundStyle(Theme.mutedInk)
                    .frame(maxWidth: .infinity, minHeight: 64)
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 12)
        .background(Theme.background)
    }
}

/// One player in the lobby: their name, and whether they host or have switched away.
private struct PartyPlayerRow: View {
    let session: PartySession
    let player: PartyPlayer

    var body: some View {
        let isMe = player.id == session.me
        HStack(spacing: 6) {
            Text(isMe ? "You" : player.name)
                .font(.body.weight(isMe ? .heavy : .medium))
                .foregroundStyle(isMe ? Theme.accent : Theme.ink)
                .lineLimit(1)
            if player.id == session.roster?.hostID {
                Image(systemName: "crown.fill")
                    .font(.caption)
                    .foregroundStyle(Theme.warning)
                    .accessibilityLabel("Host")
            }
            Spacer(minLength: 4)
            if !session.isPresent(player.id) {
                Text("Away")
                    .font(.caption.weight(.heavy))
                    .foregroundStyle(Theme.mutedInk)
            }
        }
        .padding(.horizontal, 12)
        .frame(minHeight: 44)
    }
}

/// What the match will be. The host changes it; everyone else reads it.
private struct PartySettingsCard: View {
    let session: PartySession

    private var settings: PartySettings { session.settings }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(session.isHost ? "Match" : "Match · \(session.hostName) picks")
                .font(.headline)
                .lineLimit(1)
            PartyChoice(options: [PartyFormat.freeForAll, .teams, .duels].map { (value: $0, title: $0.shortTitle) },
                        selection: settings.format, isEnabled: session.isHost) { session.setFormat($0) }
            PartyChoice(options: [PartyFormat.royale, .royaleDuos].map { (value: $0, title: $0.shortTitle) },
                        selection: settings.format, isEnabled: session.isHost) { session.setFormat($0) }
            PartyChoice(options: PartyLength.allCases.map { (value: $0, title: lengthTitle($0)) }, selection: settings.length,
                        isEnabled: session.isHost) { session.setLength($0) }
            if settings.format == .freeForAll {
                Button {
                    session.setHeadStart(!settings.headStart)
                } label: {
                    HStack(spacing: 10) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text("Head start")
                                .font(.system(.headline, design: .rounded).weight(.heavy))
                            Text("Everyone gets their own tier from their solo best, so players of any level have a fair game.")
                                .font(.footnote)
                                .foregroundStyle(Theme.mutedInk)
                                .multilineTextAlignment(.leading)
                        }
                        Spacer(minLength: 4)
                        Image(systemName: settings.headStart ? "checkmark.circle.fill" : "circle")
                            .font(.title2.weight(.bold))
                            .foregroundStyle(settings.headStart ? Theme.accent : Theme.mutedInk)
                    }
                    .foregroundStyle(Theme.ink)
                    .padding(12)
                    .background(Theme.surface, in: RoundedRectangle(cornerRadius: Theme.cornerRadius))
                }
                .buttonStyle(.plain)
                .disabled(!session.isHost)
                .accessibilityLabel("Head start, \(settings.headStart ? "on" : "off")")
            }
            Text(summary)
                .font(.footnote)
                .foregroundStyle(Theme.mutedInk)
        }
    }

    /// "Standard 15", or the health a Multi-duel team starts with.
    private func lengthTitle(_ length: PartyLength) -> String {
        if settings.format == .duels { return "\(DuelsRules.health(length)) health" }
        if settings.format.isRoyale { return "\(RoyaleRules.gamesPerRound(length)) a round" }
        return "\(length.title) \(length.games)"
    }

    private var summary: String {
        if settings.format == .duels {
            return "Teams of 2. \(DuelsRules.warmupGames) warmup games set everyone's tier: a win moves you up, a loss down. "
                + "Then every round your team plays another team, best of \(DuelsRules.gamesPerRound). "
                + "The team with more players through wins the game. Losing 2–1 costs \(DuelsRules.narrowDamage) health, "
                + "losing 2–0 costs \(DuelsRules.sweepDamage). The last team standing wins."
        }
        if settings.format.isRoyale {
            let isDuos = settings.format == .royaleDuos
            return "\(isDuos ? "Teams of 2. " : "")Everyone plays the same games at the same tier, in rounds of "
                + "\(RoyaleRules.gamesPerRound(settings.length)). After each round the "
                + (isDuos ? "team with the fewest points that round goes out" : "bottom 2 on that round's points go out")
                + ". Every round starts level and is a tier harder. The last "
                + (isDuos ? "team" : "player") + " in wins."
        }
        let length = settings.length
        let double = length.games / 3
        let climb = settings.usesHeadStart
            ? "A win moves you up a tier, a loss down one."
            : "Starts at tier 1 and reaches tier \(length.topTier.rawValue)."
        let scoring = settings.format == .teams ? "Each game adds your team's average." : "Each game adds up to 100 points."
        return "\(scoring) \(climb) The last \(double) games count double."
    }
}

/// A row of options, one picked.
private struct PartyChoice<Value: Hashable>: View {
    let options: [(value: Value, title: String)]
    let selection: Value
    let isEnabled: Bool
    let onPick: (Value) -> Void

    var body: some View {
        HStack(spacing: 8) {
            ForEach(options.indices, id: \.self) { index in
                let option = options[index]
                let isPicked = option.value == selection
                Button { onPick(option.value) } label: {
                    Text(option.title)
                        .font(.system(.subheadline, design: .rounded).weight(.heavy))
                        .lineLimit(1)
                        .minimumScaleFactor(0.7)
                        .foregroundStyle(isPicked ? Theme.background : Theme.ink)
                        .frame(maxWidth: .infinity, minHeight: 44)
                        .background(RoundedRectangle(cornerRadius: Theme.cornerRadius, style: .continuous)
                            .fill(isPicked ? Theme.ink : Theme.surface))
                        .opacity(isEnabled || isPicked ? 1 : 0.5)
                }
                .buttonStyle(.plain)
                .disabled(!isEnabled)
                .accessibilityAddTraits(isPicked ? .isSelected : [])
            }
        }
    }
}

// MARK: - The match

private struct PartyIntro: View {
    let session: PartySession

    var body: some View {
        let settings = session.settings
        VStack(spacing: 14) {
            Image(systemName: settings.format.symbol)
                .font(.system(size: 40, weight: .bold))
                .foregroundStyle(Theme.background)
                .frame(width: 96, height: 96)
                .background(Circle().fill(Theme.accent))
            Text(settings.format.title)
                .font(.system(size: 30, weight: .heavy, design: .rounded))
                .multilineTextAlignment(.center)
            Text(subtitle)
                .font(.headline)
                .foregroundStyle(Theme.mutedInk)
            if let detail {
                Text(detail)
                    .font(.system(.title3, design: .rounded).weight(.heavy))
                    .multilineTextAlignment(.center)
            }
        }
        .padding(.horizontal, 24)
    }

    private var subtitle: String {
        let settings = session.settings
        if settings.format == .duels { return "\(DuelsRules.warmupGames) warmup games, then the duels" }
        if settings.format.isRoyale {
            return "Rounds of \(RoyaleRules.gamesPerRound(settings.length)) games, the same for everyone"
        }
        return "\(settings.length.games) games, the same for everyone"
    }

    private var detail: String? {
        guard session.isInLineup else { return "You're in from the next match" }
        if let state = session.royale {
            guard state.isDuos, let entry = state.entry(of: session.me) else {
                return RoyaleText.cutLine(state.cut, isDuos: state.isDuos) + " each round"
            }
            let mates = entry.members.filter { $0 != session.me }.map { session.name(of: $0) }
            let team = DuelsRules.teamName(entry.id)
            return mates.isEmpty ? "You're on \(team)" : "You're on \(team) with \(mates.joined(separator: " and "))"
        }
        if let team = session.duels?.team(of: session.me) {
            let mates = team.members.filter { $0 != session.me }.map { session.name(of: $0) }
            return mates.isEmpty ? "You're on \(team.name)" : "You're on \(team.name) with \(mates.joined(separator: " and "))"
        }
        if let team = session.myTeam, session.settings.format == .teams { return "You're on \(team.title)" }
        if session.settings.usesHeadStart { return "Head start: you begin at tier \(session.myTier.rawValue)" }
        return nil
    }
}

/// Sitting a game out: back from another app, or arrived while a match was on.
private struct PartyWaiting: View {
    let session: PartySession

    var body: some View {
        VStack(spacing: 18) {
            VStack(spacing: 8) {
                ProgressView()
                Text(session.isInLineup ? "You're in for the next game" : "A match is on")
                    .font(.system(.title2, design: .rounded).weight(.heavy))
                Text(session.isInLineup ? "This one started without you." : "You're in the next one.")
                    .font(.subheadline)
                    .foregroundStyle(Theme.mutedInk)
            }
            if session.start != nil {
                PartyStandings(session: session, game: nil, showsAll: false)
            }
        }
        .padding(.horizontal, 16)
    }
}

/// The scoreboard. It comes up the moment this player finishes a game and fills in as the others
/// finish theirs; once everyone is in it stays up for a few seconds before the next game.
private struct PartyBoard: View {
    let session: PartySession

    private var index: Int { session.gameIndex }
    /// Others are still on this game.
    private var isLive: Bool { session.phase == .done }

    private var gameTitle: String {
        guard let plan = session.plan, plan.games.indices.contains(index) else { return "Game \(index + 1)" }
        return MiniGameRegistry.descriptor(for: plan.games[index]).title
    }

    /// The best score in the game so far.
    private var best: (name: String, points: Int)? {
        let results = session.table.results(game: index)
        guard let top = session.boardPlayers.compactMap({ id in results[id].map { (id, $0) } })
            .max(by: { a, b in
                a.1.base != b.1.base ? a.1.base < b.1.base : a.1.centiseconds > b.1.centiseconds
            }), top.1.base > 0 else { return nil }
        return (top.0 == session.me ? "You" : session.name(of: top.0), top.1.base)
    }

    var body: some View {
        VStack(spacing: 14) {
            VStack(spacing: 4) {
                Text(gameTitle)
                    .font(.system(.title2, design: .rounded).weight(.heavy))
                if let mine = session.table.result(player: session.me, game: index) {
                    PartyOwnResult(result: mine, detail: breakdown(mine))
                }
                if let best, !isLive {
                    Label("\(best.name) · \(best.points) of 100", systemImage: "rosette")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(Theme.mutedInk)
                        .lineLimit(1)
                }
            }
            if session.settings.format == .teams {
                PartyTeamScores(session: session, game: index)
            }
            PartyStandings(session: session, game: index, showsAll: false)
            HStack(spacing: 8) {
                if isLive { ProgressView() }
                Text(next)
                    .font(.subheadline.weight(.heavy))
                    .foregroundStyle(session.isHolding ? Theme.failure : Theme.mutedInk)
                    .multilineTextAlignment(.center)
            }
        }
        .padding(.horizontal, 16)
    }

    /// "60 × 2 double", when the points aren't simply the game's score.
    private func breakdown(_ result: PartyResult) -> String? {
        guard result.points != result.base else { return nil }
        var parts = ["\(result.base)"]
        if PartyRules.lateMultiplier(index: index, length: session.settings.length) > 1 { parts.append("2 double") }
        return parts.joined(separator: " × ")
    }

    private var next: String {
        if isLive {
            let left = session.stillPlaying.count
            return left > 0 ? "\(PartyText.players(left)) still playing" : "Everyone's in"
        }
        if session.isHolding { return "Waiting for players to come back" }
        let upcoming = index + 1
        let count = session.gameCount
        if upcoming < count {
            let double = PartyRules.lateMultiplier(index: upcoming, length: session.settings.length) > 1
            return "Next: game \(upcoming + 1) of \(count)" + (double ? " · counts double" : "")
        }
        if session.settings.format == .teams, session.leadingTeam == nil,
           upcoming < count + PartyRules.suddenDeathGames {
            return "Level! Sudden death next"
        }
        return "Final scores next"
    }
}

/// How this player's game went, above the scoreboard: a tick or a cross and the points it scored.
private struct PartyOwnResult: View {
    let result: PartyResult
    let detail: String?

    @State private var appeared = false

    private var color: Color { result.won ? Theme.success : Theme.failure }

    var body: some View {
        VStack(spacing: 2) {
            HStack(spacing: 10) {
                Image(systemName: result.won ? "checkmark" : "xmark")
                    .font(.system(size: 20, weight: .heavy))
                    .foregroundStyle(Theme.background)
                    .frame(width: 40, height: 40)
                    .background(Circle().fill(color))
                    .scaleEffect(appeared ? 1 : 0.4)
                Text("+\(result.points)")
                    .font(.system(size: 40, weight: .heavy, design: .rounded).monospacedDigit())
                    .foregroundStyle(color)
            }
            if let detail {
                Text(detail)
                    .font(.subheadline.weight(.semibold).monospacedDigit())
                    .foregroundStyle(Theme.mutedInk)
            }
        }
        .onAppear {
            withAnimation(.spring(response: 0.35, dampingFraction: 0.55)) { appeared = true }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(result.won ? "Won" : "Lost"), \(result.points) points")
    }
}

/// The two teams' totals, and what a game added to each.
private struct PartyTeamScores: View {
    let session: PartySession
    /// The game whose averages to show; nil shows the totals only.
    let game: Int?

    var body: some View {
        HStack(spacing: 10) {
            ForEach(PartyTeam.allCases) { team in
                let isMine = session.myTeam == team
                VStack(spacing: 2) {
                    Text(team.title)
                        .font(.subheadline.weight(.heavy))
                        .foregroundStyle(Theme.mutedInk)
                        .lineLimit(1)
                    Text("\(session.teamTotal(team))")
                        .font(.system(size: 44, weight: .heavy, design: .rounded).monospacedDigit())
                        .foregroundStyle(isMine ? Theme.accent : Theme.ink)
                    if let game {
                        Text("+\(session.teamScore(team, game: game)) average")
                            .font(.footnote.weight(.semibold).monospacedDigit())
                            .foregroundStyle(Theme.mutedInk)
                    }
                }
                .frame(maxWidth: .infinity)
                .padding(.vertical, 10)
                .background(Theme.surface, in: RoundedRectangle(cornerRadius: Theme.cornerRadius))
                .accessibilityElement(children: .combine)
            }
        }
    }
}

/// The players in order of points. With little room it shows the top three, you and the players
/// either side of you. While a game is on, a player still on it shows as playing and their points
/// drop in when they finish.
private struct PartyStandings: View {
    let session: PartySession
    /// The game whose points to show beside each total; nil shows totals only.
    let game: Int?
    let showsAll: Bool

    private struct Line: Identifiable {
        /// The player's ID, so a row slides to its new place when the order changes.
        let id: String
        let standing: PartyStanding
        /// Places were left out above this row.
        let skipsBefore: Bool
        let isFirst: Bool
    }

    private var lines: [Line] {
        let standings = session.standings
        let mine = standings.firstIndex { $0.id == session.me }
        let places = showsAll ? Array(standings.indices) : PartyRules.boardRows(count: standings.count, mine: mine)
        var result: [Line] = []
        for (position, place) in places.enumerated() {
            result.append(Line(id: standings[place].id, standing: standings[place],
                              skipsBefore: position > 0 && places[position - 1] != place - 1,
                              isFirst: position == 0))
        }
        return result
    }

    var body: some View {
        let rows = lines
        let playing = session.stillPlaying
        VStack(spacing: 0) {
            ForEach(rows) { line in
                VStack(spacing: 0) {
                    if line.skipsBefore {
                        Image(systemName: "ellipsis")
                            .font(.caption.weight(.heavy))
                            .foregroundStyle(Theme.mutedInk)
                            .frame(maxWidth: .infinity, minHeight: 18)
                    } else if !line.isFirst {
                        Divider().padding(.leading, 44)
                    }
                    row(line.standing, isPlaying: playing.contains(line.id))
                }
            }
        }
        .background(Theme.surface, in: RoundedRectangle(cornerRadius: Theme.cornerRadius))
        .animation(.spring(response: 0.4, dampingFraction: 0.8), value: rows.map(\.id))
    }

    private func row(_ standing: PartyStanding, isPlaying: Bool) -> some View {
        let isMe = standing.id == session.me
        let result = game.flatMap { session.table.result(player: standing.id, game: $0) }
        let team = session.settings.format == .teams ? session.lineup.first(where: { $0.id == standing.id })?.team : nil
        return HStack(spacing: 8) {
            Text("\(standing.rank)")
                .font(.system(.headline, design: .rounded).weight(.heavy).monospacedDigit())
                .foregroundStyle(standing.rank <= 3 ? Theme.warning : Theme.mutedInk)
                .frame(width: 28, alignment: .trailing)
            Text(isMe ? "You" : session.name(of: standing.id))
                .font(.body.weight(isMe ? .heavy : .medium))
                .foregroundStyle(isMe ? Theme.accent : Theme.ink)
                .lineLimit(1)
            if let team {
                Text(team == .left ? "L" : "R")
                    .font(.caption2.weight(.heavy))
                    .foregroundStyle(Theme.mutedInk)
                    .frame(width: 18, height: 18)
                    .background(Circle().fill(Theme.surfaceStrong))
                    .accessibilityLabel(team.title)
            }
            if !session.isPresent(standing.id) {
                Text("Away")
                    .font(.caption2.weight(.heavy))
                    .foregroundStyle(Theme.mutedInk)
            }
            Spacer(minLength: 4)
            if game != nil {
                if let result {
                    Text("+\(result.points)")
                        .font(.subheadline.weight(.semibold).monospacedDigit())
                        .foregroundStyle(result.won ? Theme.ink : Theme.mutedInk)
                        .transition(.scale(scale: 0.5).combined(with: .opacity))
                } else if isPlaying {
                    Text("Playing")
                        .font(.caption.weight(.heavy))
                        .foregroundStyle(Theme.accent)
                        .accessibilityLabel("Still playing")
                } else {
                    Text("–")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(Theme.mutedInk)
                }
            }
            Text("\(standing.total)")
                .font(.system(.headline, design: .rounded).weight(.heavy).monospacedDigit())
                .contentTransition(.numericText(value: Double(standing.total)))
                .frame(minWidth: 52, alignment: .trailing)
        }
        .padding(.horizontal, 12)
        .frame(minHeight: 40)
        .animation(.spring(response: 0.35, dampingFraction: 0.7), value: result?.points)
        .animation(.spring, value: standing.total)
        .accessibilityElement(children: .combine)
    }
}

// MARK: - Results

private struct PartyResults: View {
    let session: PartySession
    let onPlayAgain: () -> Void
    let onLobby: () -> Void
    let onLeave: () -> Void

    private var headline: String {
        switch session.settings.format {
        case .teams:
            return session.didWin ? "Your team wins!" : "\(session.winningTeam.title) wins"
        case .freeForAll:
            if session.didWin { return "You win!" }
            guard let winner = session.standings.first else { return "Match over" }
            return "\(session.name(of: winner.id)) wins"
        case .duels:
            if session.didWin { return "Your team wins!" }
            guard let winner = session.duels?.winner else { return "Match over" }
            return "\(winner.name) wins"
        case .royale, .royaleDuos:
            guard let state = session.royale, let winner = state.winner else { return "Match over" }
            if session.didWin { return state.isDuos ? "Your team wins!" : "You win!" }
            return "\(RoyaleText.name(winner, state, session)) wins"
        }
    }

    /// "You came 2nd with 840 points", or where this player's team finished.
    private var placing: String? {
        guard session.isInLineup else { return nil }
        if session.settings.format == .duels {
            guard let state = session.duels, let team = state.team(of: session.me),
                  let place = state.ranking.firstIndex(where: { $0.id == team.id }) else { return nil }
            return "\(team.name) finished \(PartyText.ordinal(place + 1)) of \(state.teams.count)"
        }
        if let state = session.royale {
            guard let entry = state.entry(of: session.me),
                  let place = state.ranking.firstIndex(where: { $0.id == entry.id }) else { return nil }
            let who = state.isDuos ? "Your team" : "You"
            return "\(who) finished \(PartyText.ordinal(place + 1)) of \(state.entries.count)"
        }
        guard let standing = session.myStanding else { return nil }
        return "You came \(PartyText.ordinal(standing.rank)) with \(standing.total) points"
    }

    var body: some View {
        ScrollView {
            VStack(spacing: 18) {
                VStack(spacing: 6) {
                    Text(headline)
                        .font(.system(size: 36, weight: .heavy, design: .rounded))
                        .foregroundStyle(session.didWin ? Theme.highlight : Theme.ink)
                        .multilineTextAlignment(.center)
                    Text(session.settings.title)
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(Theme.mutedInk)
                    if let placing {
                        Text(placing)
                            .font(.headline)
                            .foregroundStyle(Theme.mutedInk)
                    }
                }
                if session.settings.format == .teams {
                    PartyTeamScores(session: session, game: nil)
                }
                if session.settings.format == .duels, let state = session.duels {
                    DuelsTable(session: session, state: state, isFinal: true)
                    awards
                } else if let state = session.royale {
                    RoyaleTable(session: session, state: state)
                    awards
                } else {
                    awards
                    PartyStandings(session: session, game: nil, showsAll: true)
                }
            }
            .padding(.horizontal, 16)
            .padding(.top, 12)
            .padding(.bottom, 8)
        }
        .safeAreaInset(edge: .bottom) { footer }
    }

    @ViewBuilder
    private var awards: some View {
        let list = session.awards
        if !list.isEmpty {
            VStack(spacing: 0) {
                ForEach(Array(list.enumerated()), id: \.element.id) { index, award in
                    if index > 0 { Divider().padding(.leading, 44) }
                    HStack(spacing: 10) {
                        Image(systemName: award.kind.symbol)
                            .font(.headline)
                            .foregroundStyle(Theme.warning)
                            .frame(width: 24)
                        VStack(alignment: .leading, spacing: 1) {
                            Text(award.kind.title)
                                .font(.caption.weight(.heavy))
                                .foregroundStyle(Theme.mutedInk)
                            Text(award.player == session.me ? "You" : session.name(of: award.player))
                                .font(.body.weight(.heavy))
                                .lineLimit(1)
                        }
                        Spacer(minLength: 4)
                        Text(award.detail)
                            .font(.subheadline.monospacedDigit())
                            .foregroundStyle(Theme.mutedInk)
                            .lineLimit(1)
                    }
                    .padding(.horizontal, 12)
                    .frame(minHeight: 48)
                    .accessibilityElement(children: .combine)
                }
            }
            .background(Theme.surface, in: RoundedRectangle(cornerRadius: Theme.cornerRadius))
        }
    }

    private var footer: some View {
        VStack(spacing: 8) {
            if session.isHost {
                HStack(spacing: 12) {
                    Button(action: onLobby) {
                        Text("Lobby").frame(maxWidth: .infinity, minHeight: 56)
                    }
                    .buttonStyle(SecondaryButtonStyle())
                    Button(action: onPlayAgain) {
                        Text("Play again").frame(maxWidth: .infinity, minHeight: 56)
                    }
                    .buttonStyle(PrimaryButtonStyle())
                    .disabled(!session.canStart)
                }
            } else {
                Text("\(session.hostName) picks what's next")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(Theme.mutedInk)
                Button(action: onLeave) {
                    Text("Leave party").frame(maxWidth: .infinity, minHeight: 56)
                }
                .buttonStyle(SecondaryButtonStyle())
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 12)
        .background(Theme.background)
    }
}
