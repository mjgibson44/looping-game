import SwiftUI

/// The Duel menu: one button per format and difficulty. Picking one looks for an opponent who
/// picked the same.
struct DuelSetupView: View {
    let onMatched: (DuelConnection, DuelSettings) -> Void

    @State private var settings = DuelSettings()
    @State private var search: Task<Void, Never>?
    @State private var error: String?
    /// Which try at connecting the search is on (see `DuelMatchmaker.attempts`).
    @State private var attempt = 1
    @State private var height: CGFloat = 480
    @State private var unlock: UnlockReason?
    #if DEBUG
    @State private var playsBot = false
    #endif

    private var isSearching: Bool { search != nil }

    var body: some View {
        VStack(spacing: 12) {
            if isSearching {
                searching
            } else {
                ForEach(DuelSettings.all, id: \.self) { option in
                    MenuRow(symbol: option.format.symbol, title: option.title) {
                        pick(option)
                    }
                }
                if let error {
                    Label(error, systemImage: "exclamationmark.triangle.fill")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(Theme.failure)
                }
                #if DEBUG
                Toggle("Play a bot (debug)", isOn: $playsBot)
                    .font(.subheadline.weight(.semibold))
                #endif
            }
        }
        .padding(.horizontal, 24)
        .padding(.top, 28)
        .padding(.bottom, 16)
        .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { height = $0 }
        .presentationDetents([.height(height)])
        .presentationDragIndicator(.visible)
        .presentationBackground(Theme.background)
        .onDisappear(perform: cancel)
        .sheet(item: $unlock) { UnlockView(reason: $0) }
    }

    private var searching: some View {
        VStack(spacing: 16) {
            ProgressView()
                .controlSize(.large)
                .padding(.top, 8)
            Text("Looking for an opponent")
                .font(.system(.title3, design: .rounded).weight(.heavy))
            Text(attempt > 1
                ? "The connection dropped. Trying again (\(attempt) of \(DuelMatchmaker.attempts))."
                : "You'll be matched with someone who picked \(settings.title).")
                .font(.subheadline)
                .foregroundStyle(Theme.mutedInk)
                .multilineTextAlignment(.center)
            Button("Cancel", action: cancel)
                .buttonStyle(SecondaryButtonStyle())
        }
        .frame(maxWidth: .infinity)
    }

    private func pick(_ option: DuelSettings) {
        settings = option
        #if DEBUG
        if playsBot {
            onMatched(BotDuelConnection(), option)
            return
        }
        #endif
        // A duel costs a free play, taken once an opponent is found.
        guard PlayStore.shared.canPlay else {
            unlock = .outOfPlays
            return
        }
        find()
    }

    private func find() {
        guard GameCenter.shared.isAuthenticated else {
            error = "Sign in to Game Center to duel."
            GameCenter.shared.retrySignIn()
            return
        }
        error = nil
        attempt = 1
        let settings = settings
        search = Task {
            do {
                let connection: DuelConnection
                if Relay.isOn {
                    connection = try await RelayDuelMatchmaker.findOpponent(settings)
                } else {
                    connection = try await DuelMatchmaker.findOpponent(settings) { attempt = $0 }
                }
                search = nil
                _ = PlayStore.shared.spendPlay()
                onMatched(connection, settings)
            } catch {
                if search != nil, !(error is CancellationError) {
                    self.error = error.localizedDescription
                }
                search = nil
            }
        }
    }

    private func cancel() {
        guard let task = search else { return }
        search = nil
        task.cancel()
        if Relay.isOn {
            RelayDuelMatchmaker.cancel()
        } else {
            DuelMatchmaker.cancel()
        }
    }
}
