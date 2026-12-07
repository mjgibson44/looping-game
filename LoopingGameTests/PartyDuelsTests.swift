import Testing
import Foundation
@testable import LoopingGame

/// A Multi-duel match of `teams` teams: players "p0" and "p1" are team 0, "p2" and "p3" team 1...
private func duelsStart(teams: Int, length: PartyLength = .standard, seed: UInt64 = 7, tiers: [Int] = []) -> PartyStart {
    var lineup: [PartyLineupEntry] = []
    for index in 0..<(teams * 2) {
        lineup.append(PartyLineupEntry(id: "p\(index)", team: .left,
                                       startTier: tiers.indices.contains(index) ? tiers[index] : 1, pair: index / 2))
    }
    return PartyStart(match: 1, seed: seed, settings: PartySettings(format: .duels, length: length, headStart: false),
                      lineup: lineup)
}

private func duelsResult(won: Bool, base: Int? = nil) -> PartyResult {
    let points = base ?? (won ? 80 : 20)
    return PartyResult(base: points, points: points, centiseconds: 500, won: won, tier: 1)
}

/// One game's results: every player of `teams` teams, winning or losing as `wins` says.
private func duelsGame(teams: Int, wins: (Int) -> Bool) -> [PartyPlayerID: PartyResult] {
    var results: [PartyPlayerID: PartyResult] = [:]
    for index in 0..<(teams * 2) { results["p\(index)"] = duelsResult(won: wins(index)) }
    return results
}

/// A match that has just finished its warmup, with everyone at their starting tier or below.
private func afterWarmup(teams: Int, length: PartyLength = .standard, seed: UInt64 = 7) -> DuelsState {
    var state = DuelsState(start: duelsStart(teams: teams, length: length, seed: seed))
    for _ in 0..<DuelsRules.warmupGames { state.apply(duelsGame(teams: teams) { _ in false }) }
    return state
}

struct DuelsRulesTests {
    @Test func theStrongestIsDealtWithTheWeakest() {
        let pairs = DuelsRules.dealPairs([(id: "a", rating: 50), (id: "b", rating: 40), (id: "c", rating: 20), (id: "d", rating: 10)])
        #expect(pairs["a"] == pairs["d"])
        #expect(pairs["b"] == pairs["c"])
        #expect(pairs["a"] != pairs["b"])
        #expect(Set(pairs.values) == [0, 1])

        // An odd one out is the player in the middle.
        let odd = DuelsRules.dealPairs([(id: "a", rating: 50), (id: "b", rating: 40), (id: "c", rating: 30),
                                        (id: "d", rating: 20), (id: "e", rating: 10)])
        #expect(odd["a"] == odd["e"] && odd["b"] == odd["d"])
        #expect(odd.values.filter { $0 == odd["c"] }.count == 1)
    }

    @Test func aMatchNeedsTwoFullTeams() {
        #expect(DuelsRules.canStart(pairs: [0, 0, 1, 1]))
        #expect(DuelsRules.canStart(pairs: [0, 2, 2, 0, 5, 5]))
        #expect(!DuelsRules.canStart(pairs: [0, 0]))
        #expect(!DuelsRules.canStart(pairs: [0, 0, 1]))
        #expect(!DuelsRules.canStart(pairs: [0, 0, 1, 1, 2]))
        #expect(!DuelsRules.canStart(pairs: [0, 0, 0, 1]))
        #expect(!DuelsRules.canStart(pairs: []))
    }

    @Test func aNewcomerFillsTheFirstGapAndAPlayerCanSwitch() {
        #expect(DuelsRules.pairToJoin([]) == 0)
        #expect(DuelsRules.pairToJoin([0]) == 0)
        #expect(DuelsRules.pairToJoin([0, 0, 1]) == 1)
        #expect(DuelsRules.pairToJoin([0, 0, 1, 1]) == 2)
        #expect(DuelsRules.pairToJoin([1, 1]) == 0)

        // From team 0, with one teammate there and team 1 full: the only other place is a new team.
        #expect(DuelsRules.nextPair(after: 0, pairs: [0, 1, 1]) == 2)
        // Alone on team 2: back to the place on team 0.
        #expect(DuelsRules.nextPair(after: 2, pairs: [0, 1, 1]) == 0)
        // Places on teams 1 and 2: the next one up, then round again.
        #expect(DuelsRules.nextPair(after: 0, pairs: [0, 1, 2]) == 1)
        #expect(DuelsRules.nextPair(after: 1, pairs: [0, 2]) == 2)
        #expect(DuelsRules.nextPair(after: 2, pairs: [0, 1]) == 0)
        // Nowhere else to go.
        #expect(DuelsRules.nextPair(after: 0, pairs: [1, 1]) == 0)
    }

