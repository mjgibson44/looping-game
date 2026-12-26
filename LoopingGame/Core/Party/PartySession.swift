import Foundation
import Observation

struct PartyConfig {
    /// "Teams · 15 games", before the first game.
    var introDuration: TimeInterval = 3
    /// Each game is shown frozen this long, on every phone at once, before it starts: the same
    /// Ready beat as a solo run.
    var countdownDuration: TimeInterval = RunConfig().readyDuration
    /// The scoreboard between games.
    var boardDuration: TimeInterval = 4
    /// Host: how long past the longest cap to wait for a result that is on its way.
    var resultGrace: TimeInterval = 3
    /// Hello is resent this often until the roster lists the player.
    var helloInterval: TimeInterval = 1
    /// Host: how often to say "still here".
    var beatInterval: TimeInterval = 1
    /// A host silent this long is replaced.
    var hostSilenceLimit: TimeInterval = 5
    /// A host known to be gone (left, switched apps, dropped) is replaced after this.
    var hostGoneWait: TimeInterval = 0.5
    /// The earliest joiner claims first; each later one waits this much longer, in case the one
    /// before them has gone too.
    var claimStagger: TimeInterval = 2
    /// A joiner who has found other players but no host makes a party of them after this.
    var hostlessWait: TimeInterval = 6
    /// A phone cut off from the party looks for it this long, and this much longer for every other
    /// player the party has (they are let back in one at a time), before it takes the party over.
    var relinkWait: TimeInterval = 8
    var relinkWaitPerPlayer: TimeInterval = 6
    var relinkWaitLimit: TimeInterval = 45
    /// The first in line takes the party over; each later one waits this much longer, in case
    /// the one before them has gone too.
    var relinkStagger: TimeInterval = 45
    /// A match with too few players left waits this long for someone to come back.
    var holdDuration: TimeInterval = 20
    /// Royale: after a round's last game, the round's table and who goes out stay up this long.
    var royaleRoundDuration: TimeInterval = 8
    /// Multi-duel: the names are shown, then turn green or red, then the verdict, in this long.
    var duelRevealDuration: TimeInterval = 4.5
    /// Multi-duel: after a round's last game, the damage and every team's health stay up this long.
    var duelStandingsDuration: TimeInterval = 6
    /// A banner ("Sam is now the host") stays up this long.
    var noticeDuration: TimeInterval = 3

    /// For a party over Game Center. There a phone's line to the host can die without a word, and
    /// the connection gives a silent line 4 seconds; only after that should a quiet host be
    /// replaced, or phones that are merely cut off would each make themselves the host.
    static var overGameCenter: PartyConfig {
        var config = PartyConfig()
        config.hostSilenceLimit = 8
        return config
    }

    /// For a party over the relay. There every phone has its own line to the server, so a host
    /// whose line drops is seen to go at once, and is usually back within a second or two: it
    /// gets that long before someone else takes the party over.
    static var overRelay: PartyConfig {
        var config = PartyConfig()
        config.hostGoneWait = 3
        return config
    }
}

/// A short banner over the party screen.
struct PartyNotice: Equatable {
    let id: Int
    let text: String
}

/// Remembers the party this phone is in, so the home screen can offer to rejoin it after the app
/// was closed.
enum PartyStore {
    private static let codeKey = "party.code"
    private static let dateKey = "party.joinedAt"
    /// A party not rejoined within this long is forgotten.
    static let rejoinWindow: TimeInterval = 20 * 60

    static func remember(_ code: String) {
        UserDefaults.standard.set(code, forKey: codeKey)
        UserDefaults.standard.set(Date().timeIntervalSince1970, forKey: dateKey)
    }

    static func forget() {
        UserDefaults.standard.removeObject(forKey: codeKey)
        UserDefaults.standard.removeObject(forKey: dateKey)
    }

    /// The code of a party worth offering to rejoin.
    static var rejoinCode: String? {
        guard let code = UserDefaults.standard.string(forKey: codeKey) else { return nil }
        let joined = UserDefaults.standard.double(forKey: dateKey)
        return Date().timeIntervalSince1970 - joined < rejoinWindow ? code : nil
    }
}

/// One phone's part in a party: the lobby, then matches of the same games for everyone, started
/// together and scored like a Points duel.
///
/// Every phone hears every result directly and keeps its own table, so the standings never depend
/// on one phone. The host only keeps the roster and the clock: who is in, what the settings are, and
/// when each game and scoreboard starts. That is what lets the host role pass to another phone the
/// moment the host leaves, switches apps or drops.
@Observable
final class PartySession {
    enum Role { case host, guest }

    enum Phase: Equatable {
        /// A guest looking for the party (or getting back into it).
        case searching
        case lobby
        /// The match is starting.
        case intro
        /// The game is on screen but frozen, on every phone at once.
        case countdown
        case playing
        /// Finished this game; waiting for the others.
        case done
        /// The scoreboard between games.
        case board
        /// Sitting this game out: back from another app, or arrived mid-match.
        case waiting
        case results
        /// The line dropped.
        case disconnected
    }

    let config: PartyConfig
    let code: String
    let me: PartyPlayerID
    private let myName: String
    private let myRating: Int

