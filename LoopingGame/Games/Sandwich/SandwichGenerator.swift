import Foundation

enum SandwichIngredient: String, CaseIterable, Hashable {
    case lettuce, tomato, cheese, patty, bacon, onion, pickles, egg, ham, avocado

    var name: String { rawValue.capitalized }
}

/// One sandwich to rebuild: the fillings from the bottom bun up, and the ingredients on offer.
struct SandwichPuzzle: Equatable {
    /// Fillings in order, bottom to top. The buns are implied.
    let layers: [SandwichIngredient]
    /// The ingredient grid, row by row.
    let grid: [SandwichIngredient]
    /// Seconds the finished sandwich is shown before it's taken apart.
    let studyDuration: Double

    static let columns = 3
}

enum SandwichGenerator {
    struct Settings: Equatable {
        /// Fillings between the buns.
        let layers: Int
        /// Ingredients in the grid (a multiple of 3).
        let gridSize: Int
        /// Whether a filling can appear twice (never twice in a row).
        let repeats: Bool
        let studyDuration: Double
    }

    // MARK: - Tuning table (one row per difficulty tier)

    /// Per-tier settings. Edit here to tune.
    static func settings(for tier: Tier) -> Settings {
        //               layers  grid  repeats  study
        tier.pick(
            /* tier 1 */ Settings(layers: 4, gridSize: 6, repeats: false, studyDuration: 4.5),
            /* tier 2 */ Settings(layers: 5, gridSize: 6, repeats: false, studyDuration: 4.5),
            /* tier 3 */ Settings(layers: 5, gridSize: 9, repeats: true, studyDuration: 5),
            /* tier 4 */ Settings(layers: 6, gridSize: 9, repeats: true, studyDuration: 5.5),
            /* tier 5 */ Settings(layers: 6, gridSize: 9, repeats: true, studyDuration: 5),
            /* tier 6 */ Settings(layers: 6, gridSize: 9, repeats: true, studyDuration: 4.5)
        )
        // Six fillings at most: seven was too many to hold in mind at a glance.
    }

    static func settings(difficulty: Double) -> Settings {
        settings(for: Tier(difficulty: difficulty))
    }

    static func make(difficulty: Double, rng: inout SeededRNG) -> SandwichPuzzle {
        let settings = settings(difficulty: difficulty)
        let grid = Array(SandwichIngredient.allCases.shuffled(using: &rng).prefix(settings.gridSize))

        var layers: [SandwichIngredient]
        if settings.repeats {
            layers = []
            while layers.count < settings.layers {
                let options = grid.filter { $0 != layers.last }
                layers.append(options.randomElement(using: &rng)!)
            }
        } else {
            layers = Array(grid.shuffled(using: &rng).prefix(settings.layers))
        }
        return SandwichPuzzle(layers: layers, grid: grid, studyDuration: settings.studyDuration)
    }
}
