import Testing
import Foundation
@testable import LoopingGame

struct PartyRulesTests {
    @Test func theTierClimbsThroughTheMatchAndSuddenDeathIsTierSix() {
        let standard = (0..<15).map { PartyRules.scheduleTier(index: $0, length: .standard).rawValue }
        #expect(standard == [1, 1, 1, 2, 2, 2, 3, 3, 3, 4, 4, 4, 5, 5, 5])
        let quick = (0..<9).map { PartyRules.scheduleTier(index: $0, length: .quick).rawValue }
        #expect(quick == [1, 1, 2, 2, 3, 3, 4, 4, 5])
        #expect(PartyRules.scheduleTier(index: 0, length: .long) == .one)
        #expect(PartyRules.scheduleTier(index: 19, length: .long) == .five)
        #expect(PartyRules.scheduleTier(index: 20, length: .long) == .six)
        #expect(PartyRules.scheduleTier(index: 15, length: .standard) == .six, "sudden death")
    }

    @Test func theLastThirdCountsDouble() {
        #expect((0..<15).map { PartyRules.lateMultiplier(index: $0, length: .standard) }
            == Array(repeating: 1, count: 10) + Array(repeating: 2, count: 5))
        #expect((0..<9).filter { PartyRules.lateMultiplier(index: $0, length: .quick) == 2 } == [6, 7, 8])
        #expect((0..<21).filter { PartyRules.lateMultiplier(index: $0, length: .long) == 2 }.count == 7)
    }

    @Test func headStartTiersMoveWithResultsButNeverPayMore() {
        #expect(Tier.allCases.map { PartyRules.startTier(soloTier: $0).rawValue } == [1, 1, 2, 2, 3, 3])
        #expect(PartyRules.moved(.two, won: true) == .three)
        #expect(PartyRules.moved(.two, won: false) == .one)
        #expect(PartyRules.moved(.one, won: false) == .one)
        #expect(PartyRules.moved(.six, won: true) == .six)

        let plain = PartySettings(format: .freeForAll, length: .standard, headStart: false)
        let headStart = PartySettings(format: .freeForAll, length: .standard, headStart: true)
        let teams = PartySettings(format: .teams, length: .standard, headStart: true)
        #expect(PartyRules.points(base: 80, index: 0, settings: plain) == 80)
        #expect(PartyRules.points(base: 80, index: 0, settings: headStart) == 80, "a harder tier pays no more")
        #expect(PartyRules.points(base: 80, index: 14, settings: plain) == 160, "a late game")
        #expect(PartyRules.points(base: 80, index: 14, settings: headStart) == 160, "a late game")
        #expect(PartyRules.points(base: 80, index: 0, settings: teams) == 80)
        #expect(!teams.usesHeadStart && headStart.usesHeadStart)
    }

    @Test func aGameIsCappedALittlePastItsReward() {
        for game in MiniGameRegistry.all {
            for tier in Tier.allCases {
                let limit = PartyRules.timeLimit(game: game, tier: tier)
                #expect(limit == tier.reward(game.reward) + PartyRules.capSlack)
                #expect(limit <= PartyRules.longestLimit(game: game))
            }
        }
    }

    @Test func soloBestsCompareAcrossModes() {
        let classic = RunMode(style: .timed, difficulty: .classic)
        let expert = RunMode(style: .lives, difficulty: .expert)
        #expect(PartySkill.rating(bests: [:]) == 0)
        #expect(PartySkill.rating(bests: [classic: 20]) == 20)
        // An Expert run starts at tier 4, so 5 wins there is worth more than 20 in Classic.
        #expect(PartySkill.rating(bests: [classic: 20, expert: 5]) == 35)
        #expect(PartySkill.rating(bests: [classic: 20, expert: 0]) == 20)
        #expect(PartySkill.tier(rating: 35) == .four)
    }

    @Test func teamsAreDealtAsASnakeByRating() {
        let players = [("a", 50), ("b", 40), ("c", 30), ("d", 20), ("e", 10)].map { (id: $0.0, rating: $0.1) }
        let teams = PartyRules.dealTeams(players)
        #expect(teams["a"] == .left && teams["b"] == .right && teams["c"] == .right && teams["d"] == .left)
        #expect(teams["e"] == .left)
        // Each side gets a mix: neither has the two strongest.
        #expect(teams["a"] != teams["b"])
    }

    @Test func aNewcomerJoinsTheSmallerThenTheWeakerTeam() {
        func player(_ id: String, _ rating: Int, _ team: PartyTeam) -> PartyPlayer {
            PartyPlayer(id: id, name: id, rating: rating, team: team, order: 0)
        }
        #expect(PartyRules.teamToJoin([]) == .left)
        #expect(PartyRules.teamToJoin([player("a", 5, .left)]) == .right)
        #expect(PartyRules.teamToJoin([player("a", 5, .left), player("b", 9, .right)]) == .left)
        #expect(PartyRules.teamToJoin([player("a", 9, .left), player("b", 5, .right)]) == .right)
    }

    @Test func codesAreFourLettersAndEachIsItsOwnGroup() {
        for _ in 0..<50 {
            let code = PartyCode.random()
            #expect(PartyCode.normalized(code) == code)
        }
        #expect(PartyCode.normalized(" abcd ") == "ABCD")
        #expect(PartyCode.normalized("ABC") == nil)
        #expect(PartyCode.normalized("ABCI") == nil, "no I or O")
        #expect(PartyCode.normalized("AB1D") == nil)
        #expect(PartyCode.group(for: "ABCD") != PartyCode.group(for: "ABCE"))
        #expect(PartyCode.group(for: "AAAA") != PartyCode.group(for: "ZZZZ"))
        // Clear of the Duel groups.
        let duelGroups = DuelSettings.all.map(\.playerGroup)
        #expect(!duelGroups.contains(PartyCode.group(for: "AAAA")))
        #expect(PartyCode.group(for: "AAAA") > (duelGroups.max() ?? 0))
    }

    @Test func aCrowdedScoreboardShowsTheTopThreeAndThePlayersNeighbours() {
        #expect(PartyRules.boardRows(count: 5, mine: 4) == [0, 1, 2, 3, 4])
        #expect(PartyRules.boardRows(count: 12, mine: 8) == [0, 1, 2, 7, 8, 9])
        #expect(PartyRules.boardRows(count: 12, mine: 11) == [0, 1, 2, 10, 11])
        #expect(PartyRules.boardRows(count: 12, mine: 3) == [0, 1, 2, 3, 4])
        #expect(PartyRules.boardRows(count: 12, mine: 0) == [0, 1, 2])
        #expect(PartyRules.boardRows(count: 12, mine: nil) == [0, 1, 2])
    }

    @Test func aPlanIsTheSameOnEveryPhoneAndNeverRepeatsAGame() {
        let a = PartyPlan(seed: 42, count: 21)
        let b = PartyPlan(seed: 42, count: 21)
        #expect(a == b)
        #expect(a != PartyPlan(seed: 43, count: 21))
        #expect(a.games.count == 21 + PartyRules.suddenDeathGames && a.seeds.count == a.games.count)
        #expect(Set(a.games).count == a.games.count)
        #expect(a.games.allSatisfy { PartyRules.pool.contains($0) })
    }
}