    private(set) var phase: Phase
    private(set) var roster: PartyRoster?
    private(set) var stage = PartyStage.lobby
    /// Seconds since the stage began, on this phone.
    private(set) var stageElapsed: TimeInterval = 0
    private(set) var notice: PartyNotice?
    /// The other players connected right now.
    private(set) var peers: Set<PartyPlayerID> = []
    /// Players who have switched away from the app.
    private(set) var away: Set<PartyPlayerID> = []
    /// This phone's app is in the background.
    private(set) var isAway = false
    /// What is in the way of finding the party (Game Center's refusal, in words), or nil.
    private(set) var linkTrouble: String?
    /// The party has been found and this phone is still connecting to the players in it.
    private(set) var isLinking = false
    /// TEMPORARY, see `PartyConnection.journal`. Not observed: the view that shows it redraws by
    /// the clock.
    var linkJournal: [String] { connection.journal }
    var linkStanding: String { connection.standing }

    // The match
    private(set) var start: PartyStart?
    private(set) var plan: PartyPlan?
    private(set) var table = PartyTable()
    /// The game being played, or the one the scoreboard is for.
    private(set) var gameIndex = 0
    private(set) var current: MiniGameDescriptor?
    /// Increments for every game started; views use it as their identity.
    private(set) var play = 0
    private(set) var gameSeed: UInt64 = 0
    /// Play time of the game on screen (excludes the countdown).
    private(set) var gameElapsed: TimeInterval = 0
    /// Head start: the tier this player is on.
    private(set) var myTier = Tier.one
    /// How this player's last game went, for the card shown while the others finish.
    private(set) var lastResult: PartyResult?
    /// Multi-duel: the match as it stands after the games that are over.
    private(set) var duels: DuelsState?
    /// Royale: the match as it stands after the games that are over.
    private(set) var royale: RoyaleState?

    private let connection: PartyConnection
    private var names: [PartyPlayerID: String] = [:]
    private var hellos: [PartyPlayerID: PartyHello] = [:]
    /// Players who said they were leaving.
    private var gone: Set<PartyPlayerID> = []
    /// Players who came back (or arrived) while the current game was on, and are sitting it out.
    private var sitting: Set<PartyPlayerID> = []
    private var needsHello: Bool
    private var resendsResults = false
    private var helloRemaining: TimeInterval = 0
    private var beatRemaining: TimeInterval = 0
    private var hostSilence: TimeInterval = 0
    private var hostlessElapsed: TimeInterval = 0
    /// Cut off from the party, with the connection looking for it again.
    private var relinks = false
    /// Host, over the relay: this phone's own line dropped, so once it is back the others are
    /// sent what they may have missed from it (`catchUp`).
    private var hostWasCutOff = false
    private var relinkElapsed: TimeInterval = 0
    private var phaseRemaining: TimeInterval = 0
    private var noticeRemaining: TimeInterval = 0
    private var noticeCount = 0
    private var reportedQuality: Double?
    private var tickTask: Task<Void, Never>?

    init(connection: PartyConnection, role: Role, code: String, config: PartyConfig = PartyConfig(),
         rating: Int = PartySkill.localRating) {
        self.connection = connection
        self.config = config
        self.code = code
        me = connection.localID
        myName = connection.localName
        myRating = rating
        needsHello = role == .guest
        phase = role == .host ? .lobby : .searching
        names[connection.localID] = connection.localName
        if role == .host {
            roster = PartyRoster(hostID: me, players: [
                PartyPlayer(id: me, name: myName, rating: rating, team: .left, order: 0)
            ])
        }
        connection.onMessage = { [weak self] message, sender in self?.handle(message, from: sender) }
        connection.onPeersChanged = { [weak self] in self?.peersChanged() }
        connection.onStatusChanged = { [weak self] in self?.statusChanged() }
        connection.setOpen(role == .host)
        connection.start()
        peers = connection.peers
    }

    // MARK: Who and what

    var isHost: Bool { roster?.hostID == me && connection.status != .failed }
    var hostName: String { roster.map { name(of: $0.hostID) } ?? "" }

    /// The lobby's players, in joining order.
    var players: [PartyPlayer] { (roster?.players ?? []).sorted { $0.order < $1.order } }

    /// The match's settings while one is on; the lobby's otherwise.
    var settings: PartySettings { start?.settings ?? roster?.settings ?? PartySettings() }

    func name(of id: PartyPlayerID) -> String {
        id == me ? myName : (roster?.player(id)?.name ?? names[id] ?? "Player")
    }

    /// Connected and looking at the app.
    func isPresent(_ id: PartyPlayerID) -> Bool {
        if id == me { return !isAway && connection.status != .failed }
        return peers.contains(id) && !away.contains(id) && !gone.contains(id)
    }

    /// The match's players, in joining order.
    var lineup: [PartyLineupEntry] { start?.lineup ?? [] }
    var isInLineup: Bool { lineup.contains { $0.id == me } }

    /// The players the scoreboard lists: the lineup, less anyone who left for good.
    var boardPlayers: [PartyPlayerID] {
        lineup.map(\.id).filter { id in id == me || !gone.contains(id) }
    }

    var standings: [PartyStanding] { table.standings(of: boardPlayers) }
    var myStanding: PartyStanding? { standings.first { $0.id == me } }

    func members(of team: PartyTeam) -> [PartyPlayerID] { lineup.filter { $0.team == team }.map(\.id) }
    func teamTotal(_ team: PartyTeam) -> Int { table.teamTotal(members: members(of: team)) }
    func teamScore(_ team: PartyTeam, game: Int) -> Int { table.teamScore(game: game, members: members(of: team)) }
    var myTeam: PartyTeam? { lineup.first { $0.id == me }?.team }