    @Test func theLengthPicksTheHealth() {
        #expect(PartyLength.allCases.map(DuelsRules.health) == [60, 100, 150])
        #expect(PartySettings(format: .duels, length: .standard, headStart: false).title == "Multi-duel · 100 health")
        #expect(PartySettings(format: .duels, length: .quick, headStart: true).usesHeadStart == false)
        // Enough games are drawn for the longest match.
        let settings = PartySettings(format: .duels, length: .long, headStart: false)
        #expect(settings.plannedGames == DuelsRules.warmupGames + DuelsRules.maxRounds * DuelsRules.gamesPerRound)
        #expect(PartyPlan(seed: 3, count: settings.plannedGames).games.count >= settings.plannedGames)
        // A duel's points are the game's own score, whatever the tier or how late the game.
        #expect(PartyRules.points(base: 70, tier: .six, index: 14, settings: settings) == 70)
    }
}

struct DuelsStateTests {
    @Test func theWarmupMovesEveryPlayerToTheirLevel() {
        var state = DuelsState(start: duelsStart(teams: 2, tiers: [1, 3, 6, 2]))
        #expect(state.inWarmup && state.round == 0 && state.duels.isEmpty)
        #expect(state.plays("p0") && state.plays("p3") && !state.plays("stranger"))
        for game in 0..<DuelsRules.warmupGames {
            #expect(state.inWarmup)
            // p0 wins every game, p1 loses every game, p2 alternates, p3 doesn't finish any.
            var results: [PartyPlayerID: PartyResult] = [:]
            results["p0"] = duelsResult(won: true)
            results["p1"] = duelsResult(won: false)
            results["p2"] = duelsResult(won: game % 2 == 1)
            state.apply(results)
        }
        #expect(state.tier(of: "p0") == .six)
        #expect(state.tier(of: "p1") == .one)
        #expect(state.tier(of: "p2") == .six, "down, up, down, up...")
        #expect(state.tier(of: "p3") == .two, "no result leaves the tier alone")
        #expect(!state.inWarmup && state.warmupJustEnded && !state.roundJustEnded)
        #expect(state.round == 1 && state.duels.count == 1)
        #expect(state.teams.allSatisfy { $0.health == 100 && $0.isAlive })
        #expect(state.gameInRound == 1)
    }

    @Test func theTeamWithMorePlayersThroughTakesTheGame() {
        var state = afterWarmup(teams: 2)
        let duel = state.duels[0]
        let a = state.team(duel.a)!.members, b = state.team(duel.b)!.members

        // Two through against one.
        state.apply([a[0]: duelsResult(won: true), a[1]: duelsResult(won: true),
                     b[0]: duelsResult(won: true), b[1]: duelsResult(won: false)])
        #expect(state.lastOutcomes.count == 1)
        #expect(state.lastOutcomes[0].winner == duel.a)
        #expect(state.lastOutcomes[0].beat == [a[0], a[1], b[0]])
        #expect(state.duels[0].winsA == 1 && state.duels[0].winsB == 0 && state.duels[0].played == 1)
        #expect(!state.warmupJustEnded && !state.roundJustEnded)
        #expect(state.gameInRound == 2)

        // One each: the better played game takes it.
        state.apply([a[0]: duelsResult(won: true, base: 60), a[1]: duelsResult(won: false, base: 10),
                     b[0]: duelsResult(won: false, base: 30), b[1]: duelsResult(won: true, base: 90)])
        #expect(state.lastOutcomes[0].winner == duel.b)
        #expect(state.duels[0].winsA == 1 && state.duels[0].winsB == 1)

        // Nobody through and level on points: nobody takes the game, and the duel goes to the
        // points scored over its three games.
        state.apply([a[0]: duelsResult(won: false, base: 20), a[1]: duelsResult(won: false, base: 20),
                     b[0]: duelsResult(won: false, base: 20), b[1]: duelsResult(won: false, base: 20)])
        #expect(state.lastOutcomes[0].winner == nil)
        #expect(state.roundJustEnded)
        #expect(state.finishedDuels[0].winsA == 1 && state.finishedDuels[0].winsB == 1)
        // a scored 160 + 70 + 40 = 270 over the three games, b 100 + 120 + 40 = 260.
        #expect(state.finishedDuels[0].winner == duel.a)
        #expect(state.blows.count == 1 && state.blows[0].loser == duel.b && state.blows[0].damage == DuelsRules.narrowDamage)
    }

