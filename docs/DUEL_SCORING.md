# Duel: score by margin (draft for review)

Idea 6 from the duel brainstorm. Both players play the same games with the same seeds, and each game
reports a **0–100 score** instead of just win/lose, so fixed-length games still separate players.

## The shape every game follows

- **A win scores 50–100**: 50 for winning, plus up to 50 for quality (the game's own measure below).
- **A loss scores 0–30**: partial credit for progress made before the loss, so any win beats any loss.
- **Speed**, where a game uses it, is measured against a par for that game and tier: at or under par
  is full marks, falling to none at the game's reward time.
- No bonuses (the duel has no time bank); bonus targets are simply hidden, as in Lives.

## Per game

| Game | Kind | Quality on a win (up to +50) | Partial credit on a loss (up to 30) | Fit |
|---|---|---|---|---|
| Baseball | Pitches until a hit | Swing timing (centre of the bat) and strikes left | — | Good |
| Beat Tap | Fixed length | Tap timing accuracy across all tiles (needs timing recorded) | Share of tiles hit | Good |
| Bricks | Fixed length | Share of bricks broken (clearing all is full marks) | Share of bricks broken | Good |
| Block Fit | Solve-ends | Pieces used vs the carved solution, holes left | Lines cleared of those needed | Good |
| Cube Count | One answer | Speed | — | OK |
| Echo | Memory | Speed of the playback | Share of the sequence repeated | OK |
| Flash Count | One answer | Speed of typing the count | — | **Omit**: the answer is all-or-nothing and the flash is fixed, so speed only measures typing |
| Flutter | Fixed length | How close to each gap's centre you flew | Gates passed | Good |
| Grid Math | Puzzle | Speed, and fewest cells used | — | OK |
| Grid Memory | Memory | Less study time used (tap start early), then recall speed | Tiles found | Good: "study less, score more" adds a real choice |
| Ice Cold Beer | Player-paced | Speed to the lit hole | How far up the board you got | Good |
| Island Golf | One shot | Distance from the pin (holed is full marks) | — | Great |
| Jumper | Fixed length | Nothing meaningful: a clean run is a clean run | Obstacles cleared | **Omit**: every win would score the same |
| Ledges | Fixed length | How early each edge was matched | Edges crossed | **Omit**: the measure is hard to read and doesn't feel like skill |
| Memory Sequence | Memory | Less study time used, fewer deletes, speed | Correct leading tokens | OK |
| Number Order | Puzzle | Speed | Items tapped in order | Good |
| Pathfinder | Puzzle | Moves vs par (par is full marks), then speed | — | Great |
| Piano | Memory | Speed of the playback | Notes right before the slip | OK |
| Picture Select | Puzzle | Speed | Matches found | OK |
| Road Crossing | Player-paced | Speed (fewest hops and seconds) | Rows crossed | Good |
| Sandwich | Memory | Less study time used, build speed | Layers built | OK |
| Slalom | Fixed length | How close to each gate's centre you passed | Gates passed | Good |
| Spaceship Defense | Semi-fixed | Finish time (clearing fast pulls the next wave in), shot accuracy | Asteroids destroyed | Good |
| Spot the Match | One answer | Speed | — | OK |
| Stacker | Ten drops | Cells kept (a perfect stack is full marks) | Rows stacked | Great |
| Target Practice | Up to 3 shots | Shots used, distance from the bullseye | — | Good |
| Unscramble | One answer | Speed | Letters placed | OK |

**Recommended to omit:** Flash Count, Jumper, Ledges.

## Open questions for you

1. **Round shape:** best of 5 rounds of 5 games (highest total wins the round), or one long match of
   10–15 games with a running total?
2. **Speed par:** fixed per game and tier (tuned by us), or relative (the faster player gets full
   marks and the other is scaled)? Relative is simpler and self-tuning, but only works when both have
   finished.
3. **Show the opponent's score live** after each game in the top bar, or only at the end of a round
   (so a lead isn't known while playing)?
