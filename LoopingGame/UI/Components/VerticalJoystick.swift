import SwiftUI

/// Arcade-style vertical stick. Drag up/down to set `value` in -1...1 (up is positive);
/// it springs back to 0 when released.
struct VerticalJoystick: View {
    @Binding var value: Double
    var height: CGFloat = 170
    var width: CGFloat = 64

    @State private var isDragging = false
    @Environment(\.remotePanel) private var remotePanel
    @State private var remoteID = UUID()
    @State private var midX: CGFloat = 0

    var body: some View {
        let _ = listOnRemotePanel()
        let travel = (height - width) / 2
        ZStack {
            Capsule().fill(Theme.surface)
            Capsule().stroke(Theme.surfaceStrong, lineWidth: 2)
            Image(systemName: "chevron.up").offset(y: -height / 2 + 16).foregroundStyle(Theme.mutedInk)
            Image(systemName: "chevron.down").offset(y: height / 2 - 16).foregroundStyle(Theme.mutedInk)
            Circle()
                .fill(Theme.accent)
                .frame(width: width - 8, height: width - 8)
                .offset(y: -value * travel)
        }
        .frame(width: width, height: height)
        .contentShape(Rectangle())
        #if os(iOS)
        .gesture(
            DragGesture(minimumDistance: 0)
                .onChanged { drag in
                    if !isDragging { isDragging = true; Haptics.tap() }
                    value = max(-1, min(1, -drag.translation.height / travel))
                }
                .onEnded { _ in
                    isDragging = false
                    withAnimation(.spring(duration: 0.2)) { value = 0 }
                }
        )
        #endif
        .onGeometryChange(for: CGFloat.self, of: { $0.frame(in: .global).midX }) { midX = $0 }
        .onDisappear { remotePanel?.remove(remoteID) }
        .hiddenOnTV(keepsWidth: false)
    }

    /// On the Apple TV, offers this stick to the player's remote (see `RemotePanel`).
    private func listOnRemotePanel() {
        guard let remotePanel else { return }
        let binding = $value
        remotePanel.setStick(remoteID, midX: midX) { binding.wrappedValue = $0 }
    }
}

/// The horizontal twin of `VerticalJoystick`: drag left/right to set `value` in -1...1 (right is
/// positive); it springs back to 0 when released.
struct HorizontalJoystick: View {
    @Binding var value: Double
    var width: CGFloat = 170
    var height: CGFloat = 64

    @State private var isDragging = false

    var body: some View {
        let travel = (width - height) / 2
        ZStack {
            Capsule().fill(Theme.surface)
            Capsule().stroke(Theme.surfaceStrong, lineWidth: 2)
            Image(systemName: "chevron.left").offset(x: -width / 2 + 16).foregroundStyle(Theme.mutedInk)
            Image(systemName: "chevron.right").offset(x: width / 2 - 16).foregroundStyle(Theme.mutedInk)
            Circle()
                .fill(Theme.accent)
                .frame(width: height - 8, height: height - 8)
                .offset(x: value * travel)
        }
        .frame(width: width, height: height)
        .contentShape(Rectangle())
        #if os(iOS)
        .gesture(
            DragGesture(minimumDistance: 0)
                .onChanged { drag in
                    if !isDragging { isDragging = true; Haptics.tap() }
                    value = max(-1, min(1, drag.translation.width / travel))
                }
                .onEnded { _ in
                    isDragging = false
                    withAnimation(.spring(duration: 0.2)) { value = 0 }
                }
        )
        #endif
    }
}
