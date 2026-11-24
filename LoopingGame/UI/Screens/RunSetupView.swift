import SwiftUI

/// The Play menu: one button per run mode, each with its best score.
struct RunSetupView: View {
    let onStart: (RunMode) -> Void

    @State private var height: CGFloat = 480

    var body: some View {
        VStack(spacing: 12) {
            ForEach(RunMode.all) { mode in
                MenuRow(symbol: mode.style.symbol, title: mode.title) {
                    RunModeStore.last = mode
                    onStart(mode)
                } trailing: {
                    Label("\(HighScoreStore.best(for: mode))", systemImage: "flame.fill")
                        .font(.system(.headline, design: .rounded).weight(.bold).monospacedDigit())
                        .foregroundStyle(Theme.highlight)
                }
                .accessibilityLabel("\(mode.title), best \(HighScoreStore.best(for: mode))")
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
}

/// One choice in the Play and Duel menus: a symbol, a title and an optional detail on the right.
struct MenuRow<Trailing: View>: View {
    let symbol: String
    let title: String
    let action: () -> Void
    @ViewBuilder var trailing: Trailing

    var body: some View {
        Button(action: action) {
            HStack(spacing: 12) {
                Image(systemName: symbol)
                    .font(.title3.weight(.bold))
                    .frame(width: 28)
                Text(title)
                    .font(.system(.title3, design: .rounded).weight(.heavy))
                Spacer()
                trailing
            }
            .foregroundStyle(Theme.ink)
            .padding(.horizontal, 18)
            .frame(maxWidth: .infinity, minHeight: 60)
            .background(
                RoundedRectangle(cornerRadius: Theme.cornerRadius, style: .continuous)
                    .fill(Theme.surface)
            )
        }
        .buttonStyle(.plain)
    }
}

extension MenuRow where Trailing == EmptyView {
    init(symbol: String, title: String, action: @escaping () -> Void) {
        self.init(symbol: symbol, title: title, action: action) { EmptyView() }
    }
}
