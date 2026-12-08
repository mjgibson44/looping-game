# Party mode

2 to 16 players (Game Center's limit for a real-time match) play the same games at the same time
and compare scores. Home → Multiplayer → Party → Host a party or Join a party.

## The lobby

- The host gets a 4-letter code (no I or O). Everyone else types it under Join a party.
- The code picks a Game Center `playerGroup` (`PartyCode.group`), and Game Center only matches
  players in the same group, so everyone who types the code lands in one `GKMatch`. No App Store
  Connect setup is needed. The host keeps asking Game Center for more players
  (`GKMatchmaker.addPlayers`), which is what lets people arrive one at a time.
- The search never waits on Game Center for ever (`GameKitPartyConnection`): a request that has
  found nobody is made again every 45 seconds and when the app comes back to the front; a match
  whose players don't connect within 20 seconds, or that everyone has left, is given up for a fresh
  search; the players in a match are read once a second as well as when Game Center reports a
  change; and what Game Center refuses is shown on the waiting screen and the host's lobby
  (`PartySession.linkTrouble`) and logged (subsystem `com.mgibson.loopinggame`, category `party`).
- The host picks the format, the length and (free-for-all) Head start, and presses Start. Players
  can switch team; the host can deal the teams again.

## A match

- **Formats:** Everyone for themselves, Teams (Team Left and Team Right, dealt by solo best in a
  snake so both get a mix of skill), Multi-duel, Royale or Royale duos (their own sections below).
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

## Multi-duel

A third format: teams of two, each with health, that duel each other until one team is left
(`PartyDuels.swift`: `DuelsRules`, `DuelsState`).

- **Teams:** 4 to 16 players in teams of two (Team A, Team B...), dealt by solo best with the
  strongest beside the weakest. Switch team moves a player to the next team with a place free, or
  to a new one. A match needs at least two teams and every team full.
- **Warmup:** 6 games that everyone plays. Each player starts at the tier their solo best gives
  (`PartyRules.startTier`), moves up a tier on a win and down one on a loss, and plays the rest of
  the match at the tier they end on. That is the handicap: a level is as hard for a strong player
  as for a new one.
- **Rounds:** the teams still in are paired at random (the same on every phone, from the match's
  seed), never against the team they have just played while there is another way to pair them.
  With an odd number of teams, the one that has sat out least sits the round out. Each pair plays
  a best of 3 games; every duel plays the same game at the same time.
- **A game** goes to the team with more players who beat the level. Level on players, the team
  with more points for the game takes it; level on that too, nobody does. A duel that is 2–0 after
  two games is over, and its teams watch any third game.
- **Damage:** losing a duel 2–1 costs 10 health, losing it without taking a game costs 15. A duel
  that ends level goes to the points scored over its games; dead level hurts nobody. The lobby's
  length setting picks the health: 60, 100 or 150.
- **The end:** a team with no health is out and watches. The last team standing wins. A match
  stops after 40 rounds at the latest, to the team with the most health.
- **Screens:** while a game is on, everyone who has finished sees who is still playing but not how
  anyone did. Once all are in, the names turn green or red one at a time, then the verdict. After a
  round's last game (and after the warmup) every team's health is shown, with the damage the round
  did and who plays whom next.
- **Agreeing on the results:** who meets whom next depends on the results, so in Multi-duel the
  host closes each game by sending the results it has with the scoreboard message, and every phone
  takes those in place of its own (`PartyTable.seal`). A result that arrives after that counts on
  no phone. A new host carries on the same way.

## Royale and Royale duos

Everyone plays the same games at the same tier, and the bottom of the table keeps going out until
one is left (`PartyRoyale.swift`: `RoyaleRules`, `RoyaleState`).

- **Rounds:** a round is 3 games (the lobby's length setting makes it 2, 3 or 4). Round 1 is tier
  1 and each round is a tier harder, up to tier 6.
- **The cut:** after a round the bottom 2 players on that round's points go out; in duos, the
  bottom team (both players' points added up). Every round starts level, so an early lead doesn't
  carry over. A tie goes to the points over the whole match, then to the quicker. The cut always
  leaves a winner: with 3 players left, 2 go out; with 2, 1.
- **Duos:** teams of two dealt and switched as in Multi-duel; every team must be full. A missing
  partner scores nothing.
- A player who is out watches the rest. A player who isn't there for a game scores nothing in it.
- **Screens:** between games the round's table fills in as players finish, with a line above the
  places that go out. After a round's last game the table holds for a moment, then the bottom of
  it turns red.
- The results are sealed by the host game by game, as in Multi-duel.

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

- that Game Center puts everyone with the same code in one match, and how long that takes (the
  first try with two phones on build 130, 2026-12-07, never got past "Looking for party" on the
  joining phone; the search upkeep above was added after it and is itself untested on phones);
- that a match of 8 or more stays connected;
- that a player Game Center dropped (it drops a phone whose app is in the background) can get back
  into the same match with Rejoin. Game Center has no call for rejoining a match of more than two,
  so this leans on the host still asking for players. If it doesn't work, that player waits for the
  lobby and the next match.

## Trying it

`-partyBots 5` opens a lobby with five bots (add `-partyFormat duels`, `royale` or `royaleDuos` for the other formats). Each bot is a real `PartySession` on an in-memory
party, so everything but the playing is the real code.

## The Game Center test (temporary)

Build 131 still never paired two phones for a party, while a Duel between the same two phones
paired. A Duel asks Game Center for exactly 2 players; a party asks for 2 to 16 in a group made
from the code. To find which request shapes Game Center pairs, the Multiplayer menu has a
temporary "Game Center test" row (`PartyLab`, `PartyLabView`). Started on two phones, it tries ten
request shapes one after another, each in its own slot of the wall clock so the phones stay in
step, and lists what each came to. It ships in TestFlight builds only: take the row and both files
out again before the app goes to App Review.
