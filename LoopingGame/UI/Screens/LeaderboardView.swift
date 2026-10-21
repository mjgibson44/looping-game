import GameKit
import SwiftUI

/// A mode's Game Center streak leaderboard, drawn in the app: the top scores and the player's own
/// rank. Pickers at the top switch to another mode's board.
struct LeaderboardView: View {
    @Environment(\.dismiss) private var dismiss
    @State private var mode: RunMode
    @State private var scope = Scope.global
    @State private var state = LoadState.loading

    init(mode: RunMode) {
        _mode = State(initialValue: mode)
    }

    enum Scope: String, CaseIterable, Identifiable {
        case global = "Everyone"
        case friends = "Friends"
        var id: String { rawValue }
    }

    enum LoadState {
        case loading
        case signedOut
        case failed(String)
        case loaded(GameCenter.Board)
    }

    /// Reloads when either the mode or the scope changes.
    private struct Board: Equatable {
        let mode: RunMode
        let scope: Scope
    }

    var body: some View {
        NavigationStack {
            content
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .safeAreaInset(edge: .top, spacing: 0) { modePicker }
                .navigationTitle("Best streaks")
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .confirmationAction) {
                        Button("Done") { dismiss() }
                    }
                    ToolbarItem(placement: .principal) {
                        Picker("Scope", selection: $scope) {
                            ForEach(Scope.allCases) { Text($0.rawValue).tag($0) }
                        }
                        .pickerStyle(.segmented)
                        .frame(width: 200)
                    }
                }
        }
        .task(id: Board(mode: mode.normalized, scope: scope)) { await load() }
    }

    private var modePicker: some View {
        HStack(spacing: 8) {
            menu("Style", selection: $mode.style)
            if mode.style == .infinite {
                Picker("Game", selection: $mode.infiniteGameSelection) {
                    ForEach(MiniGameID.infiniteGames) { Text(MiniGameRegistry.descriptor(for: $0).title).tag($0) }
                }
                .pickerStyle(.menu)
                .frame(maxWidth: .infinity)
                .background(Capsule().fill(Theme.surfaceStrong))
            } else {
                menu("Pack", selection: $mode.pack)
                menu("Difficulty", selection: $mode.difficulty)
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 8)
        .background(.bar)
    }

    private func menu<Option: CaseIterable & Identifiable & Hashable & Titled>(
        _ title: String, selection: Binding<Option>
    ) -> some View where Option.AllCases: RandomAccessCollection {
        Picker(title, selection: selection) {
            ForEach(Option.allCases) { Text($0.title).tag($0) }
        }
        .pickerStyle(.menu)
        .frame(maxWidth: .infinity)
        .background(Capsule().fill(Theme.surfaceStrong))
    }

    @ViewBuilder
    private var content: some View {
        switch state {
        case .loading:
            ProgressView().frame(maxWidth: .infinity, maxHeight: .infinity)
        case .signedOut:
            message("Sign in to Game Center", detail: "Open Settings → Game Center, sign in, then come back.",
                    symbol: "person.crop.circle.badge.exclamationmark", retry: true)
        case .failed(let error):
            message("Couldn't load the leaderboard", detail: error, symbol: "exclamationmark.triangle", retry: true)
        case .loaded(let board):
            if board.entries.isEmpty {
                message("No scores yet", detail: "Finish a \(mode.normalized.title) run to post your streak.", symbol: "trophy", retry: false)
            } else {
                List {
                    if let me = board.localPlayer, !board.entries.contains(where: { $0.isLocalPlayer }) {
                        Section("You") { row(me) }
                    }
                    Section("\(board.totalPlayers) \(board.totalPlayers == 1 ? "player" : "players")") {
                        ForEach(board.entries) { row($0) }
                    }
                }
            }
        }
    }

    private func row(_ entry: GameCenter.Entry) -> some View {
        HStack(spacing: 12) {
            Text("\(entry.rank)")
                .font(.headline.monospacedDigit())
                .foregroundStyle(entry.rank <= 3 ? Theme.warning : Theme.mutedInk)
                .frame(width: 36, alignment: .leading)
            Text(entry.name)
                .font(.body.weight(entry.isLocalPlayer ? .bold : .regular))
                .lineLimit(1)
            Spacer()
            Label("\(entry.score)", systemImage: "flame.fill")
                .font(.system(.headline, design: .rounded).weight(.heavy).monospacedDigit())
                .foregroundStyle(Theme.warning)
        }
        .listRowBackground(entry.isLocalPlayer ? Theme.accent.opacity(0.12) : nil)
    }

    private func message(_ title: String, detail: String, symbol: String, retry: Bool) -> some View {
        ContentUnavailableView {
            Label(title, systemImage: symbol)
        } description: {
            Text(detail)
        } actions: {
            if retry {
                Button("Try again") { Task { await load() } }
                    .buttonStyle(.bordered)
            }
        }
    }

    private func load() async {
        state = .loading
        guard GameCenter.shared.isAuthenticated else {
            GameCenter.shared.retrySignIn()
            state = .signedOut
            return
        }
        do {
            state = .loaded(try await GameCenter.shared.loadBoard(mode: mode.normalized, friendsOnly: scope == .friends))
        } catch {
            state = .failed(error.localizedDescription)
        }
    }
}
