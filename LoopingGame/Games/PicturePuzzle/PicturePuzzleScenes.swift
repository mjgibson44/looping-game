import CoreGraphics
import Foundation

/// The colours a picture is painted with. The view maps each one to a flat fill that adapts to
/// light and dark mode; the model only needs to tell them apart.
enum PictureColor: Int, CaseIterable, Hashable {
    case sky, nightSky, snow, grass, leaf, sun, water, wall, roof, wood, dark, white, skin, red, metal, flame, fur
}

/// One flat shape in a picture, in 0...1 picture coordinates (x right, y down).
enum PictureShape: Equatable {
    case rect(x: Double, y: Double, width: Double, height: Double, corner: Double = 0)
    case circle(x: Double, y: Double, radius: Double)
    case ellipse(x: Double, y: Double, rx: Double, ry: Double)
    case polygon([CGPoint])
    /// A thick straight line with round ends.
    case line(from: CGPoint, to: CGPoint, width: Double)

    func contains(_ p: CGPoint) -> Bool {
        let x = Double(p.x), y = Double(p.y)
        switch self {
        case let .rect(rx, ry, w, h, corner):
            guard x >= rx, x <= rx + w, y >= ry, y <= ry + h else { return false }
            let r = min(corner, w / 2, h / 2)
            guard r > 0 else { return true }
            // Outside a rounded corner: beyond the corner circle in both axes.
            let cx = min(max(x, rx + r), rx + w - r)
            let cy = min(max(y, ry + r), ry + h - r)
            return (x - cx) * (x - cx) + (y - cy) * (y - cy) <= r * r
        case let .circle(cx, cy, r):
            return (x - cx) * (x - cx) + (y - cy) * (y - cy) <= r * r
        case let .ellipse(cx, cy, rx, ry):
            let dx = (x - cx) / rx, dy = (y - cy) / ry
            return dx * dx + dy * dy <= 1
        case let .polygon(points):
            var inside = false
            var j = points.count - 1
            for i in points.indices {
                let a = points[i], b = points[j]
                if (a.y > p.y) != (b.y > p.y),
                   p.x < (b.x - a.x) * (p.y - a.y) / (b.y - a.y) + a.x {
                    inside.toggle()
                }
                j = i
            }
            return inside
        case let .line(a, b, width):
            let ab = CGPoint(x: b.x - a.x, y: b.y - a.y)
            let lengthSquared = Double(ab.x * ab.x + ab.y * ab.y)
            let t = lengthSquared == 0 ? 0 : max(0, min(1, Double((p.x - a.x) * ab.x + (p.y - a.y) * ab.y) / lengthSquared))
            let nx = Double(a.x) + t * Double(ab.x), ny = Double(a.y) + t * Double(ab.y)
            return (x - nx) * (x - nx) + (y - ny) * (y - ny) <= width * width / 4
        }
    }
}

/// A picture: flat shapes painted in order, the first one covering the whole frame.
struct PictureScene: Equatable {
    struct Layer: Equatable {
        let shape: PictureShape
        let color: PictureColor
    }

    let name: String
    let layers: [Layer]

    /// The colour on top at a point in 0...1 picture coordinates.
    func color(at p: CGPoint) -> PictureColor {
        layers.last { $0.shape.contains(p) }?.color ?? layers[0].color
    }
}

private func pt(_ x: Double, _ y: Double) -> CGPoint { CGPoint(x: x, y: y) }

private extension PictureScene.Layer {
    init(_ color: PictureColor, _ shape: PictureShape) {
        self.init(shape: shape, color: color)
    }
}

/// The pictures to rebuild. Each one is a single familiar thing that fills the frame, so every
/// tile of every grid size shows part of it (tests check no two tiles look alike).
enum PictureCatalog {
    static let scenes: [PictureScene] = [house, boat, cat, rocket, appleTree, snowman]

