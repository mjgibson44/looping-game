import SwiftUI
import UIKit

struct PicturePuzzleView: View {
    let ctx: MiniGameContext
    @State private var model: PicturePuzzleModel
    @State private var reported = false

    init(ctx: MiniGameContext) {
        self.ctx = ctx
        var rng = ctx.makeRNG()
        _model = State(initialValue: PicturePuzzleModel(board: PicturePuzzleGenerator.make(difficulty: ctx.difficulty, rng: &rng)))
    }

    private var board: PicturePuzzleBoard { model.board }
    private var won: Bool { model.outcome == .won }

    var body: some View {
        MiniGameScaffold(headline: "Fix the picture") {
            VStack(spacing: 0) {
                Spacer(minLength: 0)
                VStack(spacing: 12) {
                    topRow
                    GeometryReader { proxy in
                        grid(side: proxy.size.width)
                    }
                    .aspectRatio(1, contentMode: .fit)
                }
                .miniGamePlayArea()
                Spacer(minLength: 0)
            }
        }
        .onChange(of: model.outcome) { _, outcome in report(outcome) }
    }

    // MARK: - Reference and bonus

    /// The finished picture (lower tiers only) and the bonus for solving in the fewest swaps.
    private var topRow: some View {
        HStack(alignment: .bottom) {
            if board.showsReference {
                PictureCanvas(scene: board.scene, mirrored: board.mirrored, source: CGRect(x: 0, y: 0, width: 1, height: 1))
                    .frame(width: 76, height: 76)
                    .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
                    .accessibilityLabel("The finished picture")
            }
            Spacer(minLength: 0)
            bonusBadge
        }
    }

    /// "+2s" with one pip per swap of the best solution. Each swap uses a pip; a wasted swap greys it out.
    private var bonusBadge: some View {
        let available = model.bonusAvailable
        let tint = available ? Theme.warning : Theme.mutedInk
        return HStack(spacing: 6) {
            ForEach(0..<board.minSwaps, id: \.self) { index in
                Circle()
                    .fill(index < model.swaps ? Theme.surfaceStrong : tint)
                    .frame(width: 9, height: 9)
            }
            Text("+\(Int(PicturePuzzleModel.bonusSeconds))s")
                .font(.system(.subheadline, design: .rounded).weight(.heavy))
                .foregroundStyle(tint)
        }
        .opacity(available ? 1 : 0.4)
        .animation(.easeOut(duration: 0.2), value: available)
        .accessibilityElement()
        .accessibilityLabel(available ? "Bonus for solving in \(board.minSwaps) swaps" : "Bonus missed")
    }

    // MARK: - Grid

    private func grid(side: CGFloat) -> some View {
        let gap: CGFloat = won ? 0 : 3
        let tileWidth = side / CGFloat(board.columns)
        let tileHeight = side / CGFloat(board.rows)
        return ZStack(alignment: .topLeading) {
            RoundedRectangle(cornerRadius: Theme.cornerRadius, style: .continuous)
                .fill(Theme.surface)
            ForEach(0..<board.tileCount, id: \.self) { piece in
                let position = model.position(of: piece)
                let isSelected = model.selected == position
                PictureCanvas(scene: board.scene, mirrored: board.mirrored,
                              source: PictureTiles.rect(piece, columns: board.columns, rows: board.rows))
                    .frame(width: tileWidth - gap, height: tileHeight - gap)
                    .clipShape(RoundedRectangle(cornerRadius: won ? 0 : 5, style: .continuous))
                    .overlay {
                        if isSelected {
                            RoundedRectangle(cornerRadius: 5, style: .continuous)
                                .strokeBorder(Theme.accent, lineWidth: 4)
                        }
                    }
                    .scaleEffect(isSelected ? 0.92 : 1)
                    .zIndex(isSelected ? 1 : 0)
                    .position(x: (CGFloat(position % board.columns) + 0.5) * tileWidth,
                              y: (CGFloat(position / board.columns) + 0.5) * tileHeight)
                    .accessibilityElement()
                    .accessibilityLabel("Tile \(position + 1)")
                    .accessibilityAddTraits(isSelected ? [.isButton, .isSelected] : .isButton)
                    .accessibilityAction { handleTap(position) }
            }
        }
        .frame(width: side, height: side)
        .clipShape(RoundedRectangle(cornerRadius: Theme.cornerRadius, style: .continuous))
        .overlay {
            if won {
                RoundedRectangle(cornerRadius: Theme.cornerRadius, style: .continuous)
                    .strokeBorder(Theme.success, lineWidth: 4)
            }
        }
        .overlay(
            // Raw UIKit touches, so a tile reacts the moment a finger lands.
            PicturePuzzleTouchSurface { point in
                let column = Int(point.x / tileWidth), row = Int(point.y / tileHeight)
                guard (0..<board.columns).contains(column), (0..<board.rows).contains(row) else { return }
                handleTap(row * board.columns + column)
            }
            .allowsHitTesting(model.outcome == .playing)
            .accessibilityHidden(true)
        )
        .animation(.easeOut(duration: 0.25), value: won)
    }