    /// The team in front, or nil while they are level.
    var leadingTeam: PartyTeam? {
        let left = teamTotal(.left), right = teamTotal(.right)
        return left == right ? nil : left > right ? .left : .right
    }

    /// The team that won a finished match. Still level after sudden death: the quicker team.
    var winningTeam: PartyTeam {
        if let leadingTeam { return leadingTeam }
        let left = table.teamCentiseconds(members: members(of: .left))
        let right = table.teamCentiseconds(members: members(of: .right))
        return right < left ? .right : .left
    }

    var didWin: Bool {
        switch settings.format {
        case .teams: myTeam == winningTeam
        case .freeForAll: myStanding?.rank == 1
        case .duels: duels?.winner?.members.contains(me) ?? false
        case .royale, .royaleDuos: royale?.winner?.members.contains(me) ?? false
        }
    }

    var awards: [PartyAward] {
        PartyAward.all(table: table, players: boardPlayers, games: plan?.games ?? [])
    }

    var gameCount: Int { settings.length.games }
    /// The match went past its last game because the teams were level.
    var isSuddenDeath: Bool { start != nil && !settings.format.isSealed && gameIndex >= gameCount }

    /// The tier this player plays game `index` at.
    func tier(forGame index: Int) -> Tier {
        // Head start and Multi-duel give every player their own tier, and Royale's goes by round.
        settings.usesHeadStart || settings.format.isSealed
            ? myTier : PartyRules.scheduleTier(index: index, length: settings.length)
    }

    var currentTier: Tier { tier(forGame: gameIndex) }

    /// Seconds the game on screen may run.
    var currentLimit: TimeInterval {
        current.map { PartyRules.timeLimit(game: $0, tier: currentTier) } ?? 0
    }

    /// The lineup's players who are here to play the next game.
    private var activePlayers: [PartyLineupEntry] {
        lineup.filter { isPresent($0.id) }
    }

    /// Enough players are here for the match to go on.
    var isViable: Bool {
        let active = activePlayers
        switch settings.format {
        case .freeForAll, .duels, .royale, .royaleDuos: return active.count >= 2
        case .teams: return PartyTeam.allCases.allSatisfy { team in active.contains { $0.team == team } }
        }
    }

    /// Whether a player plays the next game. Multi-duel: only the teams whose duel is still open.
    /// Royale: only those still in.
    private func plays(_ id: PartyPlayerID) -> Bool {
        duels?.plays(id) ?? royale?.plays(id) ?? true
    }

    /// How long the scoreboard after the current game stays up before the next game.
    var boardTime: TimeInterval {
        if let royale { return royale.roundJustEnded ? config.royaleRoundDuration : config.boardDuration }
        guard settings.format == .duels, let duels else { return config.boardDuration }
        let showsStandings = duels.roundJustEnded || duels.warmupJustEnded
        return config.duelRevealDuration + (showsStandings ? config.duelStandingsDuration : 0)
    }

    /// The match is waiting for players to come back before its next game.
    var isHolding: Bool {
        if case .board = stage { return stageElapsed > boardTime + 1 && !isViable }
        return false
    }

    /// The players the current game is waiting for: everyone here, less anyone sitting it out.
    private var expected: [PartyPlayerID] {
        activePlayers.map(\.id).filter { id in
            guard plays(id) else { return false }
            return id == me ? phase != .waiting : !sitting.contains(id)
        }
    }

    /// How many of the players in this game have finished it, and how many there are.
    var progress: (finished: Int, playing: Int) {
        let results = table.results(game: gameIndex)
        let playing = expected.filter { results[$0] == nil }.count
        return (results.count, results.count + playing)
    }

    /// The players still on the game being played, for the scoreboard that fills in as they finish.
    var stillPlaying: Set<PartyPlayerID> {
        guard case .game(let index) = stage else { return [] }
        let results = table.results(game: index)
        return Set(expected.filter { results[$0] == nil })
    }

    /// Host, in the lobby: the match can start.
    var canStart: Bool {
        guard isHost, let roster else { return false }
        let present = roster.players.filter { isPresent($0.id) }
        switch roster.settings.format {
        case .freeForAll: return present.count >= 2
        case .teams: return PartyTeam.allCases.allSatisfy { team in present.contains { $0.team == team } }
        case .royale: return present.count >= 2
        case .duels, .royaleDuos: return DuelsRules.canStart(pairs: present.map(\.pair))
        }
    }

    /// Context for the game on screen. Calls from an old game are ignored.
    func context() -> MiniGameContext {
        let play = play
        return MiniGameContext(
            difficulty: currentTier.difficulty,
            seed: gameSeed,
            finish: { [weak self] result in self?.finish(play: play, result: result) },
            penalize: { _ in },
            rules: MiniGameRules(bonuses: false, scored: true),
            score: { [weak self] quality in self?.score(play: play, quality: quality) }
        )
    }

    // MARK: Clock

    func startClock() {
        guard tickTask == nil else { return }
        tickTask = Task { [weak self] in
            let clock = ContinuousClock()
            var last = clock.now
            while !Task.isCancelled {
                try? await Task.sleep(for: .milliseconds(33))
                let now = clock.now
                let elapsed = now - last
                last = now
                guard let self else { return }
                let seconds = Double(elapsed.components.seconds) + Double(elapsed.components.attoseconds) / 1e18
                // The clock keeps counting while the app is suspended; don't play that back in one step.
                self.advance(by: min(seconds, 0.5))
            }
        }
    }