struct PartyTableTests {
    private func result(_ points: Int, seconds: Double = 5, won: Bool = true) -> PartyResult {
        PartyResult(base: points, points: points, centiseconds: Int(seconds * 100), won: won, tier: 1)
    }

    @Test func aGamesFirstResultStands() {
        var table = PartyTable()
        let first = table.record(result(80), player: "a", game: 0)
        let second = table.record(result(10), player: "a", game: 0)
        #expect(first)
        #expect(!second)
        #expect(table.total("a") == 80)
        #expect(table.result(player: "a", game: 1) == nil)
    }

    @Test func standingsGoByPointsThenTimeAndLevelPlayersShareARank() {
        var table = PartyTable()
        table.record(result(80, seconds: 5), player: "a", game: 0)
        table.record(result(90, seconds: 9), player: "b", game: 0)
        table.record(result(80, seconds: 4), player: "c", game: 0)
        table.record(result(80, seconds: 4), player: "d", game: 0)
        let standings = table.standings(of: ["a", "b", "c", "d", "e"])
        #expect(standings.map(\.id) == ["b", "c", "d", "a", "e"])
        #expect(standings.map(\.rank) == [1, 2, 2, 4, 5])
        #expect(standings.last?.total == 0)
    }

    @Test func aTeamScoresTheAverageOfWhoeverPlayed() {
        var table = PartyTable()
        table.record(result(100), player: "a", game: 0)
        table.record(result(50), player: "b", game: 0)
        table.record(result(70), player: "x", game: 0)
        // 2 v 1: the bigger team gets no advantage from its size.
        #expect(table.teamScore(game: 0, members: ["a", "b"]) == 75)
        #expect(table.teamScore(game: 0, members: ["x"]) == 70)
        // A member who missed the game costs the team nothing.
        table.record(result(60), player: "a", game: 1)
        #expect(table.teamScore(game: 1, members: ["a", "b"]) == 60)
        #expect(table.teamTotal(members: ["a", "b"]) == 135)
        #expect(table.teamScore(game: 2, members: ["a", "b"]) == 0)
    }

    @Test func mergingFillsInWhatIsMissing() {
        var mine = PartyTable()
        mine.record(result(80), player: "a", game: 0)
        var theirs = PartyTable()
        theirs.record(result(10), player: "a", game: 0)
        theirs.record(result(60), player: "b", game: 0)
        mine.merge(theirs)
        #expect(mine.total("a") == 80 && mine.total("b") == 60)
    }

    @Test func awardsGoToTheBestOfEachKind() {
        var table = PartyTable()
        table.record(PartyResult(base: 90, points: 90, centiseconds: 800, won: true, tier: 1), player: "a", game: 0)
        table.record(PartyResult(base: 60, points: 60, centiseconds: 300, won: true, tier: 1), player: "b", game: 0)
        table.record(PartyResult(base: 20, points: 20, centiseconds: 100, won: false, tier: 1), player: "c", game: 0)
        let awards = PartyAward.all(table: table, players: ["a", "b", "c"], games: [.stacker])
        #expect(awards.map(\.kind) == [.mostPoints, .fastestWin, .bestGame])
        #expect(awards[0].player == "a")
        #expect(awards[1].player == "b", "a loss is never the fastest win")
        #expect(awards[2].player == "a")
        #expect(PartyAward.all(table: PartyTable(), players: ["a"], games: []).isEmpty)
    }
}

/// Several phones in one party, wired together in memory. Player 0 hosts.
private final class Party {
    let hub = LoopbackPartyHub()
    private(set) var sessions: [PartySession] = []
    private(set) var links: [LoopbackPartyConnection] = []
    let config: PartyConfig

    init(players: Int, ratings: [Int] = [], config: PartyConfig = PartyConfig()) {
        self.config = config
        for index in 0..<players { add(rating: ratings.indices.contains(index) ? ratings[index] : 0) }
        advance(1.5)
    }

    @discardableResult
    func add(rating: Int = 0) -> PartySession {
        let index = sessions.count
        let link = hub.connection(id: "p\(index)", name: "Player \(index)")
        let session = PartySession(connection: link, role: index == 0 ? .host : .guest, code: "ABCD",
                                   config: config, rating: rating)
        links.append(link)
        sessions.append(session)
        return session
    }

    var host: PartySession { sessions[0] }
    subscript(index: Int) -> PartySession { sessions[index] }

    func deliver() { hub.deliver() }

    /// Runs every phone's clock (or only some of them), delivering messages as it goes.
    func advance(_ seconds: TimeInterval, only: [Int]? = nil) {
        var left = seconds
        while left > 1e-9 {
            let step = min(0.25, left)
            for (index, session) in sessions.enumerated() where only?.contains(index) ?? true {
                session.advance(by: step)
            }
            deliver()
            left -= step
        }
    }

    func advance(until condition: () -> Bool, limit: TimeInterval = 120, only: [Int]? = nil) {
        var waited = 0.0
        while !condition(), waited < limit {
            advance(0.25, only: only)
            waited += 0.25
        }
    }

    /// Waits for the next game to start, then each phone that is playing wins or loses as `wins`
    /// says. Returns false if the match ended instead.
    @discardableResult
    func playGame(only: [Int]? = nil, wins: (Int) -> Bool) -> Bool {
        advance(until: { self.sessions.contains { $0.phase == .playing || $0.phase == .results || $0.phase == .lobby } },
                only: only)
        guard sessions.contains(where: { $0.phase == .playing }) else { return false }
        for (index, session) in sessions.enumerated() where session.phase == .playing {
            session.finish(play: session.play, result: wins(index) ? .success : .failure)
        }
        deliver()
        advance(0.5, only: only)
        return true
    }

