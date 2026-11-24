# Two Thumbs Up: App Store listing draft

A draft of the text App Store Connect asks for. Character limits are Apple's. Edit freely.

## Name (30 characters max)
Two Thumbs Up

## Subtitle (30 characters max)
Mini games against the clock

## Promotional text (170 characters max, can change without a new build)
29 tiny games, one ticking clock. Win to add time, lose and it drains. How long can you keep your streak alive?

## Description
Two Thumbs Up is a rush of tiny games played back to back against one clock.

You start with 60 seconds. Every game you win adds time and grows your streak. Every game you lose costs you. When the clock hits zero you're in sudden death: one more loss and the run is over.

One moment you're counting cubes or finding a path. The next you're skiing through gates, stacking blocks or swinging for the green. Every game plays once before any repeats, so you never know what's next.

• 29 mini games: puzzles, memory, reflexes and timing
• Four ways to play: Classic or Expert, against the clock or with three lives
• Games get harder the longer you last, through six tiers
• Streak bonuses every five wins in a row
• Duel another player over Game Center
• Game Center leaderboards for every mode
• Practice any game at any difficulty
• Light and dark mode
• No ads

A good run lasts about five minutes. How long can you last?

## Keywords (100 characters max, comma separated, no spaces needed)
mini games,minigames,reflex,puzzle,arcade,streak,brain,quick,timer,challenge,memory,duel,casual

## Category
Primary: Games. Subcategories: Arcade, Puzzle.

## Age rating
Expected 4+ (no violence, no user-generated content, no purchases). Answer the questionnaire in App Store Connect to confirm.

## Things to check before submitting
- "No ads" and "no purchases" are true of the code today. Remove those lines if that changes.
- The description says 29 games. Update it if games are added or removed (`MiniGameID` has 29 cases).
- The App Store name is set to "Two Thumbs Up". The description on App Store Connect still says Tiny Trials: update it from this file.
- The version is 1.0 in `project.yml`.
- Apple needs a support URL and a privacy policy URL for the listing.

## Assets in this folder
- `screenshots/`: six captioned screenshots, 1320×2868 (the 6.9-inch iPhone size Apple requires). Regenerate with `swift scripts/make_store_screenshots.swift AppStore/raw AppStore/screenshots`.
- `raw/`: the uncaptioned simulator screenshots they are made from, same size. These can be uploaded as they are.
- `video/`: a draft app preview (gameplay only) and the clips it is cut from.
