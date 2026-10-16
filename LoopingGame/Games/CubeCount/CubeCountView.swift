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

/// Draws the cube pile with the painter's algorithm: a floor tile, then exposed faces back to front.
struct CubeCountCanvas: View {
    let puzzle: CubeCountPuzzle
    private let faces: [CubeIso.FaceRef]
    private let bounds: CGRect
    @Environment(\.colorScheme) private var colorScheme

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

    private static let topColor = Color(red: 0.66, green: 0.80, blue: 1.0)
    private static let leftColor = Color(red: 0.33, green: 0.56, blue: 0.94)
    private static let rightColor = Color(red: 0.19, green: 0.36, blue: 0.72)
    private static let edgeColor = Color(red: 0.06, green: 0.12, blue: 0.28)

    var body: some View {
        Canvas { context, size in draw(in: &context, size: size) }
            .accessibilityLabel("A pile of cubes")
    }

    private func draw(in context: inout GraphicsContext, size: CGSize) {
        guard bounds.width > 0, bounds.height > 0 else { return }
        let palette = CubeCountPalette(scheme: colorScheme)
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
        func mid(_ a: CGPoint, _ b: CGPoint) -> CGPoint {
            CGPoint(x: (a.x + b.x) / 2, y: (a.y + b.y) / 2)
        }

        let n = Double(puzzle.size)
        let slab = Self.slab
        let back = project(0, 0, 0)
        let right = project(n, 0, 0)
        let front = project(n, n, 0)
        let left = project(0, n, 0)
        let rightLow = project(n, 0, -slab)
        let frontLow = project(n, n, -slab)
        let leftLow = project(0, n, -slab)

        // Soft shadow under the floor tile.
        let span = right.x - left.x
        let shadowCenter = CGPoint(x: (left.x + right.x) / 2, y: (back.y + frontLow.y) / 2 + span * 0.05)
        softEllipse(&context, center: shadowCenter, width: span * 1.12, height: (frontLow.y - back.y) * 1.15,
                    color: palette.dropShadow)

        // The tile's two visible sides, then its top.
        let leftSide = polygon([left, front, frontLow, leftLow])
        let rightSide = polygon([front, right, rightLow, frontLow])
        context.fill(leftSide, with: .color(palette.slabLeft))
        context.fill(rightSide, with: .color(palette.slabRight))
        let plate = polygon([back, right, front, left])
        context.fill(plate, with: .linearGradient(
            Gradient(colors: [palette.floorBack, palette.floorFront]), startPoint: back, endPoint: front))

        // Ambient occlusion: soft darkening on the floor around every column's base.
        var floorLayer = context
        floorLayer.clip(to: plate)
        let rings: [(spread: Double, opacity: Double)] = [(0.42, 0.05), (0.26, 0.06), (0.12, 0.08)]
        for ring in rings {
            var ao = Path()
            for y in 0..<puzzle.size {
                for x in 0..<puzzle.size where puzzle.height(x: x, y: y) > 0 {
                    let x0 = Double(x) - ring.spread
                    let x1 = Double(x + 1) + ring.spread
                    let y0 = Double(y) - ring.spread
                    let y1 = Double(y + 1) + ring.spread
                    ao.addLines([project(x0, y0, 0), project(x1, y0, 0), project(x1, y1, 0), project(x0, y1, 0)])
                    ao.closeSubpath()
                }
            }
            floorLayer.fill(ao, with: .color(palette.occlusion.opacity(ring.opacity * palette.occlusionStrength)))
        }

        // Cell grid on the tile.
        var grid = Path()
        for i in 0...puzzle.size {
            let t = Double(i)
            grid.move(to: project(t, 0, 0))
            grid.addLine(to: project(t, n, 0))
            grid.move(to: project(0, t, 0))
            grid.addLine(to: project(n, t, 0))
        }
        context.stroke(grid, with: .color(palette.grid), lineWidth: 0.75)
        var rims = Path()
        rims.addPath(leftSide)
        rims.addPath(rightSide)
        context.stroke(rims, with: .color(palette.slabEdge), style: StrokeStyle(lineWidth: 0.75, lineJoin: .round))

        // Cubes: each face shaded with a gentle gradient, every edge still outlined.
        let edgeStyle = StrokeStyle(lineWidth: max(0.75, scale * 0.035), lineJoin: .round)
        let topShade = Gradient(colors: [Self.topColor.mix(with: .white, by: 0.35), Self.topColor])
        let leftShade = Gradient(colors: [Self.leftColor.mix(with: .white, by: 0.12),
                                          Self.leftColor.mix(with: .black, by: 0.10)])
        let rightShade = Gradient(colors: [Self.rightColor.mix(with: .white, by: 0.10),
                                           Self.rightColor.mix(with: .black, by: 0.12)])
        for face in faces {
            let corners = CubeIso.polygon(face).map { screen($0) }
            let facePath = polygon(corners)
            // Top: lit from the back corner. Sides: from their top edge down to their bottom edge.
            let shading: GraphicsContext.Shading
            switch face.face {
            case .top:
                shading = .linearGradient(topShade, startPoint: corners[0], endPoint: corners[2])
            case .left:
                shading = .linearGradient(leftShade, startPoint: mid(corners[3], corners[2]),
                                          endPoint: mid(corners[0], corners[1]))
            case .right:
                shading = .linearGradient(rightShade, startPoint: mid(corners[3], corners[2]),
                                          endPoint: mid(corners[0], corners[1]))
            }
            context.fill(facePath, with: shading)
            context.stroke(facePath, with: .color(Self.edgeColor), style: edgeStyle)
        }
    }