    /// Starts a match and plays it to the results.
    func playMatch(wins: (Int) -> Bool) {
        host.startMatch()
        deliver()
        while playGame(wins: wins) {}
    }
}

struct PartySessionTests {
    @Test func guestsJoinTheHostsLobbyInOrder() {
        let party = Party(players: 4)
        #expect(party.host.phase == .lobby && party.host.isHost)
        #expect(party.host.players.map(\.id) == ["p0", "p1", "p2", "p3"])
        for session in party.sessions {
            #expect(session.phase == .lobby)
            #expect(session.roster == party.host.roster)
            #expect(session.hostName == "Player 0")
        }
        #expect(party.sessions.filter(\.isHost).count == 1)
        #expect(party[2].name(of: "p1") == "Player 1")
    }

    @Test func onlyTheHostChangesTheSettings() {
        let party = Party(players: 3)
        party[1].setLength(.long)
        party[1].setFormat(.teams)
        party[1].setHeadStart(true)
        party.deliver()
        #expect(party.host.settings == PartySettings())
        party.host.setLength(.quick)
        party.host.setHeadStart(true)
        party.deliver()
        for session in party.sessions {
            #expect(session.settings.length == .quick && session.settings.headStart)
        }
        party[1].startMatch()
        party.deliver()
        #expect(party.sessions.allSatisfy { $0.phase == .lobby }, "only the host starts")
    }

    @Test func teamsAreDealtBySoloBestAndAPlayerCanSwitch() {
        let party = Party(players: 4, ratings: [50, 10, 40, 20])
        party.host.setFormat(.teams)
        party.deliver()
        func team(_ id: String) -> PartyTeam? { party[3].roster?.player(id)?.team }
        // The strongest and the weakest on one side, the two in the middle on the other.
        #expect(team("p0") == .left && team("p1") == .left)
        #expect(team("p2") == .right && team("p3") == .right)
        party[1].switchTeam()
        party.deliver()
        #expect(team("p1") == .right)
        party.host.switchTeam()
        party.deliver()
        #expect(team("p0") == .right)
        party.host.rebalance()
        party.deliver()
        #expect(team("p0") == .left && team("p1") == .left)
    }

    @Test func aMatchNeedsTwoPlayersOrSomeoneOnEachTeam() {
        let alone = Party(players: 1)
        #expect(!alone.host.canStart)
        let party = Party(players: 2)
        #expect(party.host.canStart)
        #expect(!party[1].canStart)
        party.host.setFormat(.teams)
        party.deliver()
        #expect(party.host.canStart)
        // Both on one team: nobody to play.
        let lonely = party.host.roster?.player("p1")?.team == .left ? party[0] : party[1]
        lonely.switchTeam()
        party.deliver()
        #expect(!party.host.canStart)
    }

    @Test func everyoneStartsEachGameTogetherAndSeesTheSameScores() {
        let party = Party(players: 4)
        party.host.setLength(.quick)
        party.host.startMatch()
        party.deliver()
        #expect(party.sessions.allSatisfy { $0.phase == .intro })
        party.advance(party.config.introDuration + 0.3)
        #expect(party.sessions.allSatisfy { $0.phase == .countdown })
        #expect(Set(party.sessions.map { $0.current?.id }).count == 1, "the same game")
        #expect(Set(party.sessions.map(\.gameSeed)).count == 1, "the same puzzle")
        party.advance(party.config.countdownDuration + 0.3)
        #expect(party.sessions.allSatisfy { $0.phase == .playing })

        // Three finish; the scoreboard waits for the fourth.
        for index in 0..<3 { party[index].finish(play: party[index].play, result: .success) }
        party.advance(0.5)
        #expect(party[0].phase == .done && party[3].phase == .playing)
        #expect(party[0].progress.finished == 3 && party[0].progress.playing == 4)
        party[3].finish(play: party[3].play, result: .failure)
        party.advance(0.5)
        #expect(party.sessions.allSatisfy { $0.phase == .board })
        #expect(party.sessions.allSatisfy { $0.table == party.host.table })
        #expect(party.host.standings.last?.id == "p3")

        // Player 0 wins every game, player 3 none.
        while party.playGame(wins: { $0 != 3 }) {}
        #expect(party.sessions.allSatisfy { $0.phase == .results })
        #expect(party.sessions.allSatisfy { $0.table == party.host.table })
        #expect(party.host.table.results(of: "p0").count == 9)
        #expect(party[3].myStanding?.rank == 4 && !party[3].didWin)
        #expect(party.host.standings.first?.total ?? 0 > party.host.standings.last?.total ?? 0)
        #expect(party.host.awards.contains { $0.kind == .mostPoints })
    }

    @Test func lateGamesCountDouble() {
        let party = Party(players: 2)
        party.host.setLength(.quick)
        party.playMatch { _ in true }
        let results = party.host.table.results(of: "p1")
        #expect(results.count == 9)
        for (game, result) in results {
            #expect(result.points == result.base * (game >= 6 ? 2 : 1))
            #expect(result.tier == PartyRules.scheduleTier(index: game, length: .quick).rawValue)
        }
    }

    @Test func headStartGivesEveryPlayerTheirOwnTier() {
        // Player 0 has reached tier 5 solo, player 1 nothing.
        let party = Party(players: 2, ratings: [50, 0])
        party.host.setLength(.quick)
        party.host.setHeadStart(true)
        party.host.startMatch()
        party.deliver()
        #expect(party.host.myTier == .three && party[1].myTier == .one)
        #expect(party[1].lineup.first { $0.id == "p0" }?.startTier == 3)

        // The strong player wins and climbs; the other loses and stays at the bottom.
        party.playGame { $0 == 0 }
        #expect(party.host.myTier == .four && party[1].myTier == .one)
        let first = party.host.table.result(player: "p0", game: 0)
        #expect(first?.tier == 3)
        // A harder tier pays no more: the first game of a match is worth its plain score.
        #expect(first.map { $0.points == $0.base } == true)
        party.playGame { $0 == 1 }
        #expect(party.host.myTier == .three && party[1].myTier == .two)
        #expect(party.host.table.result(player: "p0", game: 1)?.tier == 4)
        // They are on the same game, each at their own tier.
        party.advance(until: { party.host.phase == .playing })
        #expect(party.host.current?.id == party[1].current?.id)
        #expect(party.host.currentTier == .three && party[1].currentTier == .two)
    }

