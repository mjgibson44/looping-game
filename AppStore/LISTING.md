# Two Thumbs Up: App Store listing draft

A draft of the text App Store Connect asks for. Character limits are Apple's. Edit freely.

## Name (30 characters max)
Two Thumbs Up

## Subtitle (30 characters max)
Mini games against the clock

## Promotional text (170 characters max, can change without a new build)
31 tiny games, one ticking clock. Take on four new challenges a day, or start a party for up to 16 friends with a 4-letter code.

## Description
Two Thumbs Up is a rush of tiny games played back to back against one clock.

You start with 60 seconds. Every game you win adds time and grows your streak. Every game you lose costs you. When the clock hits zero you're in sudden death: one more loss and the run is over.

One moment you're counting cubes or finding a path. The next you're skiing through gates, stacking blocks or swinging for the green. Every game plays once before any repeats, so you never know what's next.

• 31 mini games: puzzles, memory, reflexes and timing
• Four daily challenges, with the same games for everyone and one try at each
• Party: 2 to 16 players join with a 4-letter code, for everyone for themselves, teams, multi-duels or a last-one-standing royale
• Duel another player, best of five or tug of war
• Four solo modes: Classic or Expert, against the clock or with three lives
• Games get harder the longer you last
• Streak bonuses every five wins in a row
• Practice any game at any difficulty, or chase a high score in just one
• Game Center leaderboards for every solo mode and daily challenge
• Light and dark mode
• No ads

FREE TO PLAY, ONE PURCHASE TO UNLOCK
Start with 20 free plays, and every day tops you back up to 3. A solo run, a high score run, a duel or joining a party uses one. Daily challenges and practising a single game are always free. A single one-time purchase unlocks unlimited plays and lets you host parties. No subscription.

Duel and Party need an internet connection and Game Center.

A good run lasts about five minutes. How long can you last?

## What's New (version 1.1)
Play together, and come back every day.

• Party: 2 to 16 players join with a 4-letter code. Play everyone for themselves, in teams, in multi-duels or in a royale where the last one standing wins.
• Daily challenges: Classic, Expert, Puzzle Precision and Golden Thumb. Same games for everyone, one try a day, with leaderboards.
• Two new games, Flurry and Keep Count, for 31 in all.
• High score practice: one game, over and over, faster and faster.
• Duels connect more reliably.
• Tougher Pathfinder and Ledges at the higher tiers, and a new home screen.
• The game now has free plays and a one-time unlock. You start with 20 free plays and get topped up to 3 every day; daily challenges and practising a single game are always free.

## In-app purchase
- Product ID `com.mgibson.loopinggame.unlock`, non-consumable, Family Sharing on (Apple does not let it be turned off again). Price CA$1.49 with Canada as the base country; Apple sets the others from it (US$0.99, £0.99, €0.99, A$1.99). Created in App Store Connect on 2026-12-26 (id 6852643720).
- Display name (35 max): Unlock Two Thumbs Up
- Description (55 max): Unlimited plays and hosting parties.
- Review note: Open Solo or Multiplayer from the home screen and tap "free plays left · Unlock" to reach the purchase. Restore Purchases is on the same screen.
- It needs a screenshot of the unlock screen for review, and it must go in the same submission as version 1.1, because it is the app's first in-app purchase.

## App Review notes (version 1.1)
1. New in 1.1: Party (2 to 16 players), four daily challenges, two mini games, High score practice, and an optional one-time in-app purchase.

2. Accessing features: no account or login. Solo, Daily and Practice work on their own. Everything can be reached from the four buttons on the home screen.

3. In-app purchase: "Unlock Two Thumbs Up" (com.mgibson.loopinggame.unlock) is a non-consumable. To find it, tap Solo or Multiplayer, then the "free plays left · Unlock" line. It also appears when free plays run out and when tapping Host in Party. A new install has 20 free plays, topped up to 3 each day. Restore Purchases is on the same screen.

4. Multiplayer: Duel and Party need two devices signed in to Game Center with different accounts. For Party, one player taps Host (this needs the unlock) and shares the 4-letter code, and the other taps Join and enters it. For Duel, both pick the same format and difficulty and are paired.

5. External services: Apple Game Center gives the player's name and the leaderboards. Duel and Party messages pass between phones through our own relay server on Cloudflare, which forwards them in real time and does not store them. No ads, no analytics, no AI. There is no chat or other user-generated content; players see each other's Game Center names.

6. Regional differences: none. Regulated or third-party material: none.

## Keywords (100 characters max, comma separated, no spaces needed)
minigames,reflex,puzzle,arcade,streak,brain,quick,timer,daily,challenge,memory,duel,party,friends

## Category
Primary: Games. Subcategories: Arcade, Puzzle.

## Age rating
Expected 4+ (no violence, no user-generated content). Answer the questionnaire in App Store Connect to confirm.

## Things to check before submitting
- "No ads" is true of the code today. Remove the line if that changes.
- The listing says 31 games. Update it if games are added or removed (`MiniGameID` has 31 cases).
- The free-play numbers must match `PlayAllowance` (20 to start, topped up to 3 a day).
- The review notes say the relay stores nothing. That is true only while its saved log is off (`relay/wrangler.jsonc`), and App Privacy's "Data Not Collected" rests on the same thing.
- The privacy page must describe the relay and the purchase before 1.1 goes to review.

## Assets in this folder
- `screenshots/`: six captioned screenshots, 1320×2868 (the 6.9-inch iPhone size Apple requires). Regenerate with `swift scripts/make_store_screenshots.swift AppStore/raw AppStore/screenshots`.
- `raw/`: the uncaptioned simulator screenshots they are made from, same size. These can be uploaded as they are.
- `video/`: a draft app preview (gameplay only) and the clips it is cut from.
