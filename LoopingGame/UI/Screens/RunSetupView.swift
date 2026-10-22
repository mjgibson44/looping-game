import SwiftUI

/// Picks the style, then the pack and difficulty (or, for Infinite, the game) before a run. Starts on
/// the last settings played.
struct RunSetupView: View {
    let onStart: (RunMode) -> Void

    @State private var mode = RunModeStore.last
    @State private var height: CGFloat = 480

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            setting("Style", selection: $mode.style.animation(.easeOut(duration: 0.2)))
            if mode.style == .infinite {
                gamePicker
            } else {
                setting("Pack", selection: $mode.pack)
                setting("Difficulty", selection: $mode.difficulty)
            }

            HStack {
                Text(mode.normalized.title)
                    .font(.system(.headline, design: .rounded).weight(.heavy))
                Spacer()
                Label("Best \(HighScoreStore.best(for: mode.normalized))", systemImage: "flame.fill")
                    .font(.system(.headline, design: .rounded).weight(.bold))
                    .foregroundStyle(Theme.warning)
            }
            .padding(.top, 4)

            Button {
                RunModeStore.last = mode
                onStart(mode.normalized)
            } label: {
                Label("Play", systemImage: "play.fill")
                    .font(.system(.title2, design: .rounded).weight(.heavy))
                    .foregroundStyle(.white)
                    .frame(maxWidth: .infinity, minHeight: 60)
                    .background(
                        RoundedRectangle(cornerRadius: Theme.cornerRadius, style: .continuous)
                            .fill(Theme.accent)
                    )
            }
            .buttonStyle(.plain)
        }
        .padding(.horizontal, 24)
        .padding(.top, 28)
        .padding(.bottom, 16)
        // The sheet is as tall as its content.
        .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { height = $0 }
        .presentationDetents([.height(height)])
        .presentationDragIndicator(.visible)
        .presentationBackground(Theme.background)
    }

    /// Infinite plays one game: a dropdown of the games that have an Infinite version.
    private var gamePicker: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Game")
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(Theme.mutedInk)
            Menu {
                Picker("Game", selection: $mode.infiniteGameSelection) {
                    ForEach(MiniGameID.infiniteGames) { id in
                        Label(MiniGameRegistry.descriptor(for: id).title, systemImage: id.symbol).tag(id)
                    }
                }
            } label: {
                HStack(spacing: 10) {
                    Image(systemName: mode.infiniteGame.symbol)
                        .font(.subheadline.weight(.bold))
                        .foregroundStyle(.white)
                        .frame(width: 30, height: 30)
                        .background(RoundedRectangle(cornerRadius: 8, style: .continuous).fill(Theme.accent))
                    Text(MiniGameRegistry.descriptor(for: mode.infiniteGame).title)
                        .font(.system(.headline, design: .rounded).weight(.bold))
                        .foregroundStyle(Theme.ink)
                    Spacer()
                    Image(systemName: "chevron.up.chevron.down")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(Theme.mutedInk)
                }
                .padding(.horizontal, 10)
                .frame(minHeight: 46)
                .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(Theme.surfaceStrong))
            }
            .accessibilityLabel("Game, \(MiniGameRegistry.descriptor(for: mode.infiniteGame).title)")
        }
        .transition(.opacity)
    }

    private func setting<Option: CaseIterable & Identifiable & Hashable>(
        _ title: String, selection: Binding<Option>
    ) -> some View where Option.AllCases: RandomAccessCollection, Option: Titled {
        VStack(alignment: .leading, spacing: 8) {
            Text(title)
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(Theme.mutedInk)
            Picker(title, selection: selection) {
                ForEach(Option.allCases) { option in
                    Text(option.title).tag(option)
                }
            }
            .pickerStyle(.segmented)
        }
    }
}

/// A setting option with a display name.
protocol Titled {
    var title: String { get }
}

extension GamePack: Titled {}
extension RunStyle: Titled {}
extension RunDifficulty: Titled {}
