import SwiftUI

/// The Multiplayer menu: Party (host one or join one with its code) or Duel (matched with whoever
/// is looking). The Play screen shows it in place, with `onBack` taking its first step back there.
struct MultiplayerView: View {
    let onDuel: (DuelConnection, DuelSettings) -> Void
    let onParty: (PartyLaunch) -> Void
    /// When set, every step has a back button, and the first step's goes back to the Play screen.
    var onBack: (() -> Void)?

    enum Step { case root, party, join, duel }

    @State private var step: Step

    init(onDuel: @escaping (DuelConnection, DuelSettings) -> Void, onParty: @escaping (PartyLaunch) -> Void,
         start: Step = .root, onBack: (() -> Void)? = nil) {
        self.onDuel = onDuel
        self.onParty = onParty
        self.onBack = onBack
        _step = State(initialValue: start)
    }
    @State private var codeText = ""
    @State private var error: String?
    @State private var height: CGFloat = 320
    @FocusState private var codeFocused: Bool
    #if DEBUG
    @State private var playsBots = false
    #endif

    var body: some View {
        if step == .duel {
            if onBack != nil {
                VStack(spacing: 0) {
                    header("Duel")
                        .padding(.horizontal, 24)
                        .padding(.top, 28)
                    DuelSetupView(onMatched: onDuel)
                }
                .frame(maxHeight: .infinity, alignment: .top)
            } else {
                DuelSetupView(onMatched: onDuel)
            }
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
        }
    }

    @ViewBuilder
    private var root: some View {
        if onBack != nil { header("Multiplayer") }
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
    }

    @ViewBuilder
    private var party: some View {
        header("Party")
        MenuRow(symbol: "plus.circle.fill", title: "Host a party") { host() }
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
                switch step {
                case .root: onBack?()
                case .join: step = .party
                case .party, .duel: step = .root
                }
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
        enter(.host(code: PartyCode.random()))
    }

    private func joinTyped() {
        guard let code = PartyCode.normalized(codeText) else { return }
        enter(.join(code: code))
    }

    /// A party runs over Game Center, so the player has to be signed in.
    private func enter(_ launch: PartyLaunch) {
        guard GameCenter.shared.isAuthenticated else {
            error = "Sign in to Game Center to play a party."
            GameCenter.shared.retrySignIn()
            return
        }
        error = nil
        onParty(launch)
    }
}
