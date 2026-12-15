# Points duel: score by margin

Both players play the same games with the same seeds, and each game scores **up to 100 points** by
how well it was played, so fixed-length games still separate players. Code: `PointsScoring`
(`Core/Duel/PointsScoring.swift`) and each game's `quality`, reported with `ctx.score` when
`ctx.rules.scored` is on.

## Match

- **Best of 5 rounds.** Each round is 5 games, the same for both players.
- **The higher round total wins the round.** If totals tie, the quicker total time wins; an exact tie
  replays the round with new games.
- **Tier:** the difficulty's start tier for round 1, one step up each round (capped at 6).
- **Top bar:** both players' round points, games played (dots) and rounds won (pips), live.
- A game that runs 40s counts as a loss, so a stuck puzzle can't stall the duel.
- No bonuses (there's no time bank); bonus targets are hidden, as in Lives.

## Points per game

- **A win scores 50–100**: 50 for winning plus up to 50 for quality.
- **A loss scores 0–30**: partial credit for progress, where the game reports it, so any win beats any loss.
- **Speed** is full marks at or under 35% of the game's reward at that tier, falling to none at the reward.

| Game | Quality on a win | Loss credit |
|---|---|---|
| Baseball | Always 3 pitches: average of `1 − |timing|` per pitch (a foul or strike is 0). Win if any pitch went fair. A dashed guide marks the middle. | 0 |
| Beat Tap | How early each note was tapped: 1 the moment it shows, 0 at the last moment it can be hit | Notes hit |
| Block Fit | Pieces in the intended solution ÷ pieces used | Lines cleared ÷ needed |
| Bricks | Bricks broken ÷ total | Same |
| Oh Deer | 1 for braking within half the reaction window, 0 at the last moment | 0 |
| Flutter | Average closeness to each gap's centre (a dot marks it) | Gates passed |
| Inner Clock | 1 dead on, 0 at the edge of the window | 0 |
| Keep Count | Average over the taps: 1 dead on the beat, 0 at the edge of the window | Half the taps that landed |
| Island Golf | Distance to the pin, 1 when holed, 0 at the green's edge | 0 |
| Pathfinder | Half speed, half moves: 1 at par, 0 at the move limit | 0 |
| Slalom | Average closeness to each gate's centre (a dot marks it) | Gates passed |
| Spaceship Defense | Average closeness of each asteroid to the ship when destroyed: closer scores more (`SpaceshipDefenseModel.closerScoresMore` flips it) | Asteroids destroyed |
| Stacker | Average kept ÷ dropped width per row | Rows stacked |
| Target Practice | Half shots used (1st arrow 1, 2nd ⅔, 3rd ⅓), half accuracy (1 at the board's centre; a line marks it) | 0 |
| Cube Count, Echo, Grid Math, Grid Memory, Ice Cold Beer, Memory Sequence, Number Order, Piano, Picture Select, Road Crossing, Sandwich, Spot the Match, Unscramble | Speed | 0 |

**Left out:** Flash Count, Jumper and Ledges (every win would score about the same).

## Known quirks

- **Stacker** blocks are one cell wide from tier 4, so every win there is full marks.
- **Baseball** at high tiers: even perfect timing lands at about 0.6–0.95 because a fast pitch crosses
  the window in very few frames. Both players face the same pitches, so it's fair, but noisy.