    @Test func aTeamMatchGoesToTheBetterAverage() {
        // 1 v 2: the single player wins everything, the pair wins nothing.
        let party = Party(players: 3, ratings: [50, 30, 10])
        party.host.setFormat(.teams)
        party.host.setLength(.quick)
        party.deliver()
        #expect(party.host.roster?.player("p0")?.team == .left)
        #expect(party.host.roster?.player("p1")?.team == .right && party.host.roster?.player("p2")?.team == .right)
        party.playMatch { $0 == 0 }
        #expect(party.sessions.allSatisfy { $0.phase == .results })
        #expect(party.sessions.allSatisfy { $0.winningTeam == .left })
        #expect(party.host.didWin && !party[1].didWin && !party[2].didWin)
        #expect(party.host.teamTotal(.left) > party.host.teamTotal(.right))
        #expect(party.host.gameIndex == 8, "no sudden death")
    }

    @Test func levelTeamsGoToSuddenDeath() {
        let party = Party(players: 2)
        party.host.setFormat(.teams)
        party.host.setLength(.quick)
        party.deliver()
        // Nobody ever scores, so the teams stay level through every sudden death game.
        party.host.startMatch()
        party.deliver()
        var games = 0
        while party.playGame(wins: { _ in false }) { games += 1 }
        #expect(games == 9 + PartyRules.suddenDeathGames)
        #expect(party.host.isSuddenDeath)
        #expect(party.sessions.allSatisfy { $0.phase == .results })
        #expect(party.host.winningTeam == party[1].winningTeam)
    }

    @Test func runningOutOfTimeIsALoss() {
        let party = Party(players: 2)
        party.host.startMatch()
        party.deliver()
        party.advance(until: { party.host.phase == .playing })
        party.advance(PartyRules.longestLimit(game: party.host.current!) + 1)
        #expect(party.sessions.allSatisfy { $0.phase == .board })
        #expect(party.host.table.result(player: "p0", game: 0)?.won == false)
        #expect(party.host.table.result(player: "p1", game: 0)?.won == false)
    }

    @Test func switchingAppsEndsTheGameAndTheNextOneIsStillYours() {
        let party = Party(players: 3)
        party.host.startMatch()
        party.deliver()
        party.advance(until: { party.host.phase == .playing })
        party[2].setAway(true)
        party.deliver()
        #expect(party[2].phase == .done)
        #expect(party.host.table.result(player: "p2", game: 0)?.won == false)
        #expect(!party.host.isPresent("p2") && party.host.away.contains("p2"))

        // The others don't wait for a player who is away.
        party[0].finish(play: party[0].play, result: .success)
        party[1].finish(play: party[1].play, result: .success)
        party.advance(0.5, only: [0, 1])
        #expect(party.host.phase == .board)

        // Game 2 starts without them; they come back in the middle of it and sit it out.
        party.advance(until: { party.host.phase == .playing }, only: [0, 1])
        #expect(party[2].phase == .waiting)
        party[2].setAway(false)
        party.deliver()
        #expect(party[2].phase == .waiting && party.host.isPresent("p2"))
        #expect(party[2].table == party.host.table)
        party[0].finish(play: party[0].play, result: .success)
        party[1].finish(play: party[1].play, result: .success)
        party.advance(0.5)
        #expect(party.sessions.allSatisfy { $0.phase == .board })
        #expect(party.host.table.result(player: "p2", game: 1) == nil, "a missed game scores nothing")

        // And they play the next one.
        party.advance(until: { party.host.phase == .playing })
        #expect(party[2].phase == .playing)
        #expect(party[2].table.total("p2") == party.host.table.total("p2"))
    }

    @Test func whenTheHostLeavesTheEarliestJoinerTakesOver() {
        let party = Party(players: 4)
        party.host.setLength(.quick)
        party.host.startMatch()
        party.deliver()
        party.playGame { _ in true }
        party[0].leave()
        party.deliver()
        for session in party.sessions.dropFirst() {
            #expect(session.roster?.hostID == "p1")
            #expect(session.roster?.contains("p0") == false)
            #expect(session.hostName == "Player 1")
        }
        #expect(party[1].isHost && !party[2].isHost)
        #expect(party[2].notice?.text == "Player 1 is now the host")
        #expect(party[1].notice?.text == "You are now the host")

        // The match carries on to its end under the new host, without the old one on the board.
        while party.playGame(only: [1, 2, 3], wins: { _ in true }) {}
        #expect(party.sessions.dropFirst().allSatisfy { $0.phase == .results })
        #expect(party[1].standings.map(\.id).sorted() == ["p1", "p2", "p3"])
        #expect(party[2].table == party[1].table)
    }

    @Test func aHostThatGoesSilentIsReplacedAfterFiveSeconds() {
        let party = Party(players: 3)
        party.host.startMatch()
        party.deliver()
        party.advance(until: { party.host.phase == .playing })
        // The host's phone freezes: it stays connected but says nothing more.
        party.advance(party.config.hostSilenceLimit - 2, only: [1, 2])
        #expect(party[1].roster?.hostID == "p0")
        // The frozen phone still receives messages in this harness (only its clock stops), so it
        // hears the handover at once: compare with the roster from before it, not with p0's.
        let epochBefore = party[1].roster?.epoch ?? 0
        party.advance(2.5, only: [1, 2])
        #expect(party[1].isHost)
        #expect(party[2].roster?.hostID == "p1")
        #expect((party[1].roster?.epoch ?? 0) > epochBefore)

        // The old host wakes up: it is told the news and plays on as an ordinary player.
        party.advance(1.5)
        #expect(party[0].roster?.hostID == "p1" && !party[0].isHost)
        #expect(party.sessions.filter(\.isHost).count == 1)
        while party.playGame(wins: { _ in true }) {}
        #expect(party.sessions.allSatisfy { $0.phase == .results })
    }

    @Test func ifTheNextInLineHasGoneTooTheOneAfterTakesOver() {
        let party = Party(players: 3)
        // Both the host and the first joiner freeze.
        let wait = party.config.hostSilenceLimit + party.config.claimStagger
        party.advance(wait - 1.5, only: [2])
        #expect(!party[2].isHost)
        party.advance(2.5, only: [2])
        #expect(party[2].isHost)
    }

