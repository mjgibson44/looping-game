import SwiftUI
import UIKit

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
        .font(.system(.title3, design: .rounded).weight(.heavy))
        .foregroundStyle(.white)
        .shadow(color: .black.opacity(0.2), radius: 1, y: 1)
        .frame(maxWidth: .infinity, minHeight: 64)
        .background(
            RoundedRectangle(cornerRadius: Theme.cornerRadius, style: .continuous)
                .fill(tint.deepGradient)
                .overlay(
                    // A glossy highlight along the top edge.
                    RoundedRectangle(cornerRadius: Theme.cornerRadius, style: .continuous)
                        .strokeBorder(
                            LinearGradient(colors: [.white.opacity(0.5), .clear], startPoint: .top, endPoint: .center),
                            lineWidth: 1.5
                        )
                )
                .shadow(color: tint.opacity(isEnabled && !isPressed ? 0.35 : 0), radius: 8, y: 4)
                .opacity(isEnabled ? (isPressed ? 0.8 : 1) : 0.35)
        )
        .scaleEffect(isPressed ? 0.96 : 1)
        .animation(.spring(response: 0.18, dampingFraction: 0.6), value: isPressed)
        // Raw UIKit touches: SwiftUI's drag gesture can hold a touch until the finger moves or lifts.
        .overlay(
            TouchDownSurface(
                onDown: {
                    guard isEnabled, !isPressed else { return }
                    isPressed = true
                    onPress()
                    Haptics.tap()
                },
                onUp: {
                    guard isPressed else { return }
                    isPressed = false
                    onRelease?()
                }
            )
        )
        .accessibilityElement(children: .ignore)
        .accessibilityAddTraits(.isButton)
        .accessibilityLabel(title)
        .accessibilityAction {
            guard isEnabled else { return }
            onPress()
            onRelease?()
        }
    }
}

/// A transparent view that reports the first finger down and the last finger up, immediately.
private struct TouchDownSurface: UIViewRepresentable {
    let onDown: () -> Void
    let onUp: () -> Void

    func makeUIView(context: Context) -> TouchView {
        let view = TouchView()
        view.backgroundColor = .clear
        view.isMultipleTouchEnabled = false
        return view
    }

    func updateUIView(_ view: TouchView, context: Context) {
        view.onDown = onDown
        view.onUp = onUp
    }

    final class TouchView: UIView {
        var onDown: () -> Void = {}
        var onUp: () -> Void = {}

        override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent?) {
            onDown()
        }

        override func touchesEnded(_ touches: Set<UITouch>, with event: UIEvent?) {
            onUp()
        }

        override func touchesCancelled(_ touches: Set<UITouch>, with event: UIEvent?) {
            onUp()
        }
    }
}