    func stopClock() {
        tickTask?.cancel()
        tickTask = nil
    }

    func advance(by dt: TimeInterval) {
        if notice != nil {
            noticeRemaining -= dt
            if noticeRemaining <= 0 { notice = nil }
        }
        stageElapsed += dt
        if needsHello {
            helloRemaining -= dt
            if helloRemaining <= 0 {
                helloRemaining = config.helloInterval
                if !connection.peers.isEmpty { sayHello() }
            }
        }
        switch phase {
        case .countdown:
            phaseRemaining -= dt
            if phaseRemaining <= 0 { phase = .playing }
        case .playing:
            gameElapsed += dt
            // Nobody stalls the party: out of time is a loss.
            if gameElapsed >= currentLimit { complete(.failure) }
        default:
            break
        }
        guard connection.status != .failed, !isAway else { return }
        if relinks {
            relinkTick(dt)
        } else if isHost {
            hostTick(dt)
        } else {
            followerTick(dt)
        }
    }

    // MARK: Lobby actions

    /// Host: changes what the lobby shows and tells everyone.
    private func updateRoster(_ change: (inout PartyRoster) -> Void) {
        guard isHost, var roster else { return }
        change(&roster)
        roster.revision += 1
        self.roster = roster
        connection.send(.roster(roster))
    }

    func setFormat(_ format: PartyFormat) {
        guard stage == .lobby, roster?.settings.format != format else { return }
        updateRoster { roster in
            roster.settings.format = format
            if format == .teams || format.usesPairs { Self.deal(&roster) }
        }
    }

    func setLength(_ length: PartyLength) {
        guard stage == .lobby else { return }
        updateRoster { $0.settings.length = length }
    }

    func setHeadStart(_ on: Bool) {
        guard stage == .lobby else { return }
        updateRoster { $0.settings.headStart = on }
    }

    /// Host: deals the teams again by solo best.
    func rebalance() {
        guard stage == .lobby else { return }
        updateRoster { Self.deal(&$0) }
    }

    private static func deal(_ roster: inout PartyRoster) {
        let rated = roster.players.map { (id: $0.id, rating: $0.rating) }
        let teams = PartyRules.dealTeams(rated)
        let pairs = DuelsRules.dealPairs(rated)
        for index in roster.players.indices {
            roster.players[index].team = teams[roster.players[index].id] ?? .left
            roster.players[index].pair = pairs[roster.players[index].id] ?? 0
        }
    }

    /// Moves this player to the other team.
    func switchTeam() {
        guard stage == .lobby, let roster else { return }
        if isHost {
            switchTeam(of: me)
        } else {
            connection.send(.request(.switchTeam), to: roster.hostID)
        }
    }

    private func switchTeam(of player: PartyPlayerID) {
        guard stage == .lobby else { return }
        updateRoster { roster in
            guard let index = roster.players.firstIndex(where: { $0.id == player }) else { return }
            if roster.settings.format.usesPairs {
                let others = roster.players.filter { $0.id != player }.map(\.pair)
                roster.players[index].pair = DuelsRules.nextPair(after: roster.players[index].pair, pairs: others)
            } else {
                roster.players[index].team = roster.players[index].team.other
            }
        }
    }

    /// Host: starts a match with everyone who is here. Also restarts one that is on.
    func startMatch() {
        guard canStart, var roster else { return }
        roster.matchNumber += 1
        roster.inMatch = true
        roster.revision += 1
        self.roster = roster
        let settings = roster.settings
        let playing = roster.players.sorted { $0.order < $1.order }.filter { isPresent($0.id) }
        // Teams of two are lettered in order, whatever gaps players who left have made.
        let pairs = Set(playing.map(\.pair)).sorted()
        let lineup = playing.map { player in
            PartyLineupEntry(
                id: player.id, team: player.team,
                startTier: settings.usesHeadStart || settings.format == .duels
                    ? PartyRules.startTier(soloTier: PartySkill.tier(rating: player.rating)).rawValue : 1,
                pair: pairs.firstIndex(of: player.pair) ?? 0
            )
        }
        let start = PartyStart(match: roster.matchNumber, seed: UInt64.random(in: .min ... .max),
                               settings: settings, lineup: lineup)
        connection.send(.roster(roster))
        connection.send(.start(start))
        begin(start)
    }

    /// Host: ends the match for everyone and goes back to the lobby.
    func backToLobby() {
        guard isHost, stage != .lobby else { return }
        updateRoster { roster in
            roster.inMatch = false
            // Whoever dropped during the match is no longer in the party.
            roster.players.removeAll { $0.id != self.me && !self.peers.contains($0.id) }
        }
        enterLobby()
    }

    /// Leaves the party for good.
    func leave() {
        stopClock()
        handOverHost()
        connection.send(.leave)
        connection.disconnect()
        PartyStore.forget()
    }

    /// Looks for the party again after the line dropped.
    func rejoin() {
        guard phase == .disconnected else { return }
        relinks = false
        needsHello = true
        resendsResults = true
        helloRemaining = 0
        hostlessElapsed = 0
        phase = .searching
        connection.reconnect()
    }