    @Test func aHostWhoSwitchesAppsHandsOverAndComesBackAsAPlayer() {
        let party = Party(players: 3)
        party.host.startMatch()
        party.deliver()
        party.advance(until: { party.host.phase == .playing })
        party[0].setAway(true)
        party.deliver()
        #expect(party[1].isHost && !party[0].isHost)
        #expect(party[0].phase == .done, "the game it left is over for it")
        party[1].finish(play: party[1].play, result: .success)
        party[2].finish(play: party[2].play, result: .success)
        party.advance(0.5, only: [1, 2])
        #expect(party[1].phase == .board)
        party[0].setAway(false)
        party.deliver()
        #expect(party[0].phase == .board && !party[0].isHost)
        party.advance(until: { party[1].phase == .playing })
        #expect(party[0].phase == .playing)
        #expect(party.sessions.filter(\.isHost).count == 1)
    }

    @Test func leavingTakesAPlayerOffTheBoard() {
        let party = Party(players: 3)
        party.host.startMatch()
        party.deliver()
        party.playGame { _ in true }
        party[2].leave()
        party.deliver()
        #expect(party.host.roster?.contains("p2") == false)
        #expect(party.host.standings.map(\.id).sorted() == ["p0", "p1"])
        #expect(party[1].standings.map(\.id).sorted() == ["p0", "p1"])
        // The match goes on with the two who are left.
        #expect(party.playGame(only: [0, 1], wins: { _ in true }))
    }

    @Test func aLateArrivalWatchesThisMatchAndPlaysTheNext() {
        let party = Party(players: 2)
        party.host.setLength(.quick)
        party.host.startMatch()
        party.deliver()
        party.playGame { _ in true }
        let late = party.add()
        party.advance(1.5)
        #expect(party.host.roster?.contains("p2") == true)
        #expect(!late.isInLineup)
        #expect(late.table == party.host.table, "it is shown the scores so far")
        #expect(late.phase == .board || late.phase == .waiting)
        while party.playGame(wins: { _ in true }) {}
        #expect(late.phase == .results)
        #expect(late.table.results(of: "p2").isEmpty)

        party.host.backToLobby()
        party.deliver()
        #expect(party.sessions.allSatisfy { $0.phase == .lobby })
        party.host.startMatch()
        party.deliver()
        #expect(late.isInLineup)
    }

    @Test func aDroppedPlayerComesBackWithTheirScore() {
        let party = Party(players: 3)
        party.host.setLength(.quick)
        party.host.startMatch()
        party.deliver()
        party.playGame { _ in true }
        let before = party[2].table.total("p2")
        #expect(before > 0)
        party.links[2].drop()
        #expect(party[2].phase == .disconnected)
        #expect(!party.host.isPresent("p2"))
        #expect(party.host.roster?.contains("p2") == true, "their place is kept")
        // The match goes on without them.
        #expect(party.playGame(only: [0, 1], wins: { _ in true }))

        party[2].rejoin()
        party.advance(1.5)
        #expect(party[2].phase != .disconnected && party[2].phase != .searching)
        #expect(party[2].table == party.host.table)
        #expect(party[2].table.total("p2") == before)
        #expect(party.host.isPresent("p2"))
        party.playGame { _ in true }
        #expect(party.host.table.results(of: "p2").count == 2)
    }

    // Over Game Center every line to the party runs through the host's phone, so a phone can be cut
    // off from everyone at once. The connection then looks for the party again by itself.

    @Test func aPhoneCutOffFromThePartyFindsItAgainWithItsScore() {
        let party = Party(players: 3)
        party.host.setLength(.quick)
        party.host.startMatch()
        party.deliver()
        party.playGame { _ in true }
        let before = party[2].table.total("p2")
        #expect(before > 0)
        party.links[2].unlink(lost: "p0")
        #expect(party[2].phase != .disconnected && party[2].phase != .searching, "it stays in the match")
        #expect(!party.host.isPresent("p2"))
        party.advance(3)
        #expect(!party[2].isHost, "it looks for the party before it thinks of taking it over")

        party.links[2].relink()
        party.advance(1.5)
        #expect(party.host.isPresent("p2"))
        #expect(party[2].roster?.hostID == "p0")
        #expect(party[2].table == party.host.table)
        #expect(party[2].table.total("p2") == before)
    }

    @Test func whenTheHostsPhoneGoesTheNextInLineTakesThePartyOverAndTheRestFindIt() {
        let party = Party(players: 4)
        party.links[0].drop()
        for index in 1...3 { party.links[index].unlink(lost: "p0") }
        // Long enough for a host that is still there to have let everyone back in: 8 s, and 6 s
        // for each of the two other players.
        party.advance(19, only: [1, 2, 3])
        #expect(!party[1].isHost && !party[2].isHost && !party[3].isHost)
        party.advance(2, only: [1, 2, 3])
        #expect(party[1].isHost)
        #expect(!party[2].isHost && !party[3].isHost, "one at a time, or the party splits")

        // The connections find the new host.
        for index in 1...3 { party.links[index].relink() }
        party.advance(2, only: [1, 2, 3])
        for index in 1...3 {
            #expect(party[index].roster?.hostID == "p1")
            #expect(party[index].roster?.players.map(\.id).sorted() == ["p1", "p2", "p3"])
        }
        #expect(!party[2].isHost && !party[3].isHost)
    }

    @Test func aHostNamedBeforeTheLinesWentIsWaitedForFirst() {
        let party = Party(players: 4)
        // The host switches apps: it names the next host, then its phone lets every line go.
        party.host.setAway(true)
        party.deliver()
        #expect(party[1].isHost)
        party.links[0].drop()
        for index in 2...3 { party.links[index].unlink(lost: "p0") }
        party.advance(40, only: [1, 2, 3])
        #expect(!party[2].isHost && !party[3].isHost, "the new host is letting players back in")
        for index in 2...3 { party.links[index].relink() }
        party.advance(2, only: [1, 2, 3])
        #expect(party[1].isHost)
        #expect(party[1].roster?.players.map(\.id).sorted() == ["p1", "p2", "p3"])
        #expect(party[2].roster?.hostID == "p1" && party[3].roster?.hostID == "p1")
    }

    // Over the relay every phone has its own line to the server, so the host can be cut off alone
    // while the others carry on. Its connection finds the party again by itself.

