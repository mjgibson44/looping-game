import Foundation

/// Shapes drift around the field and bounce off the walls and each other. The player taps them in
/// order; a wrong tap loses straight away.
struct NumberOrderModel {
    enum Outcome: Equatable { case playing, won, lost }

    struct Item: Identifiable, Equatable {
        let id: Int
        let value: NumberOrderValue
        let shape: Int
        let color: Int
        var x: Double
        var y: Double
        var vx: Double
        var vy: Double
        /// Model time when the item was correctly tapped (it then pops and leaves the field).
        var tappedAt: Double?

        var isActive: Bool { tappedAt == nil }
    }

    /// How long a tapped shape takes to pop.
    static let popDuration = 0.25
    /// Taps count if they land within this multiple of the collision radius.
    static let touchSlop = 1.25

    let puzzle: NumberOrderPuzzle
    private(set) var items: [Item]
    private(set) var time: Double = 0
    /// Correctly tapped item ids, in tap order.
    private(set) var tapped: [Int] = []
    /// The item tapped out of order, if the round was lost that way.
    private(set) var wrongItem: Int?
    private(set) var outcome: Outcome = .playing
    /// Item ids in the order they must be tapped.
    let order: [Int]

    init(puzzle: NumberOrderPuzzle) {
        self.puzzle = puzzle
        order = puzzle.order
        items = puzzle.items.enumerated().map { index, item in
            Item(id: index, value: item.value, shape: item.shape, color: item.color,
                 x: item.x, y: item.y, vx: item.vx, vy: item.vy)
        }
    }

    var nextExpected: Int? { tapped.count < order.count ? order[tapped.count] : nil }

    mutating func step(dt: Double) {
        time += dt
        guard outcome == .playing else { return }
        let r = NumberOrderPuzzle.radius
        let w = NumberOrderPuzzle.width, h = NumberOrderPuzzle.height

        for i in items.indices where items[i].isActive {
            items[i].x += items[i].vx * dt
            items[i].y += items[i].vy * dt
        }
        resolveCollisions()
        // Walls last, so a collision push can never leave a shape outside the field.
        for i in items.indices where items[i].isActive {
            if items[i].x < r { items[i].x = r; items[i].vx = abs(items[i].vx) }
            if items[i].x > w - r { items[i].x = w - r; items[i].vx = -abs(items[i].vx) }
            if items[i].y < r { items[i].y = r; items[i].vy = abs(items[i].vy) }
            if items[i].y > h - r { items[i].y = h - r; items[i].vy = -abs(items[i].vy) }
        }
    }

    /// Equal-mass elastic bounces: approaching pairs swap their velocity along the line between
    /// them, and any overlap is pushed apart evenly.
    private mutating func resolveCollisions() {
        let minDistance = 2 * NumberOrderPuzzle.radius
        for i in items.indices where items[i].isActive {
            for j in items.indices where j > i && items[j].isActive {
                let dx = items[j].x - items[i].x
                let dy = items[j].y - items[i].y
                let d = hypot(dx, dy)
                guard d < minDistance, d > 1e-9 else { continue }
                let nx = dx / d, ny = dy / d
                let closing = (items[i].vx - items[j].vx) * nx + (items[i].vy - items[j].vy) * ny
                if closing > 0 {
                    items[i].vx -= closing * nx
                    items[i].vy -= closing * ny
                    items[j].vx += closing * nx
                    items[j].vy += closing * ny
                }
                let push = (minDistance - d) / 2
                items[i].x -= nx * push
                items[i].y -= ny * push
                items[j].x += nx * push
                items[j].y += ny * push
            }
        }
    }

    /// The active item under a point in field units, if any (the nearest one when shapes overlap).
    func item(atX x: Double, y: Double) -> Int? {
        let reach = NumberOrderPuzzle.radius * Self.touchSlop
        return items
            .filter { $0.isActive && hypot($0.x - x, $0.y - y) <= reach }
            .min { hypot($0.x - x, $0.y - y) < hypot($1.x - x, $1.y - y) }?
            .id
    }

    /// A tap in field units. Taps on empty space are ignored.
    mutating func tap(atX x: Double, y: Double) {
        guard let id = item(atX: x, y: y) else { return }
        tap(item: id)
    }

    mutating func tap(item id: Int) {
        guard outcome == .playing, items.indices.contains(id), items[id].isActive else { return }
        if id == nextExpected {
            items[id].tappedAt = time
            tapped.append(id)
            if tapped.count == order.count { outcome = .won }
        } else {
            wrongItem = id
            outcome = .lost
        }
    }
}