    /// The app went to the background, or came back.
    func setAway(_ nowAway: Bool) {
        guard nowAway != isAway else { return }
        if nowAway {
            connection.note("app left the front")
            // The clock is shared, so the game can't wait: it ends here with what was scored.
            if phase == .countdown || phase == .playing { complete(.failure) }
            handOverHost()
            isAway = true
            connection.send(.away(true))
        } else {
            isAway = false
            // A search does not always outlive the time in the background.
            connection.refresh()
            connection.send(.away(false))
            if connection.status == .failed {
                linkLost()
                rejoin()
            } else if let roster, roster.players.count > 1, connection.peers.isEmpty {
                // Game Center dropped this phone while it was away without saying so.
                linkLost()
                rejoin()
            } else if start != nil, stage != .lobby {
                phase = phase(for: stage)
                if phase == .waiting { say("Welcome back. You're in for the next game.") }
            }
        }
    }

    // MARK: Game events

    /// The game on screen ended.
    func finish(play: Int, result: MiniGameResult) {
        guard play == self.play, phase == .playing else { return }
        complete(result)
    }

    func score(play: Int, quality: Double) {
        guard play == self.play, phase == .playing else { return }
        reportedQuality = quality
    }

    /// Scores the game on screen, tells everyone and waits for the scoreboard.
    private func complete(_ result: MiniGameResult) {
        guard phase == .playing || phase == .countdown, let game = current, let start else { return }
        let tier = currentTier
        let base = PointsScoring.points(for: result, game: game, tier: tier, elapsed: gameElapsed,
                                        reported: reportedQuality)
        let entry = PartyResult(
            base: base,
            points: PartyRules.points(base: base, index: gameIndex, settings: start.settings),
            centiseconds: Int((gameElapsed * 100).rounded()),
            won: result == .success,
            tier: tier.rawValue
        )
        table.record(entry, player: me, game: gameIndex)
        if start.settings.usesHeadStart { myTier = PartyRules.moved(myTier, won: entry.won) }
        lastResult = entry
        phase = .done
        connection.send(.result(match: start.match, index: gameIndex, result: entry))
    }

    // MARK: Messages

    private func sayHello() {
        connection.note("hello sent")
        connection.send(.hello(PartyHello(version: PartyRules.protocolVersion, name: myName, rating: myRating)))
    }

    private func handle(_ message: PartyMessage, from sender: PartyPlayerID) {
        let fromHost = sender == roster?.hostID
        if fromHost { hostSilence = 0 }
        switch message {
        case .hello(let hello):
            away.remove(sender)
            gone.remove(sender)
            sitOut(sender)
            names[sender] = hello.name
            hellos[sender] = hello
            guard isHost, hello.version == PartyRules.protocolVersion else {
                if isHost { connection.note("hello from \(hello.name), version \(hello.version): not let in") }
                return
            }
            connection.note("hello from \(hello.name)")
            welcome(sender, hello)
        case .roster(let new):
            receive(new, from: sender)
        case .beat(let epoch):
            // A host from before a handover is still talking: show it the party as it is now.
            if isHost, let roster, epoch < roster.epoch { connection.send(.roster(roster), to: sender) }
        case .start(let start):
            guard fromHost, start.match > (self.start?.match ?? 0) else { return }
            begin(start)
        case .game(let match, let index):
            guard fromHost, match == start?.match, Self.rank(.game(index)) > Self.rank(stage) else { return }
            beginGame(index)
        case .result(let match, let index, let result):
            guard match == start?.match else { return }
            table.record(result, player: sender, game: index)
        case .board(let match, let index, let sealed):
            guard fromHost, match == start?.match, Self.rank(.board(index)) > Self.rank(stage) else { return }
            showBoard(index, sealed: sealed)
        case .finish(let match):
            guard fromHost, match == start?.match, stage != .results else { return }
            showResults()
        case .sync(let sync):
            guard fromHost else { return }
            restore(sync)
        case .away(let isAway):
            if isAway {
                away.insert(sender)
            } else {
                away.remove(sender)
                sitOut(sender)
                // They may have missed a lot: bring them up to date.
                if isHost, let roster {
                    connection.send(.roster(roster), to: sender)
                    if let sync = currentSync { connection.send(.sync(sync), to: sender) }
                }
            }
        case .leave:
            away.remove(sender)
            gone.insert(sender)
            if isHost {
                updateRoster { roster in roster.players.removeAll { $0.id == sender } }
            }
        case .request(.switchTeam):
            guard isHost else { return }
            switchTeam(of: sender)
        }
    }

    /// A player who turns up in the middle of a game joins the next one; this game doesn't wait for them.
    private func sitOut(_ player: PartyPlayerID) {
        if case .game(let index) = stage, table.result(player: player, game: index) == nil {
            sitting.insert(player)
        }
    }

    /// Host: lets a player in (or back in) and brings them up to date.
    private func welcome(_ player: PartyPlayerID, _ hello: PartyHello) {
        guard var roster else { return }
        if let index = roster.players.firstIndex(where: { $0.id == player }) {
            roster.players[index].name = hello.name
            roster.players[index].rating = hello.rating
        } else {
            guard roster.players.count < PartyRules.maxPlayers else { return }
            roster.players.append(PartyPlayer(
                id: player, name: hello.name, rating: hello.rating,
                team: PartyRules.teamToJoin(roster.players),
                order: (roster.players.map(\.order).max() ?? -1) + 1,
                pair: DuelsRules.pairToJoin(roster.players.map(\.pair))
            ))
        }
        roster.revision += 1
        self.roster = roster
        connection.send(.roster(roster))
        if let sync = currentSync { connection.send(.sync(sync), to: player) }
    }

