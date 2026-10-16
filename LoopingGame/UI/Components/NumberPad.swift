import SwiftUI

enum PadSymbol: String, CaseIterable, Hashable {
    case diamond, square, circle, triangle

    var systemImage: String {
        switch self {
        case .diamond: "diamond.fill"
        case .square: "square.fill"
        case .circle: "circle.fill"
        case .triangle: "triangle.fill"
        }
    }
}

enum PadToken: Hashable {
    case digit(Int)
    case symbol(PadSymbol)
}

/// Renders one token (digit or shape) at a given size.
struct PadTokenView: View {
    let token: PadToken
    var size: CGFloat = 24

    var body: some View {
        switch token {
        case .digit(let value):
            Text("\(value)")
                .font(.system(size: size, weight: .bold, design: .rounded))
                .monospacedDigit()
        case .symbol(let symbol):
            Image(systemName: symbol.systemImage)
                .font(.system(size: size * 0.8, weight: .bold))
        }
    }
}

/// Phone-style keypad: digit grid on the left (plus an optional shape key left of 0),
/// and Delete / entry display / Confirm stacked on the right.
struct NumberPad: View {
    let entry: [PadToken]
    /// A shape key shown in the bottom-left slot, beside 0.
    var symbolKey: PadSymbol?
    var showsConfirm = true
    var confirmEnabled = true
    /// When false, the entry isn't shown on the pad (the game shows it elsewhere).
    var showsDisplay = true
    /// Number of display slots to show (e.g. 10 for a memory sequence). nil shows the entry inline.
    var slotCount: Int?
    let onKey: (PadToken) -> Void
    let onDelete: () -> Void
    var onConfirm: () -> Void = {}

    private let digitRows: [[Int?]] = [[1, 2, 3], [4, 5, 6], [7, 8, 9], [nil, 0, nil]]

    var body: some View {
        HStack(spacing: 10) {
            Grid(horizontalSpacing: 8, verticalSpacing: 8) {
                ForEach(0..<4, id: \.self) { row in
                    GridRow {
                        ForEach(0..<3, id: \.self) { col in
                            if let digit = digitRows[row][col] {
                                key(.digit(digit))
                            } else if row == 3, col == 0, let symbolKey {
                                key(.symbol(symbolKey))
                            } else {
                                Color.clear
                            }
                        }
                    }
                }
            }
            .frame(maxWidth: .infinity)

            VStack(spacing: 8) {
                Button(action: { Haptics.tap(); onDelete() }) {
                    Image(systemName: "delete.left")
                        .font(.title2.weight(.semibold))
                        .foregroundStyle(Theme.ink)
                        .frame(maxWidth: .infinity)
                        .frame(height: 56)
                }
                .buttonStyle(PadKeyStyle(role: .plain, isEnabled: !entry.isEmpty))
                .disabled(entry.isEmpty)

                if showsDisplay {
                    display
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                } else {
                    Spacer(minLength: 0)
                }

                if showsConfirm {
                    let canConfirm = confirmEnabled && !entry.isEmpty
                    Button(action: { Haptics.tap(); onConfirm() }) {
                        Image(systemName: "checkmark")
                            .font(.title2.weight(.bold))
                            .foregroundStyle(.white)
                            .shadow(color: .black.opacity(0.2), radius: 1, x: 0, y: 1)
                            .frame(maxWidth: .infinity)
                            .frame(height: 56)
                    }
                    .buttonStyle(PadKeyStyle(role: .confirm, isEnabled: canConfirm))
                    .disabled(!canConfirm)
                }
            }
            .frame(width: 104)
        }
        .frame(maxHeight: 300)
    }

    private func key(_ token: PadToken) -> some View {
        Button(action: { Haptics.tap(); onKey(token) }) {
            PadTokenView(token: token, size: 26)
                .foregroundStyle(Theme.ink)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .frame(minHeight: 52)
        }
        .buttonStyle(PadKeyStyle(role: .plain))
    }

    @ViewBuilder
    private var display: some View {
        if let slotCount {
            // Two columns of slots so a 10-token sequence fits the narrow column.
            LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], spacing: 4) {
                ForEach(0..<slotCount, id: \.self) { index in
                    Group {
                        if index < entry.count {
                            PadTokenView(token: entry[index], size: 16)
                        } else {
                            Text("·").foregroundStyle(Theme.mutedInk)
                        }
                    }
                    .frame(height: 18)
                }
            }
            .padding(8)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(PadDisplayWell())
        } else {
            HStack(spacing: 2) {
                ForEach(Array(entry.enumerated()), id: \.offset) { _, token in
                    PadTokenView(token: token, size: 34)
                }
            }
            .lineLimit(1)
            .minimumScaleFactor(0.4)
            .padding(8)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(PadDisplayWell())
        }
    }
}

