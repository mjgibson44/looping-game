import Testing
import Foundation
@testable import LoopingGame

/// A Royale match of players "p0", "p1"... In duos p0 and p1 are team 0, p2 and p3 team 1...
private func royaleStart(players: Int, duos: Bool = false, length: PartyLength = .standard) -> PartyStart {
    let lineup = (0..<players).map {
        PartyLineupEntry(id: "p\($0)", team: .left, startTier: 1, pair: duos ? $0 / 2 : 0)
    }
    return PartyStart(match: 1, seed: 1,
                      settings: PartySettings(format: duos ? .royaleDuos : .royale, length: length, headStart: false),
                      lineup: lineup)
}

/// One game's results: what each player scored, or nil for a player with no result.
private func royaleGame(players: Int, centiseconds: (Int) -> Int = { _ in 500 },
                        points: (Int) -> Int?) -> [PartyPlayerID: PartyResult] {
    var results: [PartyPlayerID: PartyResult] = [:]
    for index in 0..<players {
        guard let scored = points(index) else { continue }
        results["p\(index)"] = PartyResult(base: scored, points: scored, centiseconds: centiseconds(index),
                                          won: scored >= 50, tier: 1)
    }
    return results
}

struct RoyaleRulesTests {
    @Test func theLengthPicksTheGamesInARoundAndEachRoundIsATierHarder() {
        #expect(PartyLength.allCases.map(RoyaleRules.gamesPerRound) == [2, 3, 4])
        #expect((1...8).map { RoyaleRules.tier(round: $0).rawValue } == [1, 2, 3, 4, 5, 6, 6, 6])
        #expect(PartySettings(format: .royale, length: .standard, headStart: false).title == "Royale · 3 a round")
        #expect(PartySettings(format: .royaleDuos, length: .quick, headStart: true).title == "Royale duos · 2 a round")
        #expect(!PartySettings(format: .royale, length: .quick, headStart: true).usesHeadStart)
        #expect(PartyFormat.royale.isSealed && PartyFormat.royaleDuos.isSealed && PartyFormat.duels.isSealed)
        #expect(!PartyFormat.freeForAll.isSealed && !PartyFormat.teams.isSealed)
        #expect(PartyFormat.royaleDuos.usesPairs && !PartyFormat.royale.usesPairs)
    }

    @Test func theCutAlwaysLeavesAWinner() {
        #expect(RoyaleRules.cut(alive: 16, isDuos: false) == 2)
        #expect(RoyaleRules.cut(alive: 4, isDuos: false) == 2)
        #expect(RoyaleRules.cut(alive: 3, isDuos: false) == 2)
        #expect(RoyaleRules.cut(alive: 2, isDuos: false) == 1)
        #expect(RoyaleRules.cut(alive: 1, isDuos: false) == 0)
        #expect(RoyaleRules.cut(alive: 8, isDuos: true) == 1)
        #expect(RoyaleRules.cut(alive: 2, isDuos: true) == 1)
        #expect(RoyaleRules.cut(alive: 1, isDuos: true) == 0)

        #expect(RoyaleRules.rounds(entries: 16, isDuos: false) == 8)
        #expect(RoyaleRules.rounds(entries: 5, isDuos: false) == 2)
        #expect(RoyaleRules.rounds(entries: 4, isDuos: false) == 2)
        #expect(RoyaleRules.rounds(entries: 2, isDuos: false) == 1)
        #expect(RoyaleRules.rounds(entries: 8, isDuos: true) == 7)
        // Enough games are drawn for the longest match.
        for length in PartyLength.allCases {
            let settings = PartySettings(format: .royale, length: length, headStart: false)
            #expect(settings.plannedGames == 8 * RoyaleRules.gamesPerRound(length))
            #expect(PartyPlan(seed: 3, count: settings.plannedGames).games.count >= settings.plannedGames)
        }
        // A round is everyone at one tier, so a game's points are its own score.
        #expect(PartyRules.points(base: 70, tier: .six, index: 14,
                                  settings: PartySettings(format: .royale, length: .standard, headStart: true)) == 70)
    }
}