    private func receive(_ new: PartyRoster, from sender: PartyPlayerID) {
        if let old = roster, !new.outranks(old) {
            if new == old, new.contains(me) { acknowledged() }
            // Someone is behind (an old host back from a break): show them the party as it is now.
            if isHost, old.outranks(new) { connection.send(.roster(old), to: sender) }
            return
        }
        let old = roster
        roster = new
        for player in new.players { names[player.id] = player.name }
        connection.note("roster in: \(new.players.count) players, \(new.contains(me) ? "lists" : "does not list") this phone")
        hostSilence = 0
        connection.setOpen(new.hostID == me)
        if new.contains(me) {
            acknowledged()
        } else {
            // This party doesn't know this phone yet (two groups found each other): ask to be let in.
            needsHello = true
            helloRemaining = 0
        }
        if let old, old.hostID != new.hostID, old.hostID != "" || new.hostID == me {
            say(new.hostID == me ? "You are now the host" : "\(name(of: new.hostID)) is now the host")
        }
        if !new.inMatch {
            if stage != .lobby || phase == .searching { enterLobby() }
        } else if phase == .searching || phase == .lobby {
            // A match is on. Its start (or a sync, for a late arrival) follows.
            phase = start?.match == new.matchNumber ? phase(for: stage) : .waiting
        }
    }

    /// The roster lists this player: stop saying hello, and after a reconnect send again whatever
    /// the others may have missed.
    private func acknowledged() {
        needsHello = false
        relinks = false
        guard resendsResults, let start else { return }
        resendsResults = false
        for (game, result) in table.results(of: me) {
            connection.send(.result(match: start.match, index: game, result: result))
        }
    }

    private func peersChanged() {
        let arrived = connection.peers.subtracting(peers)
        peers = connection.peers
        isLinking = connection.isConnecting
        away.formIntersection(peers)
        // In the lobby a player who drops is simply gone; in a match their place is kept. A host
        // that is cut off itself (over the relay) cannot tell who has gone until it is back.
        if isHost, connection.status == .connected, stage == .lobby, let roster,
           roster.players.contains(where: { $0.id != me && !peers.contains($0.id) }) {
            updateRoster { roster in roster.players.removeAll { $0.id != self.me && !self.peers.contains($0.id) } }
        }
        catchUp(arrived)
    }

    /// Players who have just come into reach, for the first time or after their line or this
    /// phone's dropped, never got what was sent meanwhile. They are sent this phone's results of
    /// the match again, which is harmless to a phone that already has them. A host whose own line
    /// dropped also sends the party and the match as they stand: the others never lost theirs, so
    /// they will not say hello and be brought up to date that way.
    private func catchUp(_ arrived: Set<PartyPlayerID>) {
        guard !arrived.isEmpty else { return }
        if let start, stage != .lobby {
            // Everyone at once (this phone is the one that was away): one message each to them all.
            let everyone = arrived == peers
            for (game, result) in table.results(of: me) {
                let message = PartyMessage.result(match: start.match, index: game, result: result)
                if everyone {
                    connection.send(message)
                } else {
                    for player in arrived { connection.send(message, to: player) }
                }
            }
        }
        guard isHost, hostWasCutOff, connection.status == .connected, let roster else { return }
        hostWasCutOff = false
        for player in arrived where roster.contains(player) {
            connection.send(.roster(roster), to: player)
            if let sync = currentSync { connection.send(.sync(sync), to: player) }
        }
    }

    private func statusChanged() {
        linkTrouble = connection.trouble
        isLinking = connection.isConnecting
        if connection.status == .failed {
            linkLost()
        } else if connection.status == .searching {
            if isHost { hostWasCutOff = true }
            relink()
        }
    }

    /// This phone was in the party and every line to it has gone (over Game Center the party hangs
    /// together through the host's phone, so that is all it takes). The connection is already
    /// looking for the party again. The game on screen carries on; once the party is found this
    /// phone says hello afresh and sends its results again, and if nobody turns up it takes the
    /// party over when its turn comes (`relinkTick`).
    private func relink() {
        guard roster != nil, !relinks, !isHost, phase != .searching, phase != .disconnected else { return }
        relinks = true
        relinkElapsed = 0
        needsHello = true
        resendsResults = true
        helloRemaining = 0
        say("Reconnecting")
    }

    /// Cut off and looking for the party. Whoever finds it says hello and is let back in. If it
    /// stays lost, the host has gone and taken the party's lines with it: the players take the
    /// party over in turn, the party's host first (if it was named after the lines went, say by a
    /// host that switched apps) and then in joining order. Each waits long enough for the one
    /// before to have let everyone back in, because two phones that both take over split the party.
    private func relinkTick(_ dt: TimeInterval) {
        guard let roster, connection.peers.isEmpty else {
            relinkElapsed = 0
            return
        }
        relinkElapsed += dt
        // The phone the last line went to is the one that has gone: it is not in line.
        let lost = connection.lastLink
        var order = roster.players.sorted { $0.order < $1.order }.map(\.id)
            .filter { $0 != roster.hostID && $0 != lost }
        if roster.hostID != lost { order.insert(roster.hostID, at: 0) }
        guard let turn = order.firstIndex(of: me) else { return }
        let others = Double(max(roster.players.count - 2, 0))
        let wait = min(config.relinkWait + others * config.relinkWaitPerPlayer, config.relinkWaitLimit)
        guard relinkElapsed >= wait + Double(turn) * config.relinkStagger else { return }
        relinks = false
        needsHello = false
        resendsResults = false
        claimHost()
    }

