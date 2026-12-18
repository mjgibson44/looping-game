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
/// and Delete / entry display / Confirm stacked on the right. With all three turned off the
/// digits take the full width.
struct NumberPad: View {
    let entry: [PadToken]
    /// A shape key shown in the bottom-left slot, beside 0.
    var symbolKey: PadSymbol?
    var showsConfirm = true
    var showsDelete = true
    var confirmEnabled = true
    /// When false, the entry isn't shown on the pad (the game shows it elsewhere).
    var showsDisplay = true
    /// Number of display slots to show (e.g. 10 for a memory sequence). nil shows the entry inline.
    var slotCount: Int?
    let onKey: (PadToken) -> Void
    let onDelete: () -> Void
    var onConfirm: () -> Void = {}

    private let digitRows: [[Int?]] = [[1, 2, 3], [4, 5, 6], [7, 8, 9], [nil, 0, nil]]

    private var showsSideColumn: Bool { showsDelete || showsDisplay || showsConfirm }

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

            if showsSideColumn { sideColumn }
        }
        .frame(maxHeight: 300)
    }

    private var sideColumn: some View {
        VStack(spacing: 8) {
            if showsDelete {
                Button(action: { Haptics.tap(); onDelete() }) {
                    Image(systemName: "delete.left")
                        .font(.title2.weight(.semibold))
                        .foregroundStyle(Theme.ink)
                        .frame(maxWidth: .infinity)
                        .frame(height: 56)
                }
                .buttonStyle(PadKeyStyle(role: .plain, isEnabled: !entry.isEmpty))
                .disabled(entry.isEmpty)
                .remoteTarget(isEnabled: !entry.isEmpty) { Haptics.tap(); onDelete() }
            }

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
                        .foregroundStyle(Theme.background)
                        .frame(maxWidth: .infinity)
                        .frame(height: 56)
                }
                .buttonStyle(PadKeyStyle(role: .confirm, isEnabled: canConfirm))
                .disabled(!canConfirm)
                .remoteTarget(isEnabled: canConfirm) { Haptics.tap(); onConfirm() }
            }
        }
        .frame(width: 104)
    }

    private func key(_ token: PadToken) -> some View {
        Button(action: { Haptics.tap(); onKey(token) }) {
            PadTokenView(token: token, size: 26)
                .foregroundStyle(Theme.ink)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .frame(minHeight: 52)
        }
        .buttonStyle(PadKeyStyle(role: .plain))
        .remoteTarget(isPreferred: token == .digit(5)) { Haptics.tap(); onKey(token) }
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

/// A flat key that darkens while pressed. Only the fill changes, so the pad's layout never moves.
private struct PadKeyStyle: ButtonStyle {
    var role: PadKeyRole = .plain
    var isEnabled = true

    func makeBody(configuration: Configuration) -> some View {
        let pressed = configuration.isPressed && isEnabled
        let shape = RoundedRectangle(cornerRadius: Theme.cornerRadius, style: .continuous)
        let fill: Color = switch role {
        case .plain: pressed ? Theme.surfaceStrong : Theme.surface
        case .confirm: Theme.accent.opacity(pressed ? 0.75 : 1)
        }
        return configuration.label
            .background(shape.fill(fill))
            .contentShape(shape)
            .opacity(isEnabled ? 1 : 0.45)
    }
}

/// The flat well behind the entry display.
private struct PadDisplayWell: View {
    var body: some View {
        RoundedRectangle(cornerRadius: Theme.cornerRadius, style: .continuous)
            .fill(Theme.surfaceStrong.opacity(0.6))
    }
}

#Preview {
    NumberPad(entry: [.digit(2), .digit(7)], onKey: { _ in }, onDelete: {})
        .padding()
}
