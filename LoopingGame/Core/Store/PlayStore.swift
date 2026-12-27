import Foundation
import StoreKit

/// Free plays and the one-time unlock (a StoreKit non-consumable) that makes every mode free and
/// lets the player host a party.
///
/// Free players spend a play on each Solo run and Practice High score run (and each Play again or
/// restart), each Duel and each party they join. The dailies and one-game Practice never cost a play. Hosting a party needs the
/// unlock. The plays are in `PlayAllowance`.
@Observable
final class PlayStore {
    static let shared = PlayStore()

    /// The unlock's App Store product. `Config/TwoThumbsUp.storekit` has a copy for testing in Xcode.
    static let productID = "com.mgibson.loopinggame.unlock"

    /// Free plays left (meaningless once unlocked).
    private(set) var allowance: PlayAllowance
    /// The player owns the unlock.
    private(set) var isUnlocked: Bool
    /// The unlock as the App Store sells it, once loaded; nil until then or when it can't be found.
    private(set) var product: Product?
    /// A purchase or restore is under way.
    private(set) var isBusy = false
    /// Something to tell the player after a purchase or restore that didn't unlock.
    var notice: String?

    private let defaults: UserDefaults
    private var updates: Task<Void, Never>?

    private static let allowanceKey = "plays.allowance"
    private static let unlockedKey = "plays.unlocked"
    #if DEBUG
    private static let debugUnlockedKey = "plays.debugUnlocked"
    #endif

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        let today = DailyDay.today.key
        if let data = defaults.data(forKey: Self.allowanceKey),
           let saved = try? JSONDecoder().decode(PlayAllowance.self, from: data) {
            allowance = saved
        } else {
            allowance = PlayAllowance(day: today)
        }
        isUnlocked = defaults.bool(forKey: Self.unlockedKey)
        #if DEBUG
        if defaults.bool(forKey: Self.debugUnlockedKey) { isUnlocked = true }
        // `-plays <n>` sets the free plays left; `-unlocked` / `-locked` force the unlock on or off.
        let arguments = ProcessInfo.processInfo.arguments
        if let index = arguments.firstIndex(of: "-plays"), index + 1 < arguments.count,
           let plays = Int(arguments[index + 1]) {
            allowance.set(plays: plays)
        }
        if arguments.contains("-unlocked") { isUnlocked = true }
        if arguments.contains("-locked") {
            isUnlocked = false
            defaults.set(false, forKey: Self.debugUnlockedKey)
        }
        #endif
        refresh()
    }

    // MARK: Plays

    /// Free plays left today, after any top-up for a new day.
    var playsLeft: Int { allowance.plays }

    /// The player can start something that costs a play.
    var canPlay: Bool { isUnlocked || allowance.plays > 0 }

    /// Hosting a party needs the unlock.
    var canHost: Bool { isUnlocked }

    /// When the plays next top up (`PlayAllowance.dailyRefill`), with the dailies.
    var nextRefill: Date { DailyDay.nextStart() }

    /// Tops the plays up if a new day has started since they were last looked at.
    func refresh() {
        var allowance = allowance
        allowance.roll(to: DailyDay.today.key)
        if allowance != self.allowance {
            self.allowance = allowance
            save()
        }
    }

    /// Takes a play for something about to start. True when it can go ahead (always, once
    /// unlocked); false when the player is out of plays and should see the unlock.
    func spendPlay() -> Bool {
        if isUnlocked { return true }
        var allowance = allowance
        let spent = allowance.spend(today: DailyDay.today.key)
        self.allowance = allowance
        save()
        return spent
    }

    private func save() {
        if let data = try? JSONEncoder().encode(allowance) {
            defaults.set(data, forKey: Self.allowanceKey)
        }
    }

    // MARK: The unlock

    /// At launch: listens for purchases made elsewhere (another device, Ask to Buy, a refund),
    /// checks what the player owns and loads the product for its price.
    func start() {
        guard updates == nil else { return }
        updates = Task { [weak self] in
            for await update in Transaction.updates {
                guard case .verified(let transaction) = update else { continue }
                await self?.checkEntitlement()
                await transaction.finish()
            }
        }
        Task {
            await checkEntitlement()
            await loadProduct()
        }
    }

    func loadProduct() async {
        guard product == nil else { return }
        product = try? await Product.products(for: [Self.productID]).first
    }

    /// Reads whether the player owns the unlock (and it hasn't been refunded).
    func checkEntitlement() async {
        var owns = false
        for await entitlement in Transaction.currentEntitlements {
            if case .verified(let transaction) = entitlement,
               transaction.productID == Self.productID, transaction.revocationDate == nil {
                owns = true
            }
        }
        setUnlocked(owns)
    }

    private func setUnlocked(_ owns: Bool) {
        var unlocked = owns
        #if DEBUG
        if defaults.bool(forKey: Self.debugUnlockedKey) || ProcessInfo.processInfo.arguments.contains("-unlocked") {
            unlocked = true
        }
        #endif
        isUnlocked = unlocked
        defaults.set(owns, forKey: Self.unlockedKey)
    }

    func purchase() async {
        guard !isBusy else { return }
        notice = nil
        if product == nil { await loadProduct() }
        guard let product else {
            notice = "The App Store isn't available right now. Try again later."
            return
        }
        isBusy = true
        defer { isBusy = false }
        do {
            switch try await product.purchase() {
            case .success(let result):
                guard case .verified(let transaction) = result else {
                    notice = "The purchase couldn't be verified."
                    return
                }
                await transaction.finish()
                await checkEntitlement()
            case .pending:
                notice = "Waiting for approval. It unlocks as soon as it's approved."
            case .userCancelled:
                break
            @unknown default:
                break
            }
        } catch {
            notice = error.localizedDescription
        }
    }

    /// Restore Purchases: syncs with the App Store, which may ask the player to sign in.
    func restore() async {
        guard !isBusy else { return }
        notice = nil
        isBusy = true
        defer { isBusy = false }
        do {
            try await AppStore.sync()
        } catch {
            if !(error is CancellationError) { notice = error.localizedDescription }
            return
        }
        await checkEntitlement()
        if !isUnlocked { notice = "No purchase to restore on this Apple Account." }
    }

    #if DEBUG
    /// Debug builds on a phone can't buy the unlock until it's set up in App Store Connect, so
    /// the unlock screen offers this in its place.
    func debugSetUnlocked(_ unlocked: Bool) {
        defaults.set(unlocked, forKey: Self.debugUnlockedKey)
        isUnlocked = unlocked
    }

    func debugSetPlays(_ plays: Int) {
        allowance.set(plays: plays)
        save()
    }
    #endif
}
