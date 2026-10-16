import SwiftUI

struct CubeCountView: View {
    let ctx: MiniGameContext
    @State private var model: CubeCountModel

    init(ctx: MiniGameContext) {
        self.ctx = ctx
        var rng = ctx.makeRNG()
        _model = State(initialValue: CubeCountModel(puzzle: CubeCountGenerator.generate(difficulty: ctx.difficulty, rng: &rng)))
    }

    var body: some View {
        MiniGameScaffold(headline: "Count the cubes") {
            VStack(spacing: 16) {
                CubeCountCanvas(puzzle: model.puzzle)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                HStack(spacing: 2) {
                    ForEach(Array(model.entry.enumerated()), id: \.offset) { _, token in
                        PadTokenView(token: token, size: 34)
                    }
                }
                .foregroundStyle(model.outcome == .lost ? Theme.failure : Theme.ink)
                .frame(height: 40)
                NumberPad(
                    entry: model.entry,
                    showsConfirm: false,
                    showsDelete: false,
                    showsDisplay: false,
                    onKey: { model.press($0) },
                    onDelete: {}
                )
                .frame(maxHeight: 250)
                .allowsHitTesting(model.outcome == .playing)
            }
        }
        .onChange(of: model.outcome) { _, outcome in
            switch outcome {
            case .won: ctx.finish(.success)
            case .lost: ctx.finish(.failure)
            case .playing: break
            }
        }
    }
}

/// Draws the cube pile with the painter's algorithm: a floor tile, then exposed faces back to front.
struct CubeCountCanvas: View {
    let puzzle: CubeCountPuzzle
    private let faces: [CubeIso.FaceRef]
    private let bounds: CGRect

    /// Thickness of the floor tile, in cube edges.
    private static let slab = 0.22

    init(puzzle: CubeCountPuzzle) {
        self.puzzle = puzzle
        let exposed = CubeIso.exposedFaces(puzzle)
        faces = exposed
        // The faces and floor, plus the tile's thickness below the front corner.
        let base = CubeIso.bounds(puzzle, faces: exposed)
        let n = Double(puzzle.size)
        let lowest = CubeIso.project(n, n, -Self.slab).y
        bounds = CGRect(x: base.minX, y: base.minY, width: base.width, height: max(base.maxY, lowest) - base.minY)
    }

    var body: some View {
        Canvas { context, size in draw(in: &context, size: size) }
            .accessibilityLabel("A pile of cubes")
    }

    private func draw(in context: inout GraphicsContext, size: CGSize) {
        guard bounds.width > 0, bounds.height > 0 else { return }
        let scale = min(size.width / bounds.width, size.height / bounds.height) * 0.94
        let offset = CGPoint(
            x: (size.width - bounds.width * scale) / 2 - bounds.minX * scale,
            y: (size.height - bounds.height * scale) / 2 - bounds.minY * scale
        )
        func screen(_ p: CGPoint) -> CGPoint {
            CGPoint(x: p.x * scale + offset.x, y: p.y * scale + offset.y)
        }
        func project(_ x: Double, _ y: Double, _ z: Double) -> CGPoint {
            screen(CubeIso.project(x, y, z))
        }
        func polygon(_ points: [CGPoint]) -> Path {
            var path = Path()
            path.addLines(points)
            path.closeSubpath()
            return path
        }

        // Floor: a flat tile with a faint cell grid.
        let n = Double(puzzle.size)
        context.fill(polygon([project(0, 0, 0), project(n, 0, 0), project(n, n, 0), project(0, n, 0)]),
                     with: .color(Theme.surfaceStrong))
        var grid = Path()
        for i in 0...puzzle.size {
            let t = Double(i)
            grid.move(to: project(t, 0, 0))
            grid.addLine(to: project(t, n, 0))
            grid.move(to: project(0, t, 0))
            grid.addLine(to: project(n, t, 0))
        }
        context.stroke(grid, with: .color(Theme.mutedInk.opacity(0.25)), lineWidth: 0.75)

        // Cubes: three flat tints of the accent, one per face direction, with background-coloured edges.
        let edgeStyle = StrokeStyle(lineWidth: max(1, scale * 0.04), lineJoin: .round)
        for face in faces {
            let facePath = polygon(CubeIso.polygon(face).map { screen($0) })
            let strength = switch face.face {
            case .top: 0.35
            case .left: 0.7
            case .right: 1.0
            }
            context.fill(facePath, with: .color(Theme.background))
            context.fill(facePath, with: .color(Theme.accent.opacity(strength)))
            context.stroke(facePath, with: .color(Theme.background), style: edgeStyle)
        }
    }
}