    private func handleTap(_ position: Int) {
        var next = model
        let result = next.tap(position)
        switch result {
        case .selected, .deselected:
            model = next
            Haptics.tap()
        case .swapped:
            withAnimation(.easeOut(duration: 0.18)) { model = next }
            Sound.play(.pop)
        case .ignored:
            break
        }
    }

    private func report(_ outcome: PicturePuzzleModel.Outcome) {
        guard outcome == .won, !reported else { return }
        reported = true
        if model.earnedBonus { ctx.bonus(PicturePuzzleModel.bonusSeconds) }
        Task {
            // Long enough to see the finished picture.
            try? await Task.sleep(for: .milliseconds(600))
            ctx.finish(.success)
        }
    }
}

// MARK: - Picture

/// Draws the part of a picture inside `source` (0...1 picture coordinates) to fill the view.
struct PictureCanvas: View {
    let scene: PictureScene
    let mirrored: Bool
    let source: CGRect

    var body: some View {
        Canvas { context, size in
            let scaleX = size.width / source.width
            let scaleY = size.height / source.height
            context.translateBy(x: -source.minX * scaleX, y: -source.minY * scaleY)
            context.scaleBy(x: scaleX, y: scaleY)
            if mirrored {
                context.translateBy(x: 1, y: 0)
                context.scaleBy(x: -1, y: 1)
            }
            for layer in scene.layers {
                let color = layer.color.fill
                switch layer.shape {
                case let .line(from, to, width):
                    var path = Path()
                    path.move(to: from)
                    path.addLine(to: to)
                    context.stroke(path, with: .color(color), style: StrokeStyle(lineWidth: width, lineCap: .round))
                default:
                    context.fill(layer.shape.path, with: .color(color))
                }
            }
        }
    }
}

private extension PictureShape {
    /// The shape in 0...1 picture coordinates (lines are stroked instead).
    var path: Path {
        switch self {
        case let .rect(x, y, width, height, corner):
            Path(roundedRect: CGRect(x: x, y: y, width: width, height: height), cornerRadius: corner)
        case let .circle(x, y, radius):
            Path(ellipseIn: CGRect(x: x - radius, y: y - radius, width: radius * 2, height: radius * 2))
        case let .ellipse(x, y, rx, ry):
            Path(ellipseIn: CGRect(x: x - rx, y: y - ry, width: rx * 2, height: ry * 2))
        case let .polygon(points):
            Path { path in path.addLines(points); path.closeSubpath() }
        case let .line(from, to, _):
            Path { path in path.move(to: from); path.addLine(to: to) }
        }
    }
}

extension PictureColor {
    /// A flat fill for each picture colour, a little deeper in dark mode so the picture doesn't glare.
    var fill: Color {
        let (light, dark): (UInt32, UInt32) = switch self {
        case .sky: (0xBFE3F5, 0x2E5670)
        case .nightSky: (0x2B3A67, 0x1E2A4F)
        case .snow: (0xE1E8F0, 0xB4BFCB)
        case .grass: (0x7CC36B, 0x4F9443)
        case .leaf: (0x3E9B4F, 0x2F7D3E)
        case .sun: (0xF7C948, 0xE3B43C)
        case .water: (0x4A9BD9, 0x3A82BD)
        case .wall: (0xF2E6D0, 0xD2C4AA)
        case .roof: (0xD9534F, 0xC24A46)
        case .wood: (0x8B5A2B, 0x8A5A2C)
        case .dark: (0x3A3A48, 0x26262F)
        case .white: (0xFFFFFF, 0xE8EAED)
        case .skin: (0xF5C9A0, 0xDDB089)
        case .red: (0xE4572E, 0xD04F2A)
        case .metal: (0xD8DDE3, 0xAEB6BF)
        case .flame: (0xF49D37, 0xDE8B2E)
        case .fur: (0xF0A050, 0xDA8E43)
        }
        return Color(uiColor: UIColor { traits in
            UIColor(hex: traits.userInterfaceStyle == .dark ? dark : light)
        })
    }
}

private extension UIColor {
    convenience init(hex: UInt32) {
        self.init(red: CGFloat((hex >> 16) & 0xFF) / 255, green: CGFloat((hex >> 8) & 0xFF) / 255,
                  blue: CGFloat(hex & 0xFF) / 255, alpha: 1)
    }
}

/// A transparent view that reports where each finger lands, immediately.
private struct PicturePuzzleTouchSurface: UIViewRepresentable {
    let onDown: (CGPoint) -> Void

    func makeUIView(context: Context) -> TouchView {
        let view = TouchView()
        view.backgroundColor = .clear
        return view
    }

    func updateUIView(_ view: TouchView, context: Context) {
        view.onDown = onDown
    }

    final class TouchView: UIView {
        var onDown: (CGPoint) -> Void = { _ in }

        override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent?) {
            for touch in touches {
                onDown(touch.location(in: self))
            }
        }
    }
}
