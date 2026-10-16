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
                        .frame(maxWidth: .infinity)
                        .frame(height: 56)
                        .background(RoundedRectangle(cornerRadius: Theme.cornerRadius).fill(Theme.surface))
                }
                .buttonStyle(.plain)
                .disabled(entry.isEmpty)

                if showsDisplay {
                    display
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                } else {
                    Spacer(minLength: 0)
                }

                if showsConfirm {
                    Button(action: { Haptics.tap(); onConfirm() }) {
                        Image(systemName: "checkmark")
                            .font(.title2.weight(.bold))
                            .foregroundStyle(.white)
                            .frame(maxWidth: .infinity)
                            .frame(height: 56)
                            .background(
                                RoundedRectangle(cornerRadius: Theme.cornerRadius)
                                    .fill(Theme.success.opacity(confirmEnabled && !entry.isEmpty ? 1 : 0.35))
                            )
                    }
                    .buttonStyle(.plain)
                    .disabled(!confirmEnabled || entry.isEmpty)
                }
            }
            .frame(width: 104)
        }
        .frame(maxHeight: 300)
    }

    private func key(_ token: PadToken) -> some View {
        Button(action: { Haptics.tap(); onKey(token) }) {
            PadTokenView(token: token, size: 26)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .frame(minHeight: 52)
                .background(RoundedRectangle(cornerRadius: Theme.cornerRadius).fill(Theme.surface))
        }
        .buttonStyle(.plain)
    }

    @ViewBuilder
    private var display: some View {
        let shape = RoundedRectangle(cornerRadius: Theme.cornerRadius)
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
            .overlay(shape.stroke(Theme.surfaceStrong, lineWidth: 2))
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
            .overlay(shape.stroke(Theme.surfaceStrong, lineWidth: 2))
        }
    }
}

#Preview {
    NumberPad(entry: [.digit(2), .digit(7)], onKey: { _ in }, onDelete: {})
        .padding()
}
