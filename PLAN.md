# Looping Game: Implementation Plan

## 1. Concept

The player starts with a fixed time bank. Mini games are served one after another. Completing one adds time back to the bank. The run ends when the bank hits zero. **Score = number of mini games completed in the run.**

---

## 2. Tech Stack & Project Structure

| Choice | Decision | Why |
|---|---|---|
| Language / UI | Swift 6, SwiftUI | Native, and these games are simple 2D |
| Rendering | SwiftUI `Canvas` + `TimelineView(.animation)` for real-time games | One rendering model for all 12 games, with no SpriteKit/SwiftUI bridging |
| Physics | Custom, small, deterministic step functions | The physics here (projectile arc, ball on a tilted bar, asteroids) is simple, and custom code is easy to unit test and tune |
| Randomness | Seeded RNG (SplitMix64) passed to every generator | Puzzles can be reproduced for debugging and tests |
| Persistence | `UserDefaults` (high score, settings) at first, then SwiftData if run history is wanted | Keep it simple |
| Tests | Swift Testing (`@Test`) on all generators and simulations | Most of the risk is in the puzzle generators: unsolvable or ambiguous puzzles |
| Project gen | XcodeGen (`project.yml`) | Keeps the `.xcodeproj` out of merge conflicts and scriptable |

```
LoopingGame/
├── project.yml
├── App/                     # @main, root navigation
├── Core/
│   ├── Run/                 # RunSession, TimeBank, GameSelector, DifficultyCurve
│   ├── MiniGame/            # MiniGame protocol, MiniGameContext, MiniGameResult
│   ├── Engine/              # FixedStepClock, SeededRNG, geometry helpers
│   └── Persistence/         # HighScoreStore, Settings
├── UI/
│   ├── Components/          # NumberPad, OneButtonBar, VerticalJoystick, Dial/Slider, TimerBar
│   └── Screens/             # Home, RunHUD, Interstitial, GameOver, DebugLauncher
├── Games/
│   ├── CubeCount/           # Generator.swift, Renderer.swift, CubeCountView.swift
│   ├── MemoryCalc/
│   ├── GridMath/
│   ├── PictureSelect/       # + Catalog.swift (items/attributes), Rules.swift
│   ├── Stacker/
│   ├── TetrisPlacement/
│   ├── Jumper/
│   ├── TargetPractice/
│   ├── SpotDifference/
│   ├── AimTrainer/
│   ├── SpaceshipDefense/
│   └── IceColdBeer/
└── Tests/
```

Every game is split into three layers:
1. **Generator**: `(difficulty, rng) -> Puzzle`. Pure and unit tested.
2. **Model/Simulation**: a struct with `mutating func step(dt:)` and `handle(_ input:)` that returns `.playing / .won / .lost`. Pure and unit tested.
3. **View**: draws the model and forwards input. Thin.

---

## 3. Core Architecture

### 3.1 MiniGame contract
```swift
protocol MiniGame {
    static var id: MiniGameID { get }
    static var title: String { get }          // "Cube Count"
    static var prompt: String { get }         // "How many cubes?"
    static func makeView(_ ctx: MiniGameContext) -> AnyView
}

struct MiniGameContext {
    let difficulty: Double                    // 0.0 ... 1.0, from DifficultyCurve
    var rng: SeededRNG
    let isPaused: Bool
    let finish: (MiniGameResult) -> Void      // .success / .failure
}
```
A central `MiniGameRegistry` lists every game. The run loop and the debug launcher both read from it.

### 3.2 Run loop (`RunSession`, `@Observable`)
- `timeRemaining: TimeInterval`, `score: Int`, `state: .intro / .playing / .transition / .gameOver`
- Ticks the time bank while state is `.playing`. Whether it also ticks during the intro card is an open question (Q2).
- On success: `score += 1`, `timeRemaining += reward`, short "+Xs" flourish, then the next game.
- On failure: see Q1.
- **GameSelector**: a shuffled bag, so every game plays once before any repeats, and the same game never plays twice in a row across bag boundaries.
- **DifficultyCurve**: maps `score` to `difficulty` (for example `min(1, score / 30)`). Each game turns `difficulty` into its own parameters, such as cube count, sequence speed or obstacle density.

