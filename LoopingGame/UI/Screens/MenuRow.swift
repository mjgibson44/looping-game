import SwiftUI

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