    private func linkLost() {
        guard phase != .disconnected else { return }
        relinks = false
        if phase == .countdown || phase == .playing { complete(.failure) }
        // Someone else takes over as host; this phone comes back as an ordinary player.
        if roster?.hostID == me, (roster?.players.count ?? 0) > 1 { roster?.hostID = "" }
        phase = .disconnected
    }

    private func say(_ text: String) {
        noticeCount += 1
        notice = PartyNotice(id: noticeCount, text: text)
        noticeRemaining = config.noticeDuration
    }

    // MARK: Match

    /// Stages in the order a match goes through them, so an old or repeated message never moves a
    /// phone backwards.
    private static func rank(_ stage: PartyStage) -> Int {
        switch stage {
        case .lobby: return -1
        case .intro: return 0
        case .game(let index): return 1 + 2 * index
        case .board(let index): return 2 + 2 * index
        case .results: return Int.max
        }
    }

    /// The screen for a stage, for a phone that walks into it.
    private func phase(for stage: PartyStage) -> Phase {
        switch stage {
        case .lobby:
            return .lobby
        case .intro:
            return .intro
        case .game(let index):
            if phase == .countdown || phase == .playing, gameIndex == index { return phase }
            return table.result(player: me, game: index) != nil ? .done : .waiting
        case .board:
            return .board
        case .results:
            return .results
        }
    }

    private func begin(_ start: PartyStart) {
        self.start = start
        plan = PartyPlan(seed: start.seed, count: start.settings.plannedGames)
        table = PartyTable()
        stage = .intro
        stageElapsed = 0
        gameIndex = 0
        current = nil
        lastResult = nil
        myTier = Tier(rawValue: start.lineup.first { $0.id == me }?.startTier ?? 1) ?? .one
        refreshDuels()
        phase = .intro
    }

    /// Multi-duel: works the match out again from the games that are over. This player's tier is
    /// the one it gives them, so every phone agrees on it.
    private func refreshDuels() {
        duels = nil
        royale = nil
        guard let start else { return }
        if start.settings.format == .duels {
            let state = DuelsState.replay(start: start, table: table, games: table.sealedCount)
            duels = state
            if state.team(of: me) != nil { myTier = state.tier(of: me) }
        } else if start.settings.format.isRoyale {
            let state = RoyaleState.replay(start: start, table: table, games: table.sealedCount)
            royale = state
            myTier = state.tier
        }
    }

    private func beginGame(_ index: Int) {
        guard let plan, plan.games.indices.contains(index) else { return }
        stage = .game(index)
        stageElapsed = 0
        gameIndex = index
        lastResult = nil
        sitting = []
        // Multi-duel: a team whose duel is settled, or that sits the round out, watches. Royale:
        // so does anyone who is out.
        guard isInLineup, !isAway, plays(me) else {
            phase = .waiting
            return
        }
        current = MiniGameRegistry.descriptor(for: plan.games[index])
        gameSeed = plan.seeds[index]
        play += 1
        gameElapsed = 0
        reportedQuality = nil
        phase = .countdown
        phaseRemaining = config.countdownDuration
    }

    private func showBoard(_ index: Int, sealed: [PartyPlayerID: PartyResult]? = nil) {
        // Still playing when the scoreboard comes up: the game ends as it stands.
        if phase == .countdown || phase == .playing { complete(.failure) }
        if let sealed {
            table.seal(game: index, results: sealed)
            refreshDuels()
        }
        stage = .board(index)
        stageElapsed = 0
        gameIndex = index
        phase = .board
    }

    private func showResults() {
        if phase == .countdown || phase == .playing { complete(.failure) }
        stage = .results
        stageElapsed = 0
        phase = .results
    }

    private func enterLobby() {
        stage = .lobby
        stageElapsed = 0
        start = nil
        plan = nil
        current = nil
        lastResult = nil
        table = PartyTable()
        duels = nil
        royale = nil
        phase = .lobby
    }

    /// The match as it stands, for a player who walks into it.
    private var currentSync: PartySync? {
        guard let start, stage != .lobby else { return nil }
        return PartySync(start: start, stage: stage, table: table)
    }

    private func restore(_ sync: PartySync) {
        guard sync.start.match >= (start?.match ?? 0) else { return }
        if start?.match != sync.start.match { begin(sync.start) }
        table.merge(sync.table)
        refreshDuels()
        // Head start: the tier follows from the games already played.
        if sync.start.settings.usesHeadStart {
            var tier = Tier(rawValue: sync.start.lineup.first { $0.id == me }?.startTier ?? 1) ?? .one
            for (_, result) in table.results(of: me) { tier = PartyRules.moved(tier, won: result.won) }
            myTier = tier
        }
        guard Self.rank(sync.stage) > Self.rank(stage) else { return }
        stage = sync.stage
        stageElapsed = 0
        switch sync.stage {
        case .game(let index), .board(let index): gameIndex = index
        default: break
        }
        phase = phase(for: sync.stage)
    }

    // MARK: Host

