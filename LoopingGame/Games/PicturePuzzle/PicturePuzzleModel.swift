import Foundation

/// Tap a tile to pick it up, then another to swap the two. Tapping the picked tile again puts it
/// down. Wins the moment every piece is in place. Solving in the fewest possible swaps earns a bonus.
struct PicturePuzzleModel: Equatable {
    enum Outcome: Equatable { case playing, won, lost }
    enum TapResult: Equatable { case selected, deselected, swapped, ignored }

    /// Seconds added for solving in the fewest swaps.
    static let bonusSeconds: Double = 2

    let board: PicturePuzzleBoard
    /// `pieces[position]` is the piece shown at that position.
    private(set) var pieces: [Int]
    private(set) var selected: Int?
    private(set) var swaps = 0
    private(set) var outcome: Outcome = .playing

    init(board: PicturePuzzleBoard) {
        self.board = board
        pieces = board.start
    }

    func isInPlace(_ position: Int) -> Bool { pieces[position] == position }

    /// Where `piece` is now.
    func position(of piece: Int) -> Int { pieces.firstIndex(of: piece) ?? piece }

    /// Swaps still needed from here.
    var swapsNeeded: Int { PicturePuzzleGenerator.minSwaps(pieces) }

    /// True while every swap so far has been a useful one, so the bonus can still be earned.
    var bonusAvailable: Bool { swaps + swapsNeeded <= board.minSwaps }

    var earnedBonus: Bool { outcome == .won && swaps <= board.minSwaps }

    @discardableResult
    mutating func tap(_ position: Int) -> TapResult {
        guard outcome == .playing, pieces.indices.contains(position) else { return .ignored }
        guard let first = selected else {
            selected = position
            return .selected
        }
        selected = nil
        guard first != position else { return .deselected }
        pieces.swapAt(first, position)
        swaps += 1
        if pieces.indices.allSatisfy(isInPlace) { outcome = .won }
        return .swapped
    }
}
