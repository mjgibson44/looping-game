import SwiftUI

/// Why the unlock screen is showing.
enum UnlockReason: String, Identifiable {
    /// The player tried to start something with no free plays left.
    case outOfPlays
    /// The player tried to host a party.
    case host
    /// The player tapped the plays line in a menu.
    case info

    var id: String { rawValue }
}

/// The unlock screen: what the one-time purchase gives, its price, Restore Purchases, and when
/// the free plays next top up.
struct UnlockView: View {
    let reason: UnlockReason
    /// Called once the player owns the unlock.
    var onUnlocked: () -> Void = {}

    @Environment(\.dismiss) private var dismiss
    @State private var store = PlayStore.shared
    @State private var height: CGFloat = 480

    var body: some View {
        VStack(spacing: 14) {
            Image(systemName: reason == .host ? "person.3.fill" : "hand.thumbsup.fill")
                .font(.system(size: 40, weight: .bold))
                .foregroundStyle(Theme.accent)
                .padding(.top, 4)
            Text(title)
                .font(.system(.title2, design: .rounded).weight(.heavy))
                .multilineTextAlignment(.center)
            Text(message)
                .font(.system(.body, design: .rounded))
                .foregroundStyle(Theme.mutedInk)
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)

            VStack(alignment: .leading, spacing: 8) {
                perk("infinity", "Unlimited Solo runs and duels")
                perk("person.3.fill", "Host parties for up to \(PartyRules.maxPlayers) players")
                perk("calendar", "Dailies and one-game Practice stay free for everyone")
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(14)
            .card()

            if store.isUnlocked {
                Label("Unlocked. Thank you!", systemImage: "checkmark.circle.fill")
                    .font(.system(.headline, design: .rounded).weight(.heavy))
                    .frame(maxWidth: .infinity, minHeight: 56)
            } else {
                Button {
                    Task { await store.purchase() }
                } label: {
                    Group {
                        if store.isBusy {
                            ProgressView().tint(Theme.background)
                        } else if let price = store.product?.displayPrice {
                            Text("Unlock for \(price)")
                        } else {
                            Text("Unlock")
                        }
                    }
                    .frame(maxWidth: .infinity, minHeight: 56)
                }
                .buttonStyle(PrimaryButtonStyle())
                .disabled(store.isBusy)

                Button("Restore Purchases") {
                    Task { await store.restore() }
                }
                .font(.system(.subheadline, design: .rounded).weight(.semibold))
                .foregroundStyle(Theme.ink)
                .disabled(store.isBusy)
            }

            if let notice = store.notice {
                Text(notice)
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(Theme.failure)
                    .multilineTextAlignment(.center)
            }

            #if DEBUG
            debugControls
            #endif
        }
        .foregroundStyle(Theme.ink)
        .padding(.horizontal, 24)
        .padding(.top, 28)
        .padding(.bottom, 16)
        .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { height = $0 }
        .presentationDetents([.height(height)])
        .presentationDragIndicator(.visible)
        .presentationBackground(Theme.background)
        .task { await store.loadProduct() }
        .onAppear {
            store.notice = nil
            store.refresh()
        }
        .onChange(of: store.isUnlocked) { _, unlocked in
            guard unlocked else { return }
            Haptics.success()
            Task {
                try? await Task.sleep(for: .milliseconds(700))
                dismiss()
                onUnlocked()
            }
        }
    }

    private var title: String {
        if store.isUnlocked { return "Two Thumbs Up" }
        return switch reason {
        case .outOfPlays: "Out of free plays"
        case .host: "Host a party"
        case .info: store.playsLeft == 1 ? "1 free play left" : "\(store.playsLeft) free plays left"
        }
    }

    private var message: String {
        let refill = "You'll have \(PlayAllowance.dailyRefill) free plays again at \(store.nextRefill.formatted(date: .omitted, time: .shortened))."
        return switch reason {
        case .outOfPlays: "\(refill) Or unlock the full game once and play as much as you like."
        case .host: "Hosting a party comes with the full game. Anyone can join your party with a free play."
        case .info: store.playsLeft < PlayAllowance.dailyRefill
            ? "\(refill) Or unlock the full game once and play as much as you like."
            : "A Solo run, a High score run, a duel or joining a party uses one. Or unlock the full game once and play as much as you like."
        }
    }

    private func perk(_ symbol: String, _ text: String) -> some View {
        Label {
            Text(text).font(.system(.subheadline, design: .rounded).weight(.semibold))
        } icon: {
            Image(systemName: symbol)
                .font(.subheadline.weight(.bold))
                .foregroundStyle(Theme.accent)
                .frame(width: 24)
        }
    }

    #if DEBUG
    /// The App Store product doesn't exist yet, so a debug build can fake the purchase.
    private var debugControls: some View {
        HStack(spacing: 16) {
            Button(store.isUnlocked ? "Lock (debug)" : "Unlock (debug)") {
                store.debugSetUnlocked(!store.isUnlocked)
            }
            Button("0 plays (debug)") { store.debugSetPlays(0) }
            Button("20 plays (debug)") { store.debugSetPlays(PlayAllowance.starting) }
        }
        .font(.caption.weight(.semibold))
        .foregroundStyle(Theme.mutedInk)
    }
    #endif
}

/// A line under a menu for free players: how many free plays are left, tapping it opens the
/// unlock screen (which has Restore Purchases). Hidden once unlocked, except in debug builds,
/// where it stays so the unlock can be turned off again.
struct PlaysLine: View {
    @State private var store = PlayStore.shared
    @State private var showsUnlock = false

    var body: some View {
        Group {
            if !store.isUnlocked {
                button(store.playsLeft == 1 ? "1 free play left" : "\(store.playsLeft) free plays left",
                       detail: "Unlock")
            } else {
                #if DEBUG
                button("Unlocked", detail: "Debug")
                #endif
            }
        }
        .sheet(isPresented: $showsUnlock) { UnlockView(reason: .info) }
        .onAppear { store.refresh() }
    }

    private func button(_ title: String, detail: String) -> some View {
        Button { showsUnlock = true } label: {
            HStack(spacing: 6) {
                Text(title)
                    .foregroundStyle(Theme.mutedInk)
                Text(detail)
                    .foregroundStyle(Theme.accent)
            }
            .font(.system(.subheadline, design: .rounded).weight(.semibold))
            .frame(maxWidth: .infinity, minHeight: 32)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}