    private func hostTick(_ dt: TimeInterval) {
        beatRemaining -= dt
        if beatRemaining <= 0 {
            beatRemaining = config.beatInterval
            connection.send(.beat(epoch: roster?.epoch ?? 0))
        }
        guard let start else { return }
        switch stage {
        case .lobby, .results:
            break
        case .intro:
            if stageElapsed >= config.introDuration { hostStartGame(0) }
        case .game(let index):
            if everyoneIsIn(index) || stageElapsed >= deadline(forGame: index) {
                // The host's own game ends first, so its result is among the ones it seals.
                if phase == .countdown || phase == .playing { complete(.failure) }
                let sealed = start.settings.format.isSealed ? table.results(game: index) : nil
                connection.send(.board(match: start.match, index: index, sealed: sealed))
                showBoard(index, sealed: sealed)
            }
        case .board(let index):
            guard stageElapsed >= boardTime else { return }
            if isViable {
                hostAfterBoard(index)
            } else if stageElapsed >= boardTime + config.holdDuration {
                // Nobody came back.
                backToLobby()
                say("Not enough players to carry on")
            }
        }
    }

    private func hostStartGame(_ index: Int) {
        guard let start else { return }
        connection.send(.game(match: start.match, index: index))
        beginGame(index)
    }

    private func hostAfterBoard(_ index: Int) {
        guard let start else { return }
        let next = index + 1
        if start.settings.format.isSealed {
            // The match runs until one team (or player) is left.
            let isOver = duels?.isOver ?? royale?.isOver ?? true
            if isOver || plan?.games.indices.contains(next) != true {
                connection.send(.finish(match: start.match))
                showResults()
            } else {
                hostStartGame(next)
            }
            return
        }
        let count = start.settings.length.games
        if next < count {
            hostStartGame(next)
        } else if start.settings.format == .teams, leadingTeam == nil, next < count + PartyRules.suddenDeathGames {
            // Level after the last game: sudden death.
            hostStartGame(next)
        } else {
            connection.send(.finish(match: start.match))
            showResults()
        }
    }

    /// Every player who is here has finished game `index`.
    private func everyoneIsIn(_ index: Int) -> Bool {
        guard phase != .countdown, phase != .playing else { return false }
        let results = table.results(game: index)
        return expected.allSatisfy { results[$0] != nil }
    }

    /// When the host stops waiting for game `index`: its countdown, the longest cap, and a moment for
    /// a result that is on its way.
    private func deadline(forGame index: Int) -> TimeInterval {
        guard let plan, plan.games.indices.contains(index) else { return 0 }
        let game = MiniGameRegistry.descriptor(for: plan.games[index])
        return config.countdownDuration + PartyRules.longestLimit(game: game) + config.resultGrace
    }

    /// Host, about to go: names the earliest joiner still here as the next host, so nobody waits.
    private func handOverHost() {
        guard isHost, var roster,
              let next = roster.players.sorted(by: { $0.order < $1.order }).first(where: { $0.id != me && isPresent($0.id) })
        else { return }
        roster.hostID = next.id
        roster.epoch += 1
        roster.revision += 1
        self.roster = roster
        connection.send(.roster(roster))
        connection.setOpen(false)
    }

    // MARK: Taking over as host

    private func followerTick(_ dt: TimeInterval) {
        guard let roster else {
            hostlessTick(dt)
            return
        }
        // Fresh from a reconnect, this phone's idea of the party may be old: wait to hear from a host.
        guard !needsHello else { return }
        hostSilence += dt
        let candidates = roster.players.sorted { $0.order < $1.order }
            .filter { $0.id != roster.hostID && isPresent($0.id) }
        guard let turn = candidates.firstIndex(where: { $0.id == me }) else { return }
        let wait = (isPresent(roster.hostID) ? config.hostSilenceLimit : config.hostGoneWait)
            + Double(turn) * config.claimStagger
        if hostSilence >= wait { claimHost() }
    }

    private func claimHost() {
        guard var roster else { return }
        roster.hostID = me
        roster.epoch += 1
        roster.revision += 1
        self.roster = roster
        hostSilence = 0
        beatRemaining = 0
        connection.setOpen(true)
        connection.send(.roster(roster))
        say("You are now the host")
    }

    /// A guest that has found other players but no host: after a wait, the first of them by ID makes
    /// a party of everyone here.
    private func hostlessTick(_ dt: TimeInterval) {
        guard !connection.peers.isEmpty else {
            hostlessElapsed = 0
            return
        }
        hostlessElapsed += dt
        let here = ([me] + hellos.keys.filter { connection.peers.contains($0) }).sorted()
        let turn = here.firstIndex(of: me) ?? 0
        guard hostlessElapsed >= config.hostlessWait + Double(turn) * config.claimStagger else { return }
        var players: [PartyPlayer] = []
        for (order, id) in here.enumerated() {
            players.append(PartyPlayer(
                id: id, name: id == me ? myName : hellos[id]?.name ?? "Player",
                rating: id == me ? myRating : hellos[id]?.rating ?? 0,
                team: PartyRules.teamToJoin(players), order: order,
                pair: DuelsRules.pairToJoin(players.map(\.pair))
            ))
        }
        // Epoch 0, so a real host's roster replaces this one if it turns up after all.
        let roster = PartyRoster(epoch: 0, hostID: me, players: players)
        self.roster = roster
        needsHello = false
        connection.setOpen(true)
        connection.send(.roster(roster))
        enterLobby()
    }
}