    @Test func aHostCutOffForAMomentComesBackWithEveryResult() {
        let party = Party(players: 3, config: .overRelay)
        party.host.setLength(.quick)
        party.host.startMatch()
        party.deliver()
        party.advance(until: { party.sessions.allSatisfy { $0.phase == .playing } })
        #expect(party.sessions.allSatisfy { $0.phase == .playing })
        // The host's line drops while everyone finishes the game.
        party.links[0].cut()
        for session in party.sessions { session.finish(play: session.play, result: .success) }
        party.deliver()
        #expect(party.host.table.results(game: 0).count == 1, "it heard nobody")
        #expect(party[1].table.results(game: 0).count == 2, "and nobody heard it")

        party.links[0].relink()
        party.advance(1)
        #expect(party.host.isHost, "back before anyone took the party over")
        #expect(party.sessions.allSatisfy { !$0.isHost || $0 === party.host })
        for session in party.sessions {
            #expect(session.table.results(game: 0).count == 3)
            #expect(session.table == party.host.table)
        }
    }

    @Test func aHostCutOffInTheLobbyKeepsItsPlayers() {
        let party = Party(players: 3, config: .overRelay)
        party.links[0].cut()
        #expect(party.host.players.count == 3, "it cannot tell who has gone while it is cut off")
        party.host.setLength(.long)
        party.links[0].relink()
        party.advance(1)
        #expect(party.host.isHost)
        #expect(party.host.players.map(\.id) == ["p0", "p1", "p2"])
        for session in party.sessions {
            #expect(session.roster == party.host.roster)
            #expect(session.settings.length == .long, "what it changed meanwhile reaches everyone")
        }
    }

    @Test func aHostCutOffForLongIsReplacedAndComesBackAsAPlayer() {
        let party = Party(players: 3, config: .overRelay)
        party.links[0].cut()
        party.advance(2, only: [1, 2])
        #expect(!party[1].isHost && !party[2].isHost, "a host that dropped gets a moment to come back")
        party.advance(2, only: [1, 2])
        #expect(party[1].isHost && !party[2].isHost)

        party.links[0].relink()
        party.advance(1.5)
        #expect(!party.host.isHost && party[1].isHost && !party[2].isHost)
        for session in party.sessions {
            #expect(session.roster?.hostID == "p1")
            #expect(session.roster?.players.map(\.id).sorted() == ["p0", "p1", "p2"])
        }
    }

    @Test func aPlayerCutOffOverTheRelaySendsTheirResultsAgain() {
        let party = Party(players: 3, config: .overRelay)
        party.host.setLength(.quick)
        party.host.startMatch()
        party.deliver()
        party.advance(until: { party.sessions.allSatisfy { $0.phase == .playing } })
        party.links[2].cut()
        party[2].finish(play: party[2].play, result: .success)
        party.deliver()
        #expect(party.host.table.result(player: "p2", game: 0) == nil)
        party.links[2].relink()
        party.advance(1.5)
        #expect(party.host.isPresent("p2"))
        #expect(party.host.table.result(player: "p2", game: 0) != nil)
        #expect(party[1].table.result(player: "p2", game: 0) != nil)
    }

    @Test func theHostCanRestartOrGoBackToTheLobby() {
        let party = Party(players: 3)
        party.host.startMatch()
        party.deliver()
        party.playGame { _ in true }
        let first = party.host.start
        party[1].backToLobby()
        party.deliver()
        #expect(party.sessions.allSatisfy { $0.phase != .lobby }, "only the host can")

        party.host.startMatch()
        party.deliver()
        #expect(party.sessions.allSatisfy { $0.phase == .intro })
        #expect(party.sessions.allSatisfy { $0.start?.match == 2 && $0.table == PartyTable() })
        #expect(party.host.start?.seed != first?.seed || party.host.start?.match != first?.match)

        party.host.backToLobby()
        party.deliver()
        #expect(party.sessions.allSatisfy { $0.phase == .lobby && $0.start == nil })
        #expect(party.host.roster?.inMatch == false)
    }

    @Test func aMatchWithOnePlayerLeftWaitsThenGoesBackToTheLobby() {
        let party = Party(players: 2)
        party.host.startMatch()
        party.deliver()
        party.playGame { _ in true }
        party.links[1].drop()
        #expect(!party.host.isViable)
        party.advance(party.config.boardDuration + 2, only: [0])
        #expect(party.host.phase == .board && party.host.isHolding)
        party.advance(party.config.holdDuration, only: [0])
        #expect(party.host.phase == .lobby)
        #expect(party.host.roster?.players.map(\.id) == ["p0"])
    }

    @Test func guestsWithNoHostMakeAPartyOfThemselves() {
        let hub = LoopbackPartyHub()
        let a = PartySession(connection: hub.connection(id: "a", name: "A"), role: .guest, code: "ABCD", rating: 0)
        let b = PartySession(connection: hub.connection(id: "b", name: "B"), role: .guest, code: "ABCD", rating: 0)
        var waited = 0.0
        while a.phase == .searching || b.phase == .searching, waited < 30 {
            a.advance(by: 0.25)
            b.advance(by: 0.25)
            hub.deliver()
            waited += 0.25
        }
        #expect(a.phase == .lobby && b.phase == .lobby)
        #expect(a.isHost && !b.isHost)
        #expect(a.roster == b.roster)
        #expect(a.roster?.players.count == 2)
    }

    @Test func aPartyMadeWithoutTheHostFoldsIntoTheHostsWhenItTurnsUp() {
        let hub = LoopbackPartyHub()
        let a = PartySession(connection: hub.connection(id: "a", name: "A"), role: .guest, code: "ABCD", rating: 0)
        let b = PartySession(connection: hub.connection(id: "b", name: "B"), role: .guest, code: "ABCD", rating: 0)
        var waited = 0.0
        while a.phase == .searching || b.phase == .searching, waited < 30 {
            a.advance(by: 0.25)
            b.advance(by: 0.25)
            hub.deliver()
            waited += 0.25
        }
        #expect(a.isHost)

        // The host was there all along; Game Center only now puts everyone in the same match.
        let host = PartySession(connection: hub.connection(id: "h", name: "Host"), role: .host, code: "ABCD", rating: 0)
        for _ in 0..<16 {
            for session in [a, b, host] { session.advance(by: 0.25) }
            hub.deliver()
        }
        #expect(host.isHost && !a.isHost && !b.isHost)
        #expect(Set(host.players.map(\.id)) == ["h", "a", "b"])
        #expect(a.roster == host.roster && b.roster == host.roster)
        #expect(a.phase == .lobby && b.phase == .lobby)
    }
}

