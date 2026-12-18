import SwiftUI
import UIKit

/// Large game button that fires on touch-down (not release), so timing games feel precise.
/// `onRelease` lets a button be held (e.g. Duck). A game with a single button sets `fillsHeight`
/// and gives its board a higher layout priority, so the button grows into any spare height.
struct PressButton: View {
    let title: String
    var systemImage: String?
    var tint: Color = Theme.accent
    var isEnabled = true
    var fillsHeight = false
    /// Shows only the symbol, larger. The title is still read out by VoiceOver.
    var iconOnly = false
    let onPress: () -> Void
    var onRelease: (() -> Void)?

    @State private var isPressed = false
    @Environment(\.remotePanel) private var remotePanel
    @State private var remoteID = UUID()
    @State private var midX: CGFloat = 0

    #if os(tvOS)
    /// On the TV the buttons aren't drawn (`hiddenOnTV`), so they take no room.
    static let minHeight: CGFloat = 0
    static let controlRowHeight: CGFloat = 0
    #else
    static let minHeight: CGFloat = 64
    /// A row of buttons the whole game is played on (Road Crossing, Ledges). They pass `fillsHeight`
    /// and the row is framed to this height.
    static let controlRowHeight: CGFloat = 88
    #endif

    var body: some View {
        let _ = listOnRemotePanel()
        HStack(spacing: 8) {
            if let systemImage { Image(systemName: systemImage) }
            if !iconOnly { Text(title) }
        }
        .font(.system(iconOnly ? .title : .title3, design: .rounded).weight(.heavy))
        .foregroundStyle(Theme.background)
        .frame(maxWidth: .infinity, minHeight: Self.minHeight, maxHeight: fillsHeight ? .infinity : nil)
        .background(
            RoundedRectangle(cornerRadius: Theme.cornerRadius, style: .continuous)
                .fill(tint)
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
        .onGeometryChange(for: CGFloat.self, of: { $0.frame(in: .global).midX }) { midX = $0 }
        .onDisappear { remotePanel?.remove(remoteID) }
        .hiddenOnTV()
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

extension PressButton {
    /// On the Apple TV, offers this button to the player's remote (see `RemotePanel`).
    private func listOnRemotePanel() {
        guard let remotePanel else { return }
        let isEnabled = isEnabled
        let onPress = onPress
        let onRelease = onRelease
        let pressed = $isPressed
        remotePanel.setButton(remoteID, RemotePanel.ButtonEntry(
            face: RemoteButtonFace(title: title, systemImage: systemImage, isEnabled: isEnabled),
            midX: midX,
            press: {
                guard isEnabled, !pressed.wrappedValue else { return }
                pressed.wrappedValue = true
                onPress()
                Haptics.tap()
            },
            release: {
                guard pressed.wrappedValue else { return }
                pressed.wrappedValue = false
                onRelease?()
            }
        ))
    }
}

/// A transparent view that reports the first finger down and the last finger up, immediately.
private struct TouchDownSurface: UIViewRepresentable {
    let onDown: () -> Void
    let onUp: () -> Void

    func makeUIView(context: Context) -> TouchView {
        let view = TouchView()
        view.backgroundColor = .clear
        #if os(iOS)
        view.isMultipleTouchEnabled = false
        #endif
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