struct RoyaleStateTests {
    @Test func theBottomTwoOfEachRoundGoOutUntilOneIsLeft() {
        var state = RoyaleState(start: royaleStart(players: 6))
        #expect(state.round == 1 && state.tier == .one && state.cut == 2 && state.alive.count == 6)
        #expect(!state.isDuos && state.gamesPerRound == 3)

        // Round 1: the later a player joined, the more they score.
        for game in 1...3 {
            #expect(!state.roundJustEnded && state.gamesInRound == game - 1)
            state.apply(royaleGame(players: 6) { 10 * ($0 + 1) })
        }
        #expect(state.roundJustEnded)
        #expect(state.lastRound.map(\.id) == [5, 4, 3, 2, 1, 0])
        #expect(state.lastRound.map(\.points) == [180, 150, 120, 90, 60, 30])
        #expect(state.lastRound.filter(\.isOut).map(\.id) == [1, 0])
        #expect(state.round == 2 && state.gamesInRound == 0 && state.tier == .two && state.cut == 2)
        #expect(state.alive.map(\.id) == [2, 3, 4, 5])
        #expect(state.alive.allSatisfy { $0.roundPoints == 0 }, "every round starts level")
        #expect(state.entry(5)?.totalPoints == 180)
        #expect(state.entry(0)?.outIn == 1 && state.entry(0)?.roundPoints == 30)
        #expect(!state.plays("p0") && !state.plays("p1") && state.plays("p2") && !state.plays("stranger"))

        // Round 2 goes the other way: the leaders of round 1 are the ones who go out.
        for _ in 1...3 { state.apply(royaleGame(players: 6) { 10 * (6 - $0) }) }
        #expect(state.lastRound.map(\.id) == [2, 3, 4, 5])
        #expect(state.lastRound.filter(\.isOut).map(\.id) == [4, 5])
        #expect(state.round == 3 && state.tier == .three && state.cut == 1 && !state.isOver)
        #expect(state.winner == nil)

        // Round 3: the last two.
        for _ in 1...3 { state.apply(royaleGame(players: 6) { $0 == 3 ? 50 : 40 }) }
        #expect(state.isOver && state.roundJustEnded && state.round == 3)
        #expect(state.winner?.id == 3 && state.winner?.members == ["p3"])
        #expect(state.ranking.map(\.id) == [3, 2, 4, 5, 1, 0])
        #expect(state.ranking.map(\.outIn) == [nil, 3, 2, 2, 1, 1])
        #expect((0..<6).allSatisfy { !state.plays("p\($0)") })
        // A finished match takes no more games.
        let before = state
        state.apply(royaleGame(players: 6) { _ in 100 })
        #expect(state == before)
    }

    @Test func aTieGoesToTheMatchPointsThenToTheQuicker() {
        // Level on the round and on the match: the quicker players stay in.
        var state = RoyaleState(start: royaleStart(players: 4, length: .quick))
        for _ in 1...2 { state.apply(royaleGame(players: 4, centiseconds: { 500 - 100 * $0 }) { _ in 50 }) }
        #expect(state.lastRound.map(\.id) == [3, 2, 1, 0])
        #expect(state.lastRound.filter(\.isOut).map(\.id) == [1, 0])

        // Level on the round only: the points over the match come before the time.
        state = RoyaleState(start: royaleStart(players: 4, length: .quick))
        for _ in 1...2 { state.apply(royaleGame(players: 4) { 100 - 10 * $0 }) }
        #expect(state.alive.map(\.id) == [0, 1])
        for _ in 1...2 { state.apply(royaleGame(players: 4, centiseconds: { $0 == 0 ? 900 : 100 }) { _ in 50 }) }
        #expect(state.isOver && state.winner?.id == 0, "p0 has 300 over the match to p1's 280")
    }

    @Test func aPlayerWithNoResultScoresNothing() {
        var state = RoyaleState(start: royaleStart(players: 4, length: .quick))
        for _ in 1...2 { state.apply(royaleGame(players: 4) { $0 == 3 ? nil : 10 }) }
        #expect(state.lastRound.map(\.points) == [20, 20, 20, 0])
        #expect(state.lastRound.last?.id == 3 && state.lastRound.last?.isOut == true)
        #expect(state.alive.count == 2)
    }

    @Test func duosAddUpBothPlayersAndTheBottomTeamGoesOut() {
        var state = RoyaleState(start: royaleStart(players: 6, duos: true))
        #expect(state.isDuos && state.entries.count == 3 && state.cut == 1)
        #expect(state.entries.map(\.members) == [["p0", "p1"], ["p2", "p3"], ["p4", "p5"]])
        // p1 isn't there, but p0 scores enough for two.
        let scores: [Int?] = [100, nil, 40, 40, 30, 30]
        for _ in 1...3 { state.apply(royaleGame(players: 6) { scores[$0] }) }
        #expect(state.lastRound.map(\.id) == [0, 1, 2])
        #expect(state.lastRound.map(\.points) == [300, 240, 180])
        #expect(state.lastRound.filter(\.isOut).map(\.id) == [2])
        #expect(!state.plays("p4") && !state.plays("p5") && state.plays("p1"))
        #expect(state.round == 2 && state.cut == 1)

        for _ in 1...3 { state.apply(royaleGame(players: 6) { $0 >= 2 ? 60 : 20 }) }
        #expect(state.isOver && state.winner?.members == ["p2", "p3"])
        #expect(state.ranking.map(\.id) == [1, 0, 2])
    }

    @Test func everyPhoneWorksOutTheSameRoyaleFromTheSameResults() {
        let start = royaleStart(players: 9)
        var rng = SeededRNG(seed: 11)
        var table = PartyTable()
        var step = RoyaleState(start: start)
        var games = 0
        while !step.isOver, games < 40 {
            var results: [PartyPlayerID: PartyResult] = [:]
            for index in 0..<9 where step.plays("p\(index)") {
                let scored = Int(rng.next() % 101)
                results["p\(index)"] = PartyResult(base: scored, points: scored, centiseconds: Int(rng.next() % 2000),
                                                  won: scored >= 50, tier: step.tier.rawValue)
            }
            table.seal(game: games, results: results)
            step.apply(results)
            games += 1
            #expect(RoyaleState.replay(start: start, table: table, games: games) == step)
        }
        // 9, 7, 5, 3, 1: four rounds of three games.
        #expect(step.isOver && games == 12)
        #expect(step.ranking.count == 9 && step.alive.count == 1)
        #expect(RoyaleState.replay(start: start, table: table, games: 0) == RoyaleState(start: start))
    }
}