    static let house = PictureScene(name: "House", layers: [
        .init(.sky, .rect(x: 0, y: 0, width: 1, height: 1)),
        .init(.sun, .circle(x: 0.84, y: 0.15, radius: 0.12)),
        .init(.grass, .rect(x: 0, y: 0.8, width: 1, height: 0.2)),
        // A tree on the left.
        .init(.wood, .rect(x: 0.11, y: 0.4, width: 0.07, height: 0.44)),
        .init(.leaf, .circle(x: 0.145, y: 0.3, radius: 0.15)),
        // The house.
        .init(.dark, .rect(x: 0.62, y: 0.2, width: 0.08, height: 0.2)),
        .init(.wall, .rect(x: 0.3, y: 0.48, width: 0.52, height: 0.36)),
        .init(.roof, .polygon([pt(0.24, 0.52), pt(0.56, 0.18), pt(0.88, 0.52)])),
        .init(.wood, .rect(x: 0.5, y: 0.62, width: 0.12, height: 0.22, corner: 0.02)),
        .init(.dark, .rect(x: 0.35, y: 0.6, width: 0.1, height: 0.1, corner: 0.01)),
        .init(.dark, .rect(x: 0.67, y: 0.6, width: 0.1, height: 0.1, corner: 0.01)),
        // A path to the door.
        .init(.wall, .polygon([pt(0.5, 0.84), pt(0.62, 0.84), pt(0.7, 1), pt(0.42, 1)])),
    ])

    static let boat = PictureScene(name: "Boat", layers: [
        .init(.sky, .rect(x: 0, y: 0, width: 1, height: 1)),
        .init(.sun, .circle(x: 0.84, y: 0.16, radius: 0.12)),
        .init(.water, .rect(x: 0, y: 0.7, width: 1, height: 0.3)),
        // Mast and two sails.
        .init(.wood, .rect(x: 0.5, y: 0.06, width: 0.04, height: 0.62)),
        .init(.white, .polygon([pt(0.48, 0.06), pt(0.48, 0.62), pt(0.02, 0.62)])),
        .init(.red, .polygon([pt(0.56, 0.16), pt(0.56, 0.62), pt(0.94, 0.62)])),
        // The hull.
        .init(.roof, .polygon([pt(0.04, 0.64), pt(0.98, 0.6), pt(0.84, 0.86), pt(0.2, 0.86)])),
        .init(.white, .circle(x: 0.36, y: 0.76, radius: 0.035)),
        .init(.white, .circle(x: 0.8, y: 0.71, radius: 0.035)),
        // A flag at the top of the mast.
        .init(.red, .polygon([pt(0.54, 0.06), pt(0.7, 0.1), pt(0.54, 0.14)])),
        // A buoy.
        .init(.white, .circle(x: 0.62, y: 0.94, radius: 0.045)),
    ])

    static let cat = PictureScene(name: "Cat", layers: [
        .init(.sky, .rect(x: 0, y: 0, width: 1, height: 1)),
        // Ears, head and muzzle.
        .init(.fur, .polygon([pt(0.04, 0.02), pt(0.44, 0.22), pt(0.12, 0.52)])),
        .init(.fur, .polygon([pt(0.96, 0.02), pt(0.56, 0.22), pt(0.88, 0.52)])),
        .init(.skin, .polygon([pt(0.1, 0.1), pt(0.34, 0.24), pt(0.15, 0.4)])),
        .init(.skin, .polygon([pt(0.9, 0.1), pt(0.66, 0.24), pt(0.85, 0.4)])),
        .init(.fur, .ellipse(x: 0.5, y: 0.58, rx: 0.46, ry: 0.4)),
        .init(.white, .ellipse(x: 0.5, y: 0.78, rx: 0.24, ry: 0.17)),
        // Eyes.
        .init(.leaf, .ellipse(x: 0.32, y: 0.5, rx: 0.09, ry: 0.1)),
        .init(.leaf, .ellipse(x: 0.68, y: 0.5, rx: 0.09, ry: 0.1)),
        .init(.dark, .ellipse(x: 0.32, y: 0.5, rx: 0.03, ry: 0.08)),
        .init(.dark, .ellipse(x: 0.68, y: 0.5, rx: 0.03, ry: 0.08)),
        // Nose and mouth.
        .init(.roof, .polygon([pt(0.44, 0.66), pt(0.56, 0.66), pt(0.5, 0.73)])),
        .init(.dark, .line(from: pt(0.5, 0.73), to: pt(0.5, 0.8), width: 0.02)),
        .init(.dark, .line(from: pt(0.5, 0.8), to: pt(0.42, 0.85), width: 0.02)),
        .init(.dark, .line(from: pt(0.5, 0.8), to: pt(0.58, 0.85), width: 0.02)),
        // Whiskers.
        .init(.dark, .line(from: pt(0.36, 0.74), to: pt(0.02, 0.68), width: 0.018)),
        .init(.dark, .line(from: pt(0.36, 0.79), to: pt(0.03, 0.86), width: 0.018)),
        .init(.dark, .line(from: pt(0.64, 0.74), to: pt(0.98, 0.68), width: 0.018)),
        .init(.dark, .line(from: pt(0.64, 0.79), to: pt(0.97, 0.86), width: 0.018)),
    ])

