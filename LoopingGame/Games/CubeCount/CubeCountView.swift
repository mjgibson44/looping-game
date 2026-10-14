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
                NumberPad(
                    entry: model.entry,
                    showsConfirm: true,
                    onKey: { model.press($0) },
                    onDelete: { model.delete() },
                    onConfirm: { model.confirm() }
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

/// Draws the cube pile with the painter's algorithm: floor plate, then exposed faces back to front.
struct CubeCountCanvas: View {
    let puzzle: CubeCountPuzzle
    private let faces: [CubeIso.FaceRef]
    private let bounds: CGRect

    init(puzzle: CubeCountPuzzle) {
        self.puzzle = puzzle
        faces = CubeIso.exposedFaces(puzzle)
        bounds = CubeIso.bounds(puzzle, faces: faces)
    }

    private static let topColor = Color(red: 0.66, green: 0.80, blue: 1.0)
    private static let leftColor = Color(red: 0.33, green: 0.56, blue: 0.94)
    private static let rightColor = Color(red: 0.19, green: 0.36, blue: 0.72)
    private static let edgeColor = Color(red: 0.06, green: 0.12, blue: 0.28)

    var body: some View {
        Canvas { context, size in
            guard bounds.width > 0, bounds.height > 0 else { return }
            let scale = min(size.width / bounds.width, size.height / bounds.height) * 0.94
            let offset = CGPoint(
                x: (size.width - bounds.width * scale) / 2 - bounds.minX * scale,
                y: (size.height - bounds.height * scale) / 2 - bounds.minY * scale
            )
            func path(_ points: [CGPoint]) -> Path {
                var path = Path()
                path.addLines(points.map { CGPoint(x: $0.x * scale + offset.x, y: $0.y * scale + offset.y) })
                path.closeSubpath()
                return path
            }

            // Floor plate with a subtle cell grid.
            context.fill(path(CubeIso.floorPolygon(size: puzzle.size)), with: .color(Theme.surface))
            var grid = Path()
            let n = Double(puzzle.size)
            for i in 0...puzzle.size {
                let t = Double(i)
                for (a, b) in [(CubeIso.project(t, 0, 0), CubeIso.project(t, n, 0)), (CubeIso.project(0, t, 0), CubeIso.project(n, t, 0))] {
                    grid.move(to: CGPoint(x: a.x * scale + offset.x, y: a.y * scale + offset.y))
                    grid.addLine(to: CGPoint(x: b.x * scale + offset.x, y: b.y * scale + offset.y))
                }
            }
            context.stroke(grid, with: .color(Theme.mutedInk.opacity(0.35)), lineWidth: 0.75)

            let edgeWidth = max(0.75, scale * 0.035)
            for face in faces {
                let facePath = path(CubeIso.polygon(face))
                let color: Color = switch face.face {
                case .top: Self.topColor
                case .left: Self.leftColor
                case .right: Self.rightColor
                }
                context.fill(facePath, with: .color(color))
                context.stroke(facePath, with: .color(Self.edgeColor), style: StrokeStyle(lineWidth: edgeWidth, lineJoin: .round))
            }
        }
        .accessibilityLabel("A pile of cubes")
    }
}
