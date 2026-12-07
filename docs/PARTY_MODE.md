# Party mode

2 to 16 players (Game Center's limit for a real-time match) play the same games at the same time
and compare scores. Home → Multiplayer → Party → Host a party or Join a party.

## The lobby

- The host gets a 4-letter code (no I or O). Everyone else types it under Join a party.
- The code picks a Game Center `playerGroup` (`PartyCode.group`), and Game Center only matches
  players in the same group, so everyone who types the code lands in one `GKMatch`. No App Store
  Connect setup is needed. The host keeps asking Game Center for more players
  (`GKMatchmaker.addPlayers`), which is what lets people arrive one at a time.
- The host picks the format, the length and (free-for-all) Head start, and presses Start. Players
  can switch team; the host can deal the teams again.

## A match

- **Formats:** Everyone for themselves, or Teams (Team Left and Team Right, dealt by solo best in a
  snake so both get a mix of skill).
- **Length:** Quick 9, Standard 15 or Long 21 games. The tier starts at 1 and climbs a step every
  2, 3 or 4 games, to tier 5 (tier 6 for Long).
- Every phone draws the same games and layouts from the match's seed (`PartyPlan`). Each game is
  shown frozen for the same Ready beat as a solo run and then starts on every phone at once.
- A game is scored 0 to 100 like a Points duel (`PointsScoring`, `docs/DUEL_SCORING.md`). The last
  third of the match counts double. A game ends as a loss 5 seconds after the time a win would
  have to beat, so nobody holds the party up.
- **Teams:** each game adds the average of the team's members who played it, so uneven teams are
  fair and a missing player costs nothing. Level at the end: up to 3 sudden death games at tier 6,
  then the quicker team.
- **Head start** (free-for-all, host's choice): each player starts at a tier set by their solo best
  (`PartyRules.startTier`), moves up a tier on a win and down one on a loss, and scores more at
  harder tiers (×1 at tier 1 to ×2 at tier 6).
- The scoreboard comes up the moment you finish a game and fills in as the others finish theirs,
  with "Playing" beside anyone still on it. It shows the top three, you and the players either side
  of you.
- The menu (top right) has Resume and Leave party for everyone, and Restart match and Back to lobby
  for the host. Leaving, restarting and ending a match ask first. The match never pauses.

## When things go wrong

- **Switching apps:** the game on screen ends with what was scored, the player is marked Away, and
  they are back in from the next game. Their score is kept.
- **The host leaves, switches apps or drops:** the earliest joiner still there becomes the host. A
  host that goes on purpose hands over straight away; a host that goes silent is replaced after 5
  seconds, and if the next in line has gone too, the one after takes over 2 seconds later.
- **Dropped connection:** the player sees Connection lost with a Rejoin button, which looks for the
  party's code again. Their results are sent again once they are back.
- **Closed app:** the Multiplayer menu offers "Rejoin party CODE" for 20 minutes.
- **Too few players left:** the match waits 20 seconds on the scoreboard, then goes back to the
  lobby.

Each phone hears every result directly and keeps its own table, so the scores never depend on one
phone. The host only keeps the roster and the clock.

## Not proven yet

The lobby, a whole match, the host handover and rejoining are tested in memory
(`LoopingGameTests/PartyTests.swift`) and can be tried with bots (`-partyBots <n>`, or the debug
toggle under Party). What only real phones can show:

- that Game Center puts everyone with the same code in one match, and how long that takes;
- that a match of 8 or more stays connected;
- that a player Game Center dropped (it drops a phone whose app is in the background) can get back
  into the same match with Rejoin. Game Center has no call for rejoining a match of more than two,
  so this leans on the host still asking for players. If it doesn't work, that player waits for the
  lobby and the next match.

## Trying it

`-partyBots 5` opens a lobby with five bots. Each bot is a real `PartySession` on an in-memory
party, so everything but the playing is the real code.