    static let rocket = PictureScene(name: "Rocket", layers: [
        .init(.nightSky, .rect(x: 0, y: 0, width: 1, height: 1)),
        // A moon, a ringed planet and a small one.
        .init(.white, .circle(x: 0.84, y: 0.17, radius: 0.12)),
        .init(.nightSky, .circle(x: 0.78, y: 0.13, radius: 0.1)),
        .init(.flame, .circle(x: 0.15, y: 0.42, radius: 0.1)),
        .init(.sun, .line(from: pt(0.0, 0.5), to: pt(0.3, 0.34), width: 0.03)),
        .init(.water, .circle(x: 0.87, y: 0.5, radius: 0.07)),
        // Fins, body and nose.
        .init(.red, .polygon([pt(0.36, 0.48), pt(0.36, 0.74), pt(0.16, 0.84), pt(0.16, 0.64)])),
        .init(.red, .polygon([pt(0.64, 0.48), pt(0.64, 0.74), pt(0.84, 0.84), pt(0.84, 0.64)])),
        .init(.metal, .rect(x: 0.34, y: 0.24, width: 0.32, height: 0.52, corner: 0.06)),
        .init(.red, .polygon([pt(0.34, 0.28), pt(0.5, 0.0), pt(0.66, 0.28)])),
        .init(.water, .circle(x: 0.5, y: 0.4, radius: 0.075)),
        .init(.red, .rect(x: 0.46, y: 0.56, width: 0.08, height: 0.2)),
        // The flame and the smoke.
        .init(.sun, .polygon([pt(0.4, 0.76), pt(0.6, 0.76), pt(0.5, 0.98)])),
        .init(.flame, .polygon([pt(0.44, 0.76), pt(0.56, 0.76), pt(0.5, 0.88)])),
        .init(.metal, .circle(x: 0.2, y: 1.0, radius: 0.14)),
        .init(.metal, .circle(x: 0.8, y: 1.0, radius: 0.12)),
    ])

    static let appleTree = PictureScene(name: "Apple tree", layers: [
        .init(.sky, .rect(x: 0, y: 0, width: 1, height: 1)),
        .init(.grass, .rect(x: 0, y: 0.82, width: 1, height: 0.18)),
        .init(.wood, .polygon([pt(0.42, 0.9), pt(0.46, 0.5), pt(0.56, 0.5), pt(0.6, 0.9)])),
        .init(.wood, .line(from: pt(0.5, 0.62), to: pt(0.72, 0.5), width: 0.05)),
        .init(.leaf, .circle(x: 0.5, y: 0.34, radius: 0.32)),
        .init(.leaf, .circle(x: 0.18, y: 0.46, radius: 0.17)),
        .init(.leaf, .circle(x: 0.82, y: 0.46, radius: 0.17)),
        .init(.leaf, .circle(x: 0.3, y: 0.14, radius: 0.15)),
        .init(.leaf, .circle(x: 0.72, y: 0.12, radius: 0.13)),
        // Apples, one on the ground.
        .init(.red, .circle(x: 0.3, y: 0.3, radius: 0.05)),
        .init(.red, .circle(x: 0.6, y: 0.22, radius: 0.05)),
        .init(.red, .circle(x: 0.12, y: 0.5, radius: 0.05)),
        .init(.red, .circle(x: 0.8, y: 0.4, radius: 0.05)),
        .init(.red, .circle(x: 0.44, y: 0.5, radius: 0.05)),
        .init(.red, .circle(x: 0.88, y: 0.12, radius: 0.04)),
        .init(.red, .circle(x: 0.4, y: 0.12, radius: 0.045)),
        .init(.red, .circle(x: 0.64, y: 0.42, radius: 0.045)),
        .init(.red, .circle(x: 0.8, y: 0.88, radius: 0.05)),
        // A basket.
        .init(.wood, .rect(x: 0.08, y: 0.8, width: 0.2, height: 0.14, corner: 0.03)),
    ])