### 3.3 Shared UI components
- **NumberPad**: 3×4 grid (1–9, then a blank, 0, blank) on the left. A right-hand column holds **Delete** at the top, the **entry display** in the middle and **Confirm** at the bottom. Optional `extraKeys` (for example `+ − × ÷`) for Memory Calc. Used by games 1 and 2.
- **OneButtonBar**: one large tap target along the bottom. Used by games 5, 6 and 8.
- **TwoButtonBar**: Jump / Duck, used by game 7.
- **VerticalJoystick ×2**: used by game 12.
- **RotationControl**: slider or dial, used by game 11 (see Q11).
- **TimerBar / HUD**: time remaining (turns red under 5s), score, and the game title.
- Haptics through one `Haptics` helper (success, fail, tap, tick).

### 3.4 Screens
Home (Play, Best Score, Settings) → Run (HUD plus the current game) → Interstitial between games (about 0.75s, "+5s", next game name and prompt) → Game Over (score, best, Play Again).
A **Debug Launcher** in DEBUG builds lets you play any game alone, with a difficulty slider and a fixed seed. This is essential for tuning.

---

## 4. Mini Game Designs

### 1. Isometric Cube Count
- **Generator**: build a heightmap on an N×N footprint (N = 4–6 by difficulty). Total cubes are 15–40. Cubes are always supported (no floating cubes), and every column is a solid stack. Shapes are varied with a few seeded strategies: random walk "terraces", pyramids/ziggurats, scattered towers, L-shapes and steps.
- **Hidden-cube problem**: in isometric view, tall front stacks can completely hide a column behind them. The generator runs an **occlusion check**. It rasterizes top faces into a low-resolution ID buffer and rejects any layout where a non-empty column's top face is less than X% visible. This keeps every puzzle fair under the "cubes are supported" rule. (See Q3.)
- **Renderer**: `Canvas` with the painter's algorithm, sorted by `x + y + z`. Three shades per cube (top, left, right) plus thin edge strokes so counting is possible.
- **Input**: NumberPad, then Confirm. Correct means success. Wrong means failure (Q1).

### 2. Memory Calculator
- 10-token sequence from `0–9` and four symbols (`+ − × ÷`, see Q4). Each token flashes for about 0.6s, faster at higher difficulty.
- Then a NumberPad input phase. **The meaning of "correct answer" is open (Q4):** either (a) re-enter the exact sequence, so the pad needs symbol keys, or (b) evaluate the expression and enter the result.
- If (b): the generator builds a well-formed expression (digit, op, digit…), uses left-to-right or PEMDAS evaluation (Q4), and guarantees a non-negative integer result (no fractional division).

### 3. Grid Math
- 3×3 grid of `+X` / `−X` (X = 1–9, larger at higher difficulty). The target is shown above the grid.
- **Generator**: choose a random solution subset of 2–5 cells, set the target to its sum (rejecting 0), and fill the other cells randomly. Any subset that sums to the target counts as correct, so a second valid answer is never punished.
- Tap toggles a cell. Submission behaviour is an open question (Q5): auto-win the moment the selection equals the target, or a Confirm button.

### 4. Picture Selection
- **Catalog**: about 80–120 emoji items, each with attributes: `name, emoji, categories [animal, insect, bird, fish, plant, vehicle, food, celestial, building, tool], legs, sizeMeters, weightKg, canFly, livesInWater, isAlive, topSpeed, color`.
- **Rule templates** (target 20 or more at launch):
  - *Filter rules*: "Select all the animals with 6 legs", "…things that can fly", "…things that live in water", "…things that aren't alive", "…foods that are red".
  - *Order rules*: "Tap from smallest to largest", "lightest to heaviest", "slowest to fastest". Tapped items show their order number (1, 2, 3…).
- **Generator**: choose a rule, then 2–4 matching items and 5–7 distractors for a 3×3 grid (4×3 at higher difficulty). Order rules use 4–5 items whose values differ by **at least 3×**, so the answer is never debatable (ant < mouse < dog < car < sun). Distractors for filter rules are chosen to be tempting at higher difficulty, for example a spider (8 legs) in a 6-leg round.
- Note: emoji look different across iOS versions. Plan to swap in custom icon art later behind the same catalog.

### 5. Stacker Drop
- 10 columns × 10 rows. Movement is discrete cell steps (classic arcade feel), and the step interval shrinks each row.
- Width schedule is rows 1–3 = 3, rows 4–6 = 2, rows 7–10 = 1. **Actual width = min(scheduled width, cells that overlapped on the previous row).** Overhanging cells are trimmed with a short "falling" animation.
- Row 1 has no base, so any placement is valid. Zero overlap means failure. Placing row 10 means success.
- One button: Drop.

