import SwiftUI

/// Large game button that fires on touch-down (not release), so timing games feel precise.
/// `onRelease` lets a button be held (e.g. Duck).
struct PressButton: View {
    let title: String
    var systemImage: String?
    var tint: Color = Theme.accent
    var isEnabled = true
    let onPress: () -> Void
    var onRelease: (() -> Void)?

    @State private var isPressed = false

    var body: some View {
        HStack(spacing: 8) {
            if let systemImage { Image(systemName: systemImage) }
            Text(title)
        }
        .font(.title3.weight(.bold))
        .foregroundStyle(.white)
        .frame(maxWidth: .infinity, minHeight: 64)
        .background(
            RoundedRectangle(cornerRadius: Theme.cornerRadius)
                .fill(tint.opacity(isEnabled ? (isPressed ? 0.7 : 1) : 0.35))
        )
        .scaleEffect(isPressed ? 0.97 : 1)
        .contentShape(Rectangle())
        .gesture(
            DragGesture(minimumDistance: 0)
                .onChanged { _ in
                    guard isEnabled, !isPressed else { return }
                    isPressed = true
                    onPress()
                    Haptics.tap()
                }
                .onEnded { _ in
                    guard isPressed else { return }
                    isPressed = false
                    onRelease?()
                }
        )
        .accessibilityAddTraits(.isButton)
        .accessibilityLabel(title)
    }
}