    /// An ellipse that fades from `color` at the centre to clear at the rim.
    private func softEllipse(_ context: inout GraphicsContext, center: CGPoint, width: CGFloat, height: CGFloat,
                             color: Color) {
        guard width > 0, height > 0 else { return }
        var layer = context
        layer.translateBy(x: center.x, y: center.y)
        layer.scaleBy(x: 1, y: height / width)
        let r = width / 2
        layer.fill(
            Path(ellipseIn: CGRect(x: -r, y: -r, width: r * 2, height: r * 2)),
            with: .radialGradient(Gradient(colors: [color, color.opacity(0)]),
                                  center: .zero, startRadius: 0, endRadius: r)
        )
    }
}

/// Floor tile colours, tuned separately for light and dark mode. The cubes keep one palette.
private struct CubeCountPalette {
    let floorBack: Color
    let floorFront: Color
    let slabLeft: Color
    let slabRight: Color
    let slabEdge: Color
    let grid: Color
    let dropShadow: Color
    let occlusion: Color
    let occlusionStrength: Double

    init(scheme: ColorScheme) {
        if scheme == .dark {
            floorBack = Color(red: 0.25, green: 0.27, blue: 0.34)
            floorFront = Color(red: 0.18, green: 0.19, blue: 0.25)
            slabLeft = Color(red: 0.14, green: 0.15, blue: 0.20)
            slabRight = Color(red: 0.10, green: 0.11, blue: 0.15)
            slabEdge = Color.white.opacity(0.12)
            grid = Color.white.opacity(0.16)
            dropShadow = Color.black.opacity(0.55)
            occlusion = Color.black
            occlusionStrength = 1.8
        } else {
            floorBack = Color(red: 0.96, green: 0.97, blue: 1.0)
            floorFront = Color(red: 0.86, green: 0.89, blue: 0.95)
            slabLeft = Color(red: 0.76, green: 0.80, blue: 0.89)
            slabRight = Color(red: 0.65, green: 0.70, blue: 0.81)
            slabEdge = Color(red: 0.45, green: 0.51, blue: 0.64).opacity(0.5)
            grid = Color(red: 0.42, green: 0.49, blue: 0.62).opacity(0.35)
            dropShadow = Color(red: 0.20, green: 0.28, blue: 0.45).opacity(0.28)
            occlusion = Color(red: 0.10, green: 0.16, blue: 0.32)
            occlusionStrength = 1.0
        }
    }
}
