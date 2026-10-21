import SwiftUI

/// Picks the duel format (and for Tug of War the pack and difficulty), then looks for an opponent
/// who picked the same.
struct DuelSetupView: View {
    let onMatched: (DuelConnection, DuelSettings) -> Void

    @State private var settings = DuelSettingsStore.last
    @State private var search: Task<Void, Never>?
    @State private var error: String?
    @State private var height: CGFloat = 480

    private var isSearching: Bool { search != nil }

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            if isSearching {
                searching
            } else {
                setting("Format", selection: $settings.format.animation(.easeOut(duration: 0.2)))
                Text(settings.format.summary)
                    .font(.subheadline)
                    .foregroundStyle(Theme.mutedInk)
                    .fixedSize(horizontal: false, vertical: true)
                if settings.format != .showdown {
                    setting("Pack", selection: $settings.pack)
                    setting("Difficulty", selection: $settings.difficulty)
                }
                if let error {
                    Label(error, systemImage: "exclamationmark.triangle.fill")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(Theme.failure)
                }
                findButton
                #if DEBUG
                Button("Play a bot (debug)") {
                    DuelSettingsStore.last = settings
                    onMatched(BotDuelConnection(), settings.normalized)
                }
                .font(.subheadline.weight(.semibold))
                .frame(maxWidth: .infinity)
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
    }

    private var findButton: some View {
        Button(action: find) {
            Label("Find opponent", systemImage: "person.2.fill")
                .font(.system(.title2, design: .rounded).weight(.heavy))
                .foregroundStyle(.white)
                .frame(maxWidth: .infinity, minHeight: 60)
                .background(RoundedRectangle(cornerRadius: Theme.cornerRadius, style: .continuous).fill(Theme.accent))
        }
        .buttonStyle(.plain)
    }

    private var searching: some View {
        VStack(spacing: 16) {
            ProgressView()
                .controlSize(.large)
                .padding(.top, 8)
            Text("Looking for an opponent")
                .font(.system(.title3, design: .rounded).weight(.heavy))
            Text("You'll be matched with someone who picked \(settings.normalized.title).")
                .font(.subheadline)
                .foregroundStyle(Theme.mutedInk)
                .multilineTextAlignment(.center)
            Button("Cancel", action: cancel)
                .buttonStyle(.bordered)
                .controlSize(.large)
        }
        .frame(maxWidth: .infinity)
    }

    private func find() {
        guard GameCenter.shared.isAuthenticated else {
            error = "Sign in to Game Center to duel."
            GameCenter.shared.retrySignIn()
            return
        }
        error = nil
        DuelSettingsStore.last = settings
        let settings = settings.normalized
        search = Task {
            do {
                let connection = try await DuelMatchmaker.findOpponent(settings)
                search = nil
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
        DuelMatchmaker.cancel()
    }

    private func setting<Option: CaseIterable & Identifiable & Hashable & Titled>(
        _ title: String, selection: Binding<Option>
    ) -> some View where Option.AllCases: RandomAccessCollection {
        VStack(alignment: .leading, spacing: 8) {
            Text(title)
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(Theme.mutedInk)
            Picker(title, selection: selection) {
                ForEach(Option.allCases) { Text($0.title).tag($0) }
            }
            .pickerStyle(.segmented)
        }
    }
}

extension DuelFormat: Titled {}