### 6. Tetris Placement Puzzle
- Board is 10 wide × about 16 tall with a danger line near the top. Pieces arrive already rotated. The current piece sweeps left and right across the top (same motion as Stacker). Tapping Drop sends it straight down (hard drop with a quick fall animation).
- Right-side queue shows the upcoming pieces.
- **Solvability by construction**: start with a filled board and **carve** the N piece shapes (N = 3–6 by difficulty) out of the top surface in reverse order. Each carved slot must be reachable by a straight vertical drop, with nothing overhanging it. The board left behind is the "half-built" stack, and the carved sequence (in forward order) is the piece queue. A perfect solution therefore always exists. Add noise (holes deep in the stack, ragged surface) so it looks organic.
- Success: every piece is placed and nothing is above the danger line. Line clears are an open question (Q6).

### 7. Side-Scrolling Jumper
- The player stays at a fixed x. The world scrolls left at a speed that grows with difficulty.
- Obstacles are **low** (jump over), **high** (duck under) and later **double** (low then high close together).
- Jump uses a fixed parabolic arc. Duck behaviour is open (Q7): hold to duck, or tap for a fixed-length duck.
- The generator spaces obstacles by at least the time needed to recover from the previous action, so it is always survivable.
- Success: get past all 8–12 obstacles (about 8–10s). Any collision means failure. Hitboxes are slightly smaller than the sprites so it feels fair.

### 8. Target Practice
- Bow at bottom-left. The target sits at a random distance and height on the right and shrinks with difficulty. At high difficulty there may be a wall or wind.
- **Tap 1**: an aim line sweeps between 5° and 80°. Tap to lock the angle.
- **Tap 2**: a power meter oscillates. Tap to lock and fire.
- The arrow follows projectile motion (`v₀`, gravity, optional wind), rotates to face its velocity, and leaves a trace.
- 3 shots. Each miss leaves a faded trace and landing marker so the player can adjust. Any hit means success. Three misses means failure.

### 9. Spot the Difference
- 8×8 grid. Each cell is 3 concentric rings (outer, middle, inner) drawn from a palette of 4–6 colours (more colours at higher difficulty).
- The target combo is shown at the top. **Exactly one** cell matches it.
- **Decoys** are near misses: one ring changed, two rings swapped, or the order reversed. At higher difficulty, more decoys differ from the target by only one ring. The generator checks that the target appears exactly once.
- Tapping the match means success. Tapping a wrong cell is an open question (Q1).
- Palette is chosen to be colour-blind friendly where possible (distinct luminance), as a settings option.

### 10. Aim Trainer (later removed: the user didn't find it fun)
- 8×8 grid. 10 dots appear in sequence. Each dot lives `L` seconds (default 0.5s), and a new dot spawns every `S` seconds (default 0.25s), so dots overlap. A shrinking ring on each dot shows the time it has left.
- Dots never spawn on a cell that already has a live dot.
- Tapping all 10 in time means success. Any dot that expires means failure. Taps on empty cells: Q8.
- Difficulty lowers `L` (0.7 → 0.4s) and `S`.

### 11. Spinning Spaceship Defense
- Ship in the centre. The gun fires automatically every about 0.35s along the ship's heading. Bullets have a finite range.
- Asteroids spawn at the screen edge at random angles (spawns are staggered, and no two arrive at the same angle at the same time) and drift slowly inward.
- Control: one slider maps to 0–360°. A linear slider has a wrap problem: going from 350° to 10° means dragging across the whole slider. Alternatives are in Q11.
- Destroy all N asteroids (6–12 by difficulty) to succeed. Any asteroid touching the ship means failure.

### 12. Ice Cold Beer
- Playfield is about 70% of the screen height. The bar spans the full width. Both ends start at the bottom.
- **Controls**: two vertical joysticks, left and right, each controlling its side of the bar (Q12 covers position control vs rate control).
- **Physics**: the ball is constrained to the bar. Acceleration along the bar is `a = g·sin(θ)` (optionally `5/7·g·sin(θ)` for a rolling ball, plus a little friction). θ is clamped to a maximum tilt, and the bar is rigid with fixed length.
- **Loss**: the ball's centre passes over a hole (ball and hole overlap past a threshold), or it rolls off either end of the bar.
- **Win**: the ball drops into the lit target hole, which is in the top band.
- **Generator**: Poisson-disc placement of holes, then a **path check**. A BFS over a discretised (x, y) grid where "free" means no hole within the ball radius plus a margin confirms that a corridor exists from the start to the target. Unsolvable layouts are regenerated. Hole count rises with difficulty (8 → 20).

---

