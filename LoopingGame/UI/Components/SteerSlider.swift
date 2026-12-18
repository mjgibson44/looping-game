import SwiftUI

/// A horizontal slider that steers something left and right. The thumb follows the finger and stays
/// where it's left. `value` is 0 (left) ... 1 (right).
struct SteerSlider: View {
    /// 0...1.
    let value: Double
    /// SF Symbol drawn on the thumb.
    var symbol: String = "arrow.left.and.right"
    /// The thumb's diameter: the same in every game that steers with a slider.
    static let thumbSize: CGFloat = 68
    private let thumb = SteerSlider.thumbSize
    let onSteer: (Double) -> Void

    /// Thumb centre minus the touch's start x, so grabbing the thumb off-centre doesn't jump it.
    @State private var grabOffset: CGFloat?
    @Environment(\.remotePanel) private var remotePanel
    @State private var remoteID = UUID()

    var body: some View {
        let _ = remotePanel?.setSteer(remoteID, RemotePanel.SteerEntry(value: value, set: onSteer))
        GeometryReader { proxy in
            let usable = max(proxy.size.width - thumb, 1)
            let thumbX = thumb / 2 + CGFloat(min(max(value, 0), 1)) * usable
            ZStack {
                Capsule()
                    .fill(Theme.surfaceStrong)
                    .frame(height: 12)
                    .padding(.horizontal, thumb / 2 - 6)

                HStack {
                    Image(systemName: "chevron.left")
                    Spacer()
                    Image(systemName: "chevron.right")
                }
                .font(.caption.weight(.bold))
                .foregroundStyle(Theme.mutedInk.opacity(0.6))
                .padding(.horizontal, 4)

                Circle()
                    .fill(Theme.accent)
                    .overlay(
                        Image(systemName: symbol)
                            .font(.system(size: thumb * 0.42, weight: .bold))
                            .foregroundStyle(Theme.background)
                    )
                    .frame(width: thumb, height: thumb)
                    .position(x: thumbX, y: proxy.size.height / 2)
            }
            .frame(width: proxy.size.width, height: proxy.size.height)
            .contentShape(Rectangle())
            #if os(iOS)
            .gesture(
                DragGesture(minimumDistance: 0)
                    .onChanged { drag in
                        if grabOffset == nil {
                            let offset = thumbX - drag.startLocation.x
                            grabOffset = abs(offset) <= thumb / 2 + 8 ? offset : 0
                        }
                        let x = drag.location.x + (grabOffset ?? 0)
                        onSteer(Double(min(max((x - thumb / 2) / usable, 0), 1)))
                    }
                    .onEnded { _ in grabOffset = nil }
            )
            #endif
        }
        .frame(height: thumb + 8)
        .onDisappear { remotePanel?.remove(remoteID) }
        .hiddenOnTV()
    }
}