    static let snowman = PictureScene(name: "Snowman", layers: [
        .init(.sky, .rect(x: 0, y: 0, width: 1, height: 1)),
        .init(.snow, .ellipse(x: 0.5, y: 1.05, rx: 0.8, ry: 0.22)),
        .init(.snow, .ellipse(x: 0.0, y: 0.84, rx: 0.34, ry: 0.24)),
        // Arms.
        .init(.wood, .line(from: pt(0.36, 0.52), to: pt(0.06, 0.34), width: 0.035)),
        .init(.wood, .line(from: pt(0.15, 0.4), to: pt(0.1, 0.26), width: 0.03)),
        .init(.wood, .line(from: pt(0.64, 0.52), to: pt(0.94, 0.36), width: 0.035)),
        .init(.wood, .line(from: pt(0.85, 0.41), to: pt(0.92, 0.27), width: 0.03)),
        // Body, head, hat.
        .init(.white, .circle(x: 0.5, y: 0.78, radius: 0.22)),
        .init(.white, .circle(x: 0.5, y: 0.5, radius: 0.16)),
        .init(.white, .circle(x: 0.5, y: 0.26, radius: 0.12)),
        .init(.dark, .rect(x: 0.33, y: 0.15, width: 0.34, height: 0.04, corner: 0.02)),
        .init(.dark, .rect(x: 0.39, y: 0.0, width: 0.22, height: 0.17, corner: 0.02)),
        .init(.red, .rect(x: 0.39, y: 0.12, width: 0.22, height: 0.03)),
        // Face and buttons.
        .init(.dark, .circle(x: 0.45, y: 0.24, radius: 0.018)),
        .init(.dark, .circle(x: 0.55, y: 0.24, radius: 0.018)),
        .init(.flame, .polygon([pt(0.5, 0.27), pt(0.5, 0.31), pt(0.64, 0.3)])),
        .init(.red, .rect(x: 0.36, y: 0.36, width: 0.28, height: 0.05, corner: 0.025)),
        .init(.red, .rect(x: 0.56, y: 0.38, width: 0.06, height: 0.14, corner: 0.02)),
        .init(.dark, .circle(x: 0.5, y: 0.5, radius: 0.022)),
        .init(.dark, .circle(x: 0.5, y: 0.62, radius: 0.022)),
        .init(.dark, .circle(x: 0.5, y: 0.76, radius: 0.022)),
        // The sun.
        .init(.sun, .circle(x: 0.13, y: 0.13, radius: 0.1)),
        // A little tree on the right.
        .init(.leaf, .polygon([pt(0.88, 0.56), pt(0.98, 0.84), pt(0.78, 0.84)])),
    ])
}

/// Tile geometry shared by the generator, the model's tests and the view.
enum PictureTiles {
    /// The picture area of the tile at `index` in a `columns` x `rows` grid (row-major).
    static func rect(_ index: Int, columns: Int, rows: Int) -> CGRect {
        let w = 1 / Double(columns), h = 1 / Double(rows)
        return CGRect(x: Double(index % columns) * w, y: Double(index / columns) * h, width: w, height: h)
    }

    /// The colours sampled on an even `samples` x `samples` grid inside a tile, for telling tiles apart.
    static func signature(of scene: PictureScene, mirrored: Bool = false, tile index: Int,
                          columns: Int, rows: Int, samples: Int = 12) -> [PictureColor] {
        let r = rect(index, columns: columns, rows: rows)
        var colors: [PictureColor] = []
        colors.reserveCapacity(samples * samples)
        for j in 0..<samples {
            for i in 0..<samples {
                var x = Double(r.minX) + (Double(i) + 0.5) / Double(samples) * Double(r.width)
                let y = Double(r.minY) + (Double(j) + 0.5) / Double(samples) * Double(r.height)
                if mirrored { x = 1 - x }
                colors.append(scene.color(at: CGPoint(x: x, y: y)))
            }
        }
        return colors
    }

    /// How many samples differ between two signatures.
    static func difference(_ a: [PictureColor], _ b: [PictureColor]) -> Int {
        zip(a, b).filter { $0 != $1 }.count
    }
}