struct PartyDuelsSessionTests {
    /// A party set to Multi-duel. The solo bests deal p0 with p1, p2 with p3 and p4 with p5.
    private func duelsParty(players: Int, length: PartyLength = .quick) -> Party {
        let party = Party(players: players, ratings: [50, 10, 40, 20, 30, 25])
        party.host.setFormat(.duels)
        party.host.setLength(length)
        party.deliver()
        return party
    }

    @Test func multiDuelDealsTeamsOfTwoAndNeedsThemFull() {
        let party = duelsParty(players: 4)
        func pair(_ id: String) -> Int? { party[3].roster?.player(id)?.pair }
        #expect(pair("p0") == 0 && pair("p1") == 0, "the strongest with the weakest")
        #expect(pair("p2") == 1 && pair("p3") == 1)
        #expect(party.host.canStart)

        // A fifth player has nobody to pair with yet.
        party.add(rating: 5)
        party.advance(1.5)
        #expect(pair("p4") == 2)
        #expect(!party.host.canStart)
        // p1 goes over to them, which leaves p0 alone.
        party[1].switchTeam()
        party.deliver()
        #expect(pair("p1") == 2)
        #expect(!party.host.canStart)
        // The next to arrive takes the place beside p0.
        party.add(rating: 5)
        party.advance(1.5)
        #expect(pair("p5") == 0)
        #expect(party.host.canStart)

        // The match letters its teams in order and gives everyone a starting tier from their solo best.
        party.host.startMatch()
        party.deliver()
        for session in party.sessions {
            #expect(session.phase == .intro)
            #expect(session.duels?.teams.map(\.members) == [["p0", "p5"], ["p2", "p3"], ["p1", "p4"]])
            #expect(session.duels?.inWarmup == true)
        }
        #expect(party[0].myTier == .three && party[1].myTier == .one && party[2].myTier == .two)
    }

    @Test func aMultiDuelRunsFromTheWarmupToTheLastTeamStanding() {
        let party = duelsParty(players: 4)
        party.host.startMatch()
        party.deliver()
        // p0 and p1 always get through; p2 and p3 never do.
        var games = 0
        while party.playGame(wins: { $0 < 2 }) {
            games += 1
            #expect(party.sessions.allSatisfy { $0.phase == .board })
            #expect(party.sessions.allSatisfy { $0.duels == party.host.duels })
            #expect(party.host.table.sealedCount == games)
        }
        // Six warmup games, then four rounds of two games: 60 health, 15 a round.
        #expect(games == DuelsRules.warmupGames + 8)
        for session in party.sessions {
            #expect(session.phase == .results)
            #expect(session.table == party.host.table)
            #expect(session.duels == party.host.duels)
        }
        let state = party.host.duels
        #expect(state?.isOver == true)
        #expect(state?.winner?.members == ["p0", "p1"])
        #expect(state?.team(1)?.health == 0 && state?.team(0)?.health == 60)
        #expect(state?.tier(of: "p0") == .six && state?.tier(of: "p1") == .six)
        #expect(state?.tier(of: "p2") == .one && state?.tier(of: "p3") == .one)
        #expect(party[0].didWin && party[1].didWin && !party[2].didWin && !party[3].didWin)
        // Every game after the warmup was played at the level the warmup set.
        #expect(party.host.table.result(player: "p0", game: 6)?.tier == 6)
        #expect(party.host.table.result(player: "p2", game: 6)?.tier == 1)
    }

    @Test func aTeamSittingARoundOutWatchesAndIsNotWaitedFor() throws {
        let party = duelsParty(players: 6, length: .standard)
        party.host.startMatch()
        party.deliver()
        for _ in 0..<DuelsRules.warmupGames { #expect(party.playGame { _ in true }) }
        #expect(party.sessions.allSatisfy { $0.duels?.warmupJustEnded == true })

        // Round 1: two teams duel and the third sits out.
        party.advance(until: { party.sessions.contains { $0.phase == .playing } })
        let state = try #require(party.host.duels)
        let bye = try #require(state.bye)
        #expect(state.round == 1 && state.duels.count == 1)
        let sitting = Set(state.team(bye)?.members ?? [])
        #expect(sitting.count == 2)
        for session in party.sessions {
            #expect(session.phase == (sitting.contains(session.me) ? .waiting : .playing))
        }
        #expect(party.host.stillPlaying.count == 4)

        #expect(party.playGame { _ in true })
        #expect(party.sessions.allSatisfy { $0.phase == .board }, "nobody waits for the team sitting out")
        #expect(party.host.table.results(game: DuelsRules.warmupGames).count == 4)
        #expect(party.sessions.allSatisfy { $0.duels == party.host.duels })
        #expect(party.host.duels?.lastOutcomes.count == 1)
    }

    @Test func aResultThatMissesTheHostsCloseCountsOnNoPhone() {
        let party = duelsParty(players: 4)
        party.host.startMatch()
        party.deliver()
        party.advance(until: { party.sessions.allSatisfy { $0.phase == .playing } })
        for index in 0..<3 { party[index].finish(play: party[index].play, result: .success) }
        party.deliver()
        // p3's phone hangs. The host stops waiting and closes the game with the results it has.
        party.advance(until: { party.host.phase == .board }, only: [0, 1, 2])
        #expect(party.host.phase == .board)
        // p3 heard the close, ended its game and sent a result that nobody takes, itself included.
        #expect(party[3].phase == .board)
        for session in party.sessions {
            #expect(session.table.result(player: "p3", game: 0) == nil)
            #expect(session.table.results(game: 0).count == 3)
            #expect(session.table == party.host.table)
            #expect(session.duels == party.host.duels)
            #expect(session.duels?.warmupPlayed == 1)
        }
        #expect(party.host.duels?.tier(of: "p0") == .four, "up one from tier 3")
        #expect(party.host.duels?.tier(of: "p3") == .two, "no result leaves the tier alone")
        #expect(party[3].myTier == .two)
    }

    @Test func aPlayerWhoDropsComesBackToTheSameMultiDuel() {
        let party = duelsParty(players: 4)
        party.host.startMatch()
        party.deliver()
        for _ in 0..<3 { party.playGame { $0 % 2 == 0 } }
        party.links[3].drop()
        #expect(party[3].phase == .disconnected)
        // The warmup goes on without them.
        #expect(party.playGame(only: [0, 1, 2], wins: { _ in true }))
        #expect(party.host.table.results(game: 3).count == 3)

        party[3].rejoin()
        party.advance(1.5)
        #expect(party[3].phase != .disconnected && party[3].phase != .searching)
        #expect(party[3].table == party.host.table)
        #expect(party[3].duels == party.host.duels)
        #expect(party.host.duels?.warmupPlayed == 4)
        #expect(party[3].myTier == party.host.duels?.tier(of: "p3"))
        // And they are back in for the next game.
        #expect(party.playGame { _ in true })
        #expect(party.host.table.results(game: 4).count == 4)
        #expect(party.sessions.allSatisfy { $0.duels == party.host.duels })
    }

    @Test func aMultiDuelCarriesOnUnderANewHost() {
        let party = duelsParty(players: 6)
        party.host.startMatch()
        party.deliver()
        for _ in 0..<2 { party.playGame { _ in true } }
        party[0].leave()
        party.deliver()
        #expect(party[1].isHost)
        // The new host closes the games from here on, and everyone still agrees.
        let rest = [1, 2, 3, 4, 5]
        for played in 3...8 {
            #expect(party.playGame(only: rest, wins: { $0 % 2 == 0 }))
            for index in rest {
                #expect(party[index].table.sealedCount == played)
                #expect(party[index].duels == party[1].duels)
            }
        }
        #expect(party[1].duels?.inWarmup == false && (party[1].duels?.round ?? 0) >= 1)
        // p0's team is still in, a player short.
        #expect(party[1].duels?.team(of: "p1")?.members == ["p0", "p1"])
    }
}

struct PartyRoyaleSessionTests {
    /// A party set to Royale with two games a round. In duos the solo bests deal p0 with p1, p2
    /// with p3 and p4 with p5.
    private func royaleParty(players: Int, duos: Bool = false) -> Party {
        let party = Party(players: players, ratings: [50, 10, 40, 20, 30, 25])
        party.host.setFormat(duos ? .royaleDuos : .royale)
        party.host.setLength(.quick)
        party.deliver()
        return party
    }