### 13. Road Crossing (added)
- Frogger, but **forward only**. One **Hop** button moves the player up one lane. There is no sideways movement and no backwards movement.
- 6–9 lanes. Each lane has obstacles moving left or right at its own speed, with varying lengths and gaps. Safe rows sit at the start, the end, and optionally in the middle.
- The player stays at a fixed column, so success is pure timing: hop when the gap in the next lane lines up.
- Hit by an obstacle means failure. Reaching the top row means success.
- **Generator** guarantees passability: in every lane the gaps around the player's column are wider than the hop time multiplied by the lane speed (plus a margin).

### 14. Snake (added, later removed: the user didn't enjoy it)
- Classic grid snake on a board of about 12×12 that ticks at a fixed interval (faster with difficulty).
- **Control: swipe on a dedicated swipe pad below the board** to change direction. 180° reversals are ignored.
- Collect **N items** (4–7, a few different kinds shown with distinct shapes and colours). The snake grows when it eats one. Only one or two items are on the board at a time, and the next spawns when one is eaten.
- **Obstacles**: a few fixed wall blocks, placed so they never box in the start position or an item.
- Hitting a wall, an obstacle or itself means failure. Collecting all N items means success.

### 15. Number Order (added)
- 5–7 shapes with numbers on them drift around the field, bouncing off the walls and each other.
- Headline is "Smallest to largest" or "Largest to smallest" (random each round). Tap them in that order; tapped shapes pop and line up in a strip above the field. A wrong tap fails.
- Tiers: 1 is positive whole numbers; 2 adds negatives; 3 adds fractions (stacked, e.g. ¾, −5/4); 4 adds decimals. Values are stored as exact fractions and kept a minimum gap apart, so there are no ties.

### 16. Baseball (added)
- Top-down at-bat, one **Swing** button. The pitcher winds up for a random time, then the ball flies at the plate.
- A hit needs the bat's contact moment within a timing window of the ball's arrival. Early hits are pulled left, late ones go right. A miss, a swing at nothing or no swing is a strike.
- Get 3 hits (4 at tiers 3–4) before 3 strikes. Higher tiers throw faster, mix in changeups (slower) and curveballs (cosmetic drift), and narrow the window.

### 17. Island Golf (added)
- One shot at an island green, using retro-golf's three-tap meter (Swing → Set power → Hit for accuracy) and its shot physics: carry from power, curve from accuracy (more for longer clubs), wind push, a short roll on the green. Running off the meter is a mishit.
- Aim with left/right buttons (1° a tap). The club is picked for the distance; a flag on the meter marks the power that reaches the pin in calm air.
- The ball must come to rest on the green. Higher tiers are longer, with a smaller green and stronger wind.

### 18. Sandwich (added)
- The finished sandwich is shown for a few seconds ("Memorize the sandwich"), then taken apart ("Rebuild it").
- Tap the fillings in order from the bottom bun up from a grid of ingredients below; the top bun goes on by itself. A wrong ingredient fails.
- Tiers add layers (4 → 7) and grid size (6 → 9), and from tier 2 a filling can repeat (never twice in a row).

### 19. Pathfinder (added)
- A grid of rocks with a start on the bottom row and a flag on the top row. Three buttons: **Left**, **Forward**, **Right**, all relative to the way the arrow faces (turn and step one cell).
- Hitting a rock or the edge fails, as does running out of moves (shortest route plus a little slack).
- Tiers grow the grid, add rocks, need more turns and cut the slack; at tiers 3–4 the arrow starts facing left, right or down.

## 5. Milestones

| # | Milestone | Contents |
|---|---|---|
| M0 | **Foundation** | XcodeGen project, `MiniGame` protocol and registry, `RunSession` with time bank, GameSelector, DifficultyCurve, HUD/Interstitial/GameOver screens, Debug Launcher, SeededRNG, FixedStepClock, NumberPad, Haptics. Includes one placeholder game ("tap the button") so the loop works end to end. |
| M1 | **Turn-based games** | Grid Math → Memory Calc → Spot the Difference → Aim Trainer → Cube Count → Picture Selection, each with generator tests |
| M2 | **Timing games** | Stacker → Tetris Placement (carving generator plus tests) |
| M3 | **Real-time / physics games** | Target Practice → Jumper → Spaceship Defense → Ice Cold Beer (path-check tests) |
| M4 | **Tuning & polish** | Difficulty curves and time rewards from play testing, sound effects, transitions, high score persistence, app icon, first-run tutorial cards, accessibility (colour-blind palette, reduced motion) |
| M5 | **Optional** | Game Center leaderboard, run stats/history, custom art replacing emoji, practice mode per game |

