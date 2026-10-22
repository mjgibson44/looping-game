import SwiftUI

/// The Play menu: one button per run mode, each with its best score. The last mode played is
/// filled in.
struct RunSetupView: View {
    let onStart: (RunMode) -> Void

    private let last = RunModeStore.last
    @State private var height: CGFloat = 480

    var body: some View {
        VStack(spacing: 12) {
            ForEach(RunMode.all) { mode in
                modeButton(mode)
            }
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

    private func modeButton(_ mode: RunMode) -> some View {
        let isLast = mode == last
        return Button {
            RunModeStore.last = mode
            onStart(mode)
        } label: {
            HStack(spacing: 12) {
                Image(systemName: mode.style.symbol)
                    .font(.title3.weight(.bold))
                    .frame(width: 28)
                Text(mode.title)
                    .font(.system(.title3, design: .rounded).weight(.heavy))
                Spacer()
                Label("\(HighScoreStore.best(for: mode))", systemImage: "flame.fill")
                    .font(.system(.headline, design: .rounded).weight(.bold).monospacedDigit())
                    .foregroundStyle(isLast ? .white : Theme.warning)
            }
            .foregroundStyle(isLast ? .white : Theme.ink)
            .padding(.horizontal, 18)
            .frame(maxWidth: .infinity, minHeight: 60)
            .background(
                RoundedRectangle(cornerRadius: Theme.cornerRadius, style: .continuous)
                    .fill(isLast ? Theme.accent : Theme.surface)
            )
        }
        .buttonStyle(.plain)
        .accessibilityLabel("\(mode.title), best \(HighScoreStore.best(for: mode))")
    }
}

/// A setting option with a display name.
protocol Titled {
    var title: String { get }
}

extension RunStyle: Titled {}
extension RunDifficulty: Titled {}