    @Test func aRoyaleCutsTheBottomTwoEachRoundUntilOneIsLeft() {
        let party = royaleParty(players: 6)
        #expect(party.host.canStart)
        party.host.startMatch()
        party.deliver()
        #expect(party.sessions.allSatisfy { $0.royale?.alive.count == 6 && $0.royale?.round == 1 })
        // Round 1: p0 and p1 win nothing. Round 2: p2 and p3. Round 3: p4.
        var games = 0
        while party.playGame(wins: { index in index >= min(2 * (party.host.royale?.round ?? 1), 5) }) {
            games += 1
            #expect(party.sessions.allSatisfy { $0.phase == .board })
            #expect(party.sessions.allSatisfy { $0.royale == party.host.royale })
            #expect(party.host.table.sealedCount == games)
        }
        #expect(games == 6, "three rounds of two games")
        for session in party.sessions {
            #expect(session.phase == .results)
            #expect(session.table == party.host.table)
            #expect(session.royale == party.host.royale)
        }
        let state = party.host.royale
        #expect(state?.isOver == true && state?.winner?.members == ["p5"])
        #expect(state?.ranking.prefix(2).map(\.id) == [5, 4])
        #expect(Set(state?.ranking.suffix(2).map(\.id) ?? []) == [0, 1])
        #expect(party[5].didWin && party.sessions.dropLast().allSatisfy { !$0.didWin })
        // Each round is a tier harder, for everyone.
        #expect(party.host.table.results(game: 0).values.allSatisfy { $0.tier == 1 })
        #expect(party.host.table.results(game: 2).values.allSatisfy { $0.tier == 2 })
        #expect(party.host.table.results(game: 4).values.allSatisfy { $0.tier == 3 })
        #expect(party.host.table.results(game: 2).count == 4 && party.host.table.results(game: 4).count == 2)
    }

    @Test func aPlayerWhoIsOutWatchesAndIsNotWaitedFor() {
        let party = royaleParty(players: 5)
        party.host.startMatch()
        party.deliver()
        for _ in 0..<2 { #expect(party.playGame { $0 >= 2 }) }
        #expect(party.host.royale?.roundJustEnded == true)
        #expect(Set(party.host.royale?.lastRound.filter(\.isOut).map(\.id) ?? []) == [0, 1])

        // Round 2 starts for the three who are left; the host is one of the two watching.
        party.advance(until: { party.sessions.contains { $0.phase == .playing } })
        #expect(party[0].phase == .waiting && party[1].phase == .waiting)
        #expect(party[2].phase == .playing && party[3].phase == .playing && party[4].phase == .playing)
        #expect(party[2].currentTier == .two)
        #expect(party[2].stillPlaying.count == 3)
        #expect(party.playGame { _ in true })
        #expect(party.sessions.allSatisfy { $0.phase == .board }, "nobody waits for the players who are out")
        #expect(party.host.table.results(game: 2).count == 3)
        #expect(party.sessions.allSatisfy { $0.royale == party.host.royale })
    }

    @Test func royaleDuosNeedsFullTeamsAndPutsOutTheBottomTeam() {
        let odd = royaleParty(players: 5, duos: true)
        #expect(!odd.host.canStart)
        let two = royaleParty(players: 2)
        #expect(two.host.canStart)

        let party = royaleParty(players: 6, duos: true)
        func pair(_ id: String) -> Int? { party[3].roster?.player(id)?.pair }
        #expect(pair("p0") == 0 && pair("p1") == 0 && pair("p2") == 1 && pair("p3") == 1 && pair("p4") == 2)
        #expect(party.host.canStart)
        party.host.startMatch()
        party.deliver()
        #expect(party.host.royale?.entries.map(\.members) == [["p0", "p1"], ["p2", "p3"], ["p4", "p5"]])
        // Round 1: Team A wins nothing. Round 2: Team B.
        var games = 0
        while party.playGame(wins: { index in index >= 2 * (party.host.royale?.round ?? 1) }) {
            games += 1
            #expect(party.sessions.allSatisfy { $0.royale == party.host.royale })
        }
        #expect(games == 4, "two rounds of two games")
        #expect(party.sessions.allSatisfy { $0.phase == .results })
        #expect(party.host.royale?.winner?.members == ["p4", "p5"])
        #expect(party.host.royale?.ranking.map(\.id) == [2, 1, 0])
        #expect(party[4].didWin && party[5].didWin && !party[0].didWin && !party[2].didWin)
    }
}
