import GameKit
import SwiftUI

/// A Game Center leaderboard drawn in the app: a mode's best streaks or today's scores in a daily
/// challenge, with the top scores and the player's own rank. A picker at the top switches boards.
struct LeaderboardView: View {
    @Environment(\.dismiss) private var dismiss
    @State private var leaderboard: GameCenter.Leaderboard
    @State private var scope = Scope.global
    @State private var state = LoadState.loading

    init(_ leaderboard: GameCenter.Leaderboard) {
        _leaderboard = State(initialValue: leaderboard)
    }

    init(mode: RunMode) {
        self.init(.run(mode))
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

    /// Reloads when either the board or the scope changes.
    private struct Board: Equatable {
        let leaderboard: GameCenter.Leaderboard
        let scope: Scope
    }

    private var isDaily: Bool {
        if case .daily = leaderboard { true } else { false }
    }

    var body: some View {
        NavigationStack {
            content
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .safeAreaInset(edge: .top, spacing: 0) { modePicker }
                .navigationTitle(isDaily ? "Today's scores" : "Best streaks")
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .confirmationAction) {
                        CloseButton { dismiss() }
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
        .task(id: Board(leaderboard: leaderboard, scope: scope)) { await load() }
    }

    /// A menu whose whole capsule opens it, not just the title in the middle.
    private var modePicker: some View {
        Menu {
            Picker("Board", selection: $leaderboard) {
                ForEach(GameCenter.Leaderboard.runs) {
                    Text($0.title).tag($0)
                }
            }
            Section("Today") {
                Picker("Daily", selection: $leaderboard) {
                    ForEach(GameCenter.Leaderboard.dailies) {
                        Label($0.title, systemImage: "calendar").tag($0)
                    }
                }
            }
        } label: {
            HStack(spacing: 6) {
                if isDaily { Image(systemName: "calendar") }
                Text(leaderboard.title)
                Image(systemName: "chevron.up.chevron.down")
                    .font(.footnote.weight(.semibold))
            }
            .frame(maxWidth: .infinity, minHeight: 36)
            .background(Capsule().fill(Theme.surfaceStrong))
            .contentShape(Capsule())
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 8)
        .background(.bar)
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
                message("No scores yet", detail: emptyDetail, symbol: "trophy", retry: false)
            } else {
                List {
                    if let me = board.localPlayer, !board.entries.contains(where: { $0.isLocalPlayer }) {
                        Section("You") { row(me) }
                    }
                    Section("\(board.totalPlayers) \(board.totalPlayers == 1 ? "player" : "players")") {
                        ForEach(board.entries) { row($0) }
                    }
                }
                .scrollContentBackground(.hidden)
                .background(Theme.background)
            }
        }
    }

    private var emptyDetail: String {
        switch leaderboard {
        case .run(let mode): "Finish a \(mode.title) run to post your streak."
        case .daily(let kind): "Play today's \(kind.title) challenge to post your score."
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
        .listRowBackground(entry.isLocalPlayer ? Theme.highlight.opacity(0.14) : Theme.surface)
    }

    private func message(_ title: String, detail: String, symbol: String, retry: Bool) -> some View {
        ContentUnavailableView {
            Label(title, systemImage: symbol)
        } description: {
            Text(detail)
        } actions: {
            if retry {
                Button("Try again") { Task { await load() } }
                    .buttonStyle(SecondaryButtonStyle())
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
            state = .loaded(try await GameCenter.shared.loadBoard(leaderboard, friendsOnly: scope == .friends))
        } catch {
            state = .failed(error.localizedDescription)
        }
    }
}
