import SwiftUI

/// The Multiplayer menu: Party (host one or join one with its code) or Duel (matched with whoever
/// is looking).
struct MultiplayerView: View {
    let onDuel: (DuelConnection, DuelSettings) -> Void
    let onParty: (PartyLaunch) -> Void

    private enum Step { case root, party, join, duel }

    @State private var step = Step.root
    @State private var codeText = ""
    @State private var error: String?
    @State private var height: CGFloat = 320
    @FocusState private var codeFocused: Bool
    @State private var unlock: UnlockReason?
    #if DEBUG
    @State private var playsBots = false
    #endif

    var body: some View {
        if step == .duel {
            DuelSetupView(onMatched: onDuel)
        } else {
            VStack(spacing: 12) {
                switch step {
                case .root, .duel: root
                case .party: party
                case .join: join
                }
                if let error {
                    Label(error, systemImage: "exclamationmark.triangle.fill")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(Theme.failure)
                }
            }
            .padding(.horizontal, 24)
            .padding(.top, 28)
            .padding(.bottom, 16)
            .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { height = $0 }
            .frame(maxHeight: .infinity, alignment: .top)
            // Typing the code needs room for the keyboard.
            .presentationDetents(step == .join ? [.large] : [.height(height)])
            .presentationDragIndicator(.visible)
            .presentationBackground(Theme.background)
            .sheet(item: $unlock) { UnlockView(reason: $0) }
        }
    }

    @ViewBuilder
    private var root: some View {
        if let code = PartyStore.rejoinCode {
            MenuRow(symbol: "arrow.uturn.backward", title: "Rejoin party \(code)") { enter(.join(code: code)) }
        }
        MenuRow(symbol: PartyFormat.freeForAll.symbol, title: "Party") {
            error = nil
            step = .party
        } trailing: {
            detail("2 to \(PartyRules.maxPlayers) players")
        }
        MenuRow(symbol: "person.2.fill", title: "Duel") {
            step = .duel
        } trailing: {
            detail("1 v 1")
        }
        PlaysLine()
    }

    @ViewBuilder
    private var party: some View {
        header("Party")
        MenuRow(symbol: "plus.circle.fill", title: "Host a party") { host() } trailing: {
            if !PlayStore.shared.canHost {
                Image(systemName: "lock.fill")
                    .font(.subheadline.weight(.bold))
                    .foregroundStyle(Theme.mutedInk)
            }
        }
        MenuRow(symbol: "number", title: "Join a party") {
            error = nil
            step = .join
            codeFocused = true
        }
        #if DEBUG
        Toggle("Play bots (debug)", isOn: $playsBots)
            .font(.subheadline.weight(.semibold))
        #endif
    }

    @ViewBuilder
    private var join: some View {
        header("Join a party")
        Text("Type the host's 4-letter code")
            .font(.subheadline.weight(.semibold))
            .foregroundStyle(Theme.mutedInk)
        TextField("CODE", text: $codeText)
            .font(.system(size: 44, weight: .heavy, design: .rounded))
            .multilineTextAlignment(.center)
            .textInputAutocapitalization(.characters)
            .autocorrectionDisabled()
            .keyboardType(.asciiCapable)
            .submitLabel(.join)
            .focused($codeFocused)
            .onAppear { codeFocused = true }
            .frame(minHeight: 76)
            .card()
            .onChange(of: codeText) { _, text in
                let cleaned = String(text.uppercased().filter { PartyCode.alphabet.contains($0) }.prefix(PartyCode.length))
                if cleaned != text { codeText = cleaned }
            }
            .onSubmit(joinTyped)
        Button(action: joinTyped) {
            Text("Join").frame(maxWidth: .infinity, minHeight: 56)
        }
        .buttonStyle(PrimaryButtonStyle())
        .disabled(PartyCode.normalized(codeText) == nil)
    }

    private func header(_ title: String) -> some View {
        HStack(spacing: 10) {
            Button {
                error = nil
                codeFocused = false
                step = step == .join ? .party : .root
            } label: {
                Image(systemName: "chevron.left")
                    .font(.subheadline.weight(.heavy))
                    .foregroundStyle(Theme.ink)
                    .frame(width: 36, height: 36)
                    .background(Circle().fill(Theme.surface))
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Back")
            Text(title)
                .font(.system(.title3, design: .rounded).weight(.heavy))
            Spacer()
        }
    }

    private func detail(_ text: String) -> some View {
        Text(text)
            .font(.subheadline.weight(.semibold))
            .foregroundStyle(Theme.mutedInk)
    }

    private func host() {
        #if DEBUG
        if playsBots {
            onParty(.bots(5))
            return
        }
        #endif
        // Hosting comes with the unlock.
        guard PlayStore.shared.canHost else {
            unlock = .host
            return
        }
        enter(.host(code: PartyCode.random()))
    }

    private func joinTyped() {
        guard let code = PartyCode.normalized(codeText) else { return }
        // Joining costs a free play (rejoining a party already joined doesn't).
        guard PlayStore.shared.canPlay else {
            codeFocused = false
            unlock = .outOfPlays
            return
        }
        enter(.join(code: code), spendsPlay: true)
    }

    /// A party runs over Game Center, so the player has to be signed in.
    private func enter(_ launch: PartyLaunch, spendsPlay: Bool = false) {
        guard GameCenter.shared.isAuthenticated else {
            error = "Sign in to Game Center to play a party."
            GameCenter.shared.retrySignIn()
            return
        }
        error = nil
        if spendsPlay, !PlayStore.shared.spendPlay() {
            unlock = .outOfPlays
            return
        }
        onParty(launch)
    }
}