    @Test func losingTwoNilCostsFifteenAndTwoOneCostsTen() {
        var state = afterWarmup(teams: 2)
        let first = state.duels[0]
        let winners = Set(state.team(first.a)!.members)
        // Team a wins twice: the third game isn't played.
        state.apply(duelsGame(teams: 2) { winners.contains("p\($0)") })
        #expect(!state.roundJustEnded)
        state.apply(duelsGame(teams: 2) { winners.contains("p\($0)") })
        #expect(state.roundJustEnded && state.round == 2)
        #expect(state.blows == [DuelsState.Blow(winner: first.a, loser: first.b, winnerGames: 2, loserGames: 0,
                                                damage: 15, knockedOut: false)])
        #expect(state.team(first.b)?.health == 85 && state.team(first.a)?.health == 100)
        #expect(state.duels.count == 1 && state.duels[0].played == 0, "the next round is ready")
        #expect(state.gameInRound == 1)

        // Round 2 goes 2–1 to the other team.
        let losers = Set(state.team(first.b)!.members)
        state.apply(duelsGame(teams: 2) { winners.contains("p\($0)") })
        state.apply(duelsGame(teams: 2) { losers.contains("p\($0)") })
        #expect(!state.roundJustEnded)
        state.apply(duelsGame(teams: 2) { losers.contains("p\($0)") })
        #expect(state.roundJustEnded && state.round == 3)
        #expect(state.blows.count == 1 && state.blows[0].loser == first.a)
        #expect(state.blows[0].damage == 10 && state.blows[0].winnerGames == 2 && state.blows[0].loserGames == 1)
        #expect(state.team(first.a)?.health == 90 && state.team(first.b)?.health == 85)
        #expect(state.ranking.map(\.id) == [first.a, first.b])
    }

    @Test func aDeadHeatHurtsNobody() {
        var state = afterWarmup(teams: 2)
        for _ in 0..<DuelsRules.gamesPerRound {
            #expect(!state.roundJustEnded)
            state.apply(duelsGame(teams: 2) { _ in true })
        }
        #expect(state.roundJustEnded && state.blows.isEmpty)
        #expect(state.finishedDuels[0].winner == nil)
        #expect(state.teams.allSatisfy { $0.health == 100 })
        #expect(state.round == 2 && !state.isOver)
    }

    @Test func aTeamWithNoHealthIsOutAndTheLastTeamStandingWins() {
        var state = afterWarmup(teams: 2, length: .quick)
        let strong: Set<PartyPlayerID> = ["p0", "p1"]
        var games = 0
        while !state.isOver, games < 100 {
            #expect(state.plays("p0") && state.plays("p2"))
            state.apply(duelsGame(teams: 2) { strong.contains("p\($0)") })
            games += 1
        }
        // 60 health, 15 a round, two games a round.
        #expect(games == 8)
        #expect(state.isOver && state.winner?.id == 0)
        #expect(state.team(1)?.health == 0 && state.team(1)?.isAlive == false && state.team(1)?.outIn == 4)
        #expect(state.blows.first?.knockedOut == true)
        #expect(state.ranking.map(\.id) == [0, 1])
        #expect(!state.plays("p0") && !state.plays("p2"), "nothing is left to play")
        // A finished match takes no more games.
        let before = state
        state.apply(duelsGame(teams: 2) { _ in true })
        #expect(state == before)
    }

    @Test func teamsKnockedOutEarlierFinishLower() {
        var state = afterWarmup(teams: 3, length: .quick)
        // Team 0 always gets both players through, team 1 one player, team 2 nobody.
        var games = 0
        while !state.isOver, games < 400 {
            state.apply(duelsGame(teams: 3) { $0 < 3 })
            games += 1
        }
        #expect(state.isOver)
        #expect(state.ranking.map(\.id) == [0, 1, 2])
        #expect(state.winner?.health == 60, "never lost a duel")
        #expect((state.team(2)?.outIn ?? 0) < (state.team(1)?.outIn ?? 0))
    }

    @Test func withAnOddNumberOfTeamsEachSitsOutInTurn() {
        var state = afterWarmup(teams: 3)
        var sitters: [Int] = []
        for _ in 0..<3 {
            let round = state.round
            let bye = state.bye
            #expect(bye != nil && state.duels.count == 1)
            if let bye {
                sitters.append(bye)
                #expect(state.duel(of: bye) == nil)
                #expect(state.team(bye)!.members.allSatisfy { !state.plays($0) })
            }
            #expect(state.duels[0].a != bye && state.duels[0].b != bye)
            while state.round == round { state.apply(duelsGame(teams: 3) { $0 % 2 == 0 }) }
        }
        #expect(Set(sitters) == [0, 1, 2], "nobody sits out twice before everyone has once")
        #expect(state.teams.map(\.byes).allSatisfy { $0 >= 1 })
    }

    @Test func aTeamDoesNotMeetTheSameTeamTwiceRunning() {
        for seed in UInt64(1)...40 {
            var state = afterWarmup(teams: 4, seed: seed)
            var last: [Int: Int] = [:]
            for _ in 0..<5 {
                #expect(state.duels.count == 2 && state.bye == nil)
                #expect(Set(state.duels.flatMap { [$0.a, $0.b] }) == [0, 1, 2, 3])
                for duel in state.duels {
                    #expect(last[duel.a] != duel.b, "seed \(seed) round \(state.round)")
                    last[duel.a] = duel.b
                    last[duel.b] = duel.a
                }
                let round = state.round
                // Everyone through: three dead level games, so nobody is hurt and all four stay in.
                while state.round == round { state.apply(duelsGame(teams: 4) { _ in true }) }
            }
        }
    }

    @Test func aSettledDuelWaitsForTheOthers() {
        var state = afterWarmup(teams: 4)
        let quick = state.duels[0], slow = state.duels[1]
        let quickWinners = Set(state.team(quick.a)!.members)
        let slowA = Set(state.team(slow.a)!.members), slowB = Set(state.team(slow.b)!.members)
        state.apply(duelsGame(teams: 4) { quickWinners.contains("p\($0)") || slowA.contains("p\($0)") })
        state.apply(duelsGame(teams: 4) { quickWinners.contains("p\($0)") || slowB.contains("p\($0)") })
        // One duel is over at 2–0; the other is 1–1 and plays its third game alone.
        #expect(!state.roundJustEnded && state.round == 1)
        #expect(state.duel(of: quick.a)?.isDecided == true)
        #expect(state.team(quick.a)!.members.allSatisfy { !state.plays($0) })
        #expect(state.team(quick.b)!.members.allSatisfy { !state.plays($0) })
        #expect((slowA.union(slowB)).allSatisfy { state.plays($0) })
        #expect(state.gameInRound == 3)
        #expect(state.team(quick.b)?.health == 100, "damage lands when the round ends")

        state.apply(duelsGame(teams: 4) { slowA.contains("p\($0)") })
        #expect(state.lastOutcomes.count == 1 && state.lastOutcomes[0].a == slow.a)
        #expect(state.roundJustEnded && state.round == 2)
        #expect(state.team(quick.b)?.health == 85)
        #expect(state.team(slow.b)?.health == 90)
        #expect(Set(state.blows.map(\.loser)) == [quick.b, slow.b])
    }

    @Test func everyPhoneWorksOutTheSameMatchFromTheSameResults() {
        let start = duelsStart(teams: 5, seed: 99, tiers: [1, 2, 3, 1, 2, 3, 1, 2, 3, 1])
        var rng = SeededRNG(seed: 5)
        var table = PartyTable()
        var step = DuelsState(start: start)
        var games = 0
        while !step.isOver, games < 60 {
            var results: [PartyPlayerID: PartyResult] = [:]
            for index in 0..<10 where step.plays("p\(index)") {
                results["p\(index)"] = duelsResult(won: rng.chance(0.3 + 0.06 * Double(index)))
            }
            table.seal(game: games, results: results)
            step.apply(results)
            games += 1
            #expect(DuelsState.replay(start: start, table: table, games: games) == step)
        }
        #expect(games > DuelsRules.warmupGames)
        #expect(DuelsState.replay(start: start, table: table, games: 0) == DuelsState(start: start))
        #expect(DuelsState.replay(start: start, table: table, games: table.sealedCount) == step)
    }

    @Test func aSealedGameTakesTheHostsResultsAndNoMore() {
        var table = PartyTable()
        table.record(duelsResult(won: true), player: "a", game: 0)
        table.record(duelsResult(won: true), player: "late", game: 0)
        #expect(table.sealedCount == 0)
        // The host closed the game without "late"'s result.
        table.seal(game: 0, results: ["a": duelsResult(won: true), "b": duelsResult(won: false)])
        #expect(table.sealedCount == 1)
        #expect(Set(table.results(game: 0).keys) == ["a", "b"])
        let refused = table.record(duelsResult(won: true), player: "late", game: 0)
        #expect(!refused)
        // Sealing twice changes nothing.
        table.seal(game: 0, results: [:])
        #expect(table.results(game: 0).count == 2)
        // A gap doesn't count.
        table.seal(game: 2, results: [:])
        #expect(table.sealedCount == 1)

        // A phone that walks in takes over the seals.
        var other = PartyTable()
        other.record(duelsResult(won: false), player: "late", game: 0)
        other.record(duelsResult(won: true), player: "a", game: 1)
        other.merge(table)
        #expect(Set(other.results(game: 0).keys) == ["a", "b"])
        #expect(other.result(player: "a", game: 1) != nil)
        #expect(other.sealed == [0, 2])
    }
}