Every milestone ends with a playable build on the simulator. Each game is checked in the Debug Launcher at difficulty 0, 0.5 and 1.0 before it joins the rotation.

---

## 6. Testing Strategy
- **Generator property tests** (thousands of seeds each):
  - Cube Count: the count matches the heightmap sum, cubes are in the 15–40 range, and every column passes the visibility check.
  - Memory Calc: the expression is valid and the result is an integer of 0 or more.
  - Grid Math: at least one solution exists and the target is not 0.
  - Picture Select: the match count is correct and order values have a ratio of at least 3×.
  - Spot the Difference: the target appears exactly once.
  - Tetris: the canonical solution replays to a win.
  - Jumper: the obstacle spacing is survivable.
  - Ice Cold Beer: a path exists.
- **Simulation tests**:
  - Stacker trimming and width transitions.
  - The projectile hits when given the known-correct angle and power.
  - The ball rolls downhill.
  - An asteroid collision ends the game.
- **RunSession tests**: time bank arithmetic, no repeats from the bag, game over at zero.

---

## 7. Decisions (resolved questions)

| Topic | Decision |
|---|---|
| Failing a mini game | **Time penalty (−3s), no time reward, score unchanged, move to the next game.** The run only ends when the bank hits 0. |
| Timer | Start at **60s**. Win reward of **+5s to +8s** per game (longer games give more). The clock runs the whole time. A short 0.6s interstitial between games is the only pause. |
| Ready beat | Each game is shown frozen for 0.8s with a "Ready…" badge before it starts, with the clock paused. Added after testing showed fast games such as Aim Trainer could fail before the headline was readable. |
| Instructions | No tutorials. Each game shows a short headline at the top ("Count the cubes", "Memorize this", "Fit the blocks", "Don't get hit"). |
| Cube Count | Hidden cubes are inferred: every cube is supported from below. Still uses Confirm, because a count like "2" is a prefix of "23". |
| Memory sequence | Not math. Tokens are `0–9` plus **one** shape symbol (▲ triangle) used as a separator; four shapes made it much harder. The NumberPad gets a single shape key left of 0. **Auto-succeeds** the moment the correct sequence is entered. If the last token is entered and the sequence is wrong, it fails. Delete fixes mistakes before then. |
| Grid Math | **Auto-succeeds** when the selection sums to the target. There is no explicit failure, so the clock is the pressure. |
| Tetris | Lines clear. 3–6 pieces per puzzle. |
| Jumper | Two buttons, Jump and Duck. Duck is held. |
| Aim Trainer | Removed: it wasn't fun. |
| Target Practice | Angle and power only. No wind or obstacles. |
| Spaceship | Spring-loaded turn slider (one track width is a full turn). Made harder at every tier: more, faster, smaller asteroids; the survivability check assumes a 540°/s swipe. |
| Ice Cold Beer | The ball and bar handle the same at every tier (fixed gravity). Higher tiers only make the board harder: more holes, more of them on the direct line, narrower corridors. |
| Ice Cold Beer | Joysticks are **rate** controls, like the arcade machine: deflection sets the speed of that bar end and the stick springs back to centre. |
| Platform | iPhone, portrait only, **iOS 18+**. |
| Project | XcodeGen (`project.yml`). |
| Style | Very minimal flat UI. No sound or custom art for now. Interactions and flow come first. |
| Difficulty tiers | 4 tiers that every game moves through together as the streak grows: tier 2 at 8 wins, tier 3 at 16, tier 4 at 32. A 2s "Getting harder" splash shows on each step. Losing doesn't drop a tier, and the time reward stays flat. Each game has an explicit per-tier table in its generator. |
| Sound | Added later at the user's request: synthesised effects (no audio files), played alongside haptics, with a mute toggle on the home screen. |
| Game Center | One classic leaderboard for the best streak, submitted at game over. Sign-in at launch; everything is a no-op when signed out. |
| Style | Bumped from flat to livelier at the user's request: gradient backdrop, gradient buttons with shadows, a colour and symbol per game. |

`MiniGameContext` gains `penalize(seconds:)` so a game can take time from the bank without ending (added for Aim Trainer misses; no current game uses it).

## 8. Notes for later

Ideas from the user that aren't built yet.

**Lives mode** (doesn't exist yet). If it gets built:
- No bonuses. Games don't award `ctx.bonus`, and no bonus targets are drawn.
- **Expert difficulty:**
  - Stacker: a block that travels all the way across without being dropped is a loss, instead of bouncing back.
  - Ice Cold Beer: water rises from the bottom as a visible timer, so the player has to keep moving. The water reaching the ball is a loss.
