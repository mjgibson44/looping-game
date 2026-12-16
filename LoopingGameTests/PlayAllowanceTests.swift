import Foundation
import Testing
@testable import LoopingGame

struct PlayAllowanceTests {
    @Test func startsWithTheStarterPlays() {
        let allowance = PlayAllowance(day: "2026-12-08")
        #expect(allowance.plays == PlayAllowance.starting)
    }

    @Test func spendingTakesOneUntilNoneAreLeft() {
        var allowance = PlayAllowance(plays: 2, day: "2026-12-08")
        let first = allowance.spend(today: "2026-12-08")
        let second = allowance.spend(today: "2026-12-08")
        let third = allowance.spend(today: "2026-12-08")
        #expect(first)
        #expect(second)
        #expect(!third)
        #expect(allowance.plays == 0)
    }

    @Test func aNewDayTopsUpToTheDailyRefill() {
        var allowance = PlayAllowance(plays: 0, day: "2026-12-08")
        let spent = allowance.spend(today: "2026-12-09")
        #expect(spent)
        #expect(allowance.plays == PlayAllowance.dailyRefill - 1)
        #expect(allowance.day == "2026-12-09")
    }

    @Test func aTopUpNeverTakesSparePlaysAway() {
        var allowance = PlayAllowance(plays: 12, day: "2026-12-08")
        allowance.roll(to: "2026-12-09")
        #expect(allowance.plays == 12)
    }

    @Test func theSameDayOrAnEarlierOneDoesNotTopUp() {
        var allowance = PlayAllowance(plays: 0, day: "2026-12-08")
        allowance.roll(to: "2026-12-08")
        #expect(allowance.plays == 0)
        allowance.roll(to: "2026-12-07")
        #expect(allowance.plays == 0)
        #expect(allowance.day == "2026-12-08")
    }

    @Test func daysFarApartTopUpOnlyOnce() {
        var allowance = PlayAllowance(plays: 1, day: "2026-12-08")
        allowance.roll(to: "2027-01-20")
        #expect(allowance.plays == PlayAllowance.dailyRefill)
    }

    @Test func soloRunsCostAPlayButDailiesAndHighScoreDoNot() {
        #expect(RunConfig(mode: .standard).costsPlay)
        #expect(!RunConfig.highScore(.stacker).costsPlay)
        var daily = RunConfig()
        daily.play(DailyChallenge(kind: .classic))
        #expect(!daily.costsPlay)
    }

    @Test func storeSpendsAndSavesPlays() throws {
        let defaults = try #require(UserDefaults(suiteName: "PlayAllowanceTests"))
        defaults.removePersistentDomain(forName: "PlayAllowanceTests")
        let store = PlayStore(defaults: defaults)
        guard !store.isUnlocked else { return }
        #expect(store.playsLeft == PlayAllowance.starting)
        #expect(store.spendPlay())
        #expect(PlayStore(defaults: defaults).playsLeft == PlayAllowance.starting - 1)
        #expect(!PlayStore(defaults: defaults).canHost)
    }
}
