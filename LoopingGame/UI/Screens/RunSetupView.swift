import SwiftUI

/// Picks the pack, style and difficulty before a run. Starts on the last settings played.
struct RunSetupView: View {
    let onStart: (RunMode) -> Void

    @State private var mode = RunModeStore.last
    @State private var height: CGFloat = 480

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            setting("Pack", selection: $mode.pack)
            setting("Style", selection: $mode.style)
            setting("Difficulty", selection: $mode.difficulty)

            HStack {
                Text(mode.title)
                    .font(.system(.headline, design: .rounded).weight(.heavy))
                Spacer()
                Label("Best \(HighScoreStore.best(for: mode))", systemImage: "flame.fill")
                    .font(.system(.headline, design: .rounded).weight(.bold))
                    .foregroundStyle(Theme.warning)
            }
            .padding(.top, 4)

            Button {
                RunModeStore.last = mode
                onStart(mode)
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