// MARK: - Key look

private enum PadKeyRole {
    /// Digits, the shape key and Delete.
    case plain
    /// The green Confirm key.
    case confirm
}

/// A raised key: a face sitting a few points above its darker base, which sinks when pressed.
/// Only the drawing changes with the press; the key's frame (and so the pad's layout) never moves.
private struct PadKeyStyle: ButtonStyle {
    var role: PadKeyRole = .plain
    var isEnabled = true

    func makeBody(configuration: Configuration) -> some View {
        let pressed = configuration.isPressed && isEnabled
        let shape = RoundedRectangle(cornerRadius: Theme.cornerRadius, style: .continuous)
        // The label rides on the face: centred on it at rest, and down with it when pressed.
        let labelOffset: CGFloat = pressed ? PadKeyFace.sink - PadKeyFace.depth / 2 : -PadKeyFace.depth / 2
        return configuration.label
            .offset(y: labelOffset)
            .background(PadKeyFace(role: role, isPressed: pressed))
            .contentShape(shape)
            .opacity(isEnabled ? 1 : 0.45)
            .animation(.spring(response: 0.16, dampingFraction: 0.65), value: pressed)
    }
}

private struct PadKeyFace: View {
    let role: PadKeyRole
    let isPressed: Bool
    @Environment(\.colorScheme) private var colorScheme

    /// How far the face stands above its base.
    static let depth: CGFloat = 3
    /// How far the face drops when pressed.
    static let sink: CGFloat = 2

    private var isDark: Bool { colorScheme == .dark }

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: Theme.cornerRadius, style: .continuous)
        let shadowOpacity: Double = isDark ? 0.4 : 0.12
        ZStack(alignment: .top) {
            shape
                .fill(baseColor)
                .shadow(color: .black.opacity(shadowOpacity), radius: isPressed ? 1 : 3, x: 0, y: isPressed ? 1 : 2)
            shape
                .fill(LinearGradient(colors: faceColors, startPoint: .top, endPoint: .bottom))
                .overlay(shape.fill(Color.black.opacity(isPressed ? 0.06 : 0)))
                .overlay(
                    // A glossy highlight along the top edge.
                    shape.strokeBorder(
                        LinearGradient(colors: [highlightColor, highlightColor.opacity(0)], startPoint: .top, endPoint: .center),
                        lineWidth: 1
                    )
                )
                .padding(.bottom, Self.depth)
                .offset(y: isPressed ? Self.sink : 0)
        }
    }

    private var faceColors: [Color] {
        switch role {
        case .confirm:
            return [Theme.success, Theme.success.deepened()]
        case .plain:
            return isDark
                ? [Color(red: 0.25, green: 0.26, blue: 0.30), Color(red: 0.17, green: 0.18, blue: 0.21)]
                : [Color.white, Color(red: 0.93, green: 0.94, blue: 0.97)]
        }
    }

    private var baseColor: Color {
        switch role {
        case .confirm:
            return Theme.success.mix(with: .black, by: 0.45)
        case .plain:
            return isDark ? Color(red: 0.05, green: 0.05, blue: 0.07) : Color(red: 0.76, green: 0.78, blue: 0.84)
        }
    }

    private var highlightColor: Color {
        switch role {
        case .confirm: return Color.white.opacity(0.45)
        case .plain: return Color.white.opacity(isDark ? 0.14 : 0.9)
        }
    }
}

/// The recessed well behind the entry display: darker along the top edge, lighter along the bottom.
private struct PadDisplayWell: View {
    var body: some View {
        let shape = RoundedRectangle(cornerRadius: Theme.cornerRadius, style: .continuous)
        shape
            .fill(Theme.surfaceStrong.opacity(0.6))
            .overlay(
                shape.strokeBorder(
                    LinearGradient(colors: [Color.black.opacity(0.16), Color.white.opacity(0.25)], startPoint: .top, endPoint: .bottom),
                    lineWidth: 1.5
                )
            )
    }
}

#Preview {
    NumberPad(entry: [.digit(2), .digit(7)], onKey: { _ in }, onDelete: {})
        .padding()
}
