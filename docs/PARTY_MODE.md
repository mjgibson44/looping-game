# Party mode

2 to 16 players (Game Center's limit for a real-time match) play the same games at the same time
and compare scores. Home → Multiplayer → Party → Host a party or Join a party.

## The lobby

- The host gets a 4-letter code (no I or O). Everyone else types it under Join a party.
- The code picks a Game Center `playerGroup` (`PartyCode.group`), and Game Center only matches
  players in the same group. No App Store Connect setup is needed.
- A party is **not** one Game Center match. Game Center takes longer to make a match the more
  players it has room for: measured between two phones (build 132), about 6 seconds for a match of
  exactly 2, 11 for 2 to 4, 20 for 2 to 8 and 40 for 2 to 16. So every link in a party is a match
  of exactly two (`GameKitPartyConnection`): the phone taking players in (the host) asks in one
  role and a phone looking for the party in the other (`playerAttributes`), so Game Center only
  ever pairs a guest with a host, and the host asks again after every pairing. A guest is in
  about 6 seconds after typing the code; guests who arrive together are let in one after another.
- The links make a tree, as a rule every guest linked to the host, and a phone that hears a
  message for someone else passes it on (`PartyRouter`, wire format `PartyWire`). To the session
  it looks as if every phone reaches every other.
- Nothing waits on Game Center for ever: a request that has found nobody is made again every 45
  seconds and when the app comes back to the front; a matched player who doesn't connect within 15
  seconds is given up; every link carries a line a second and one that is silent for 4 seconds
  is taken for dead; and what Game Center refuses is shown on the waiting screen and the host's
  lobby (`PartySession.linkTrouble`) and logged (subsystem `com.mgibson.loopinggame`, category
  `party`).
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
  (`PartyRules.startTier`) and moves up a tier on a win and down one on a loss. The tier only
  evens players out: a game scores the same points at any tier.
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
- **Cut off (over Game Center):** every guest's line runs to the host's phone, so when that phone
  goes (the app is closed, or it switches apps for more than a few seconds) every guest is cut off
  at once. A phone with no line left looks for the party again by itself ("Reconnecting"); the
  game on screen carries on, and once it is back in it says hello afresh and sends its results
  again. A host that leaves or switches apps names the next host first, and that phone starts
  taking players in straight away, so the others find it in about 6 seconds each. If nobody was
  named (the host's phone died), the players take the party over in joining order: the first
  after looking for 8 seconds plus 6 for every other player (so a host that is still there has
  let everyone back in first), each later one 45 seconds after the one before
  (`PartySession.relinkTick`). Two phones taking over at once would split the party, which is
  what the waits are for.
- **Game Center refuses the search ("the match request is invalid", error 13):** seen on one
  player's phone on 2026-12-14. Game Center takes one request at a time from a phone and refuses
  a new one while it still counts an earlier one as out. So the connection takes back any request
  before its first, never asks within a second and a half of a cancel, and takes a refused
  request back before asking again; the refusal is only shown if it happens three times running.
  Not proven on phones that this is the whole cause.
- **Cut off (over the relay):** every phone has its own line to the relay, so one phone can be
  cut off alone, the host included. See "The relay" below.
- **Dropped connection:** in the in-memory party of the tests and bots a line can fail outright:
  the player sees Connection lost with a Rejoin button, which looks for the party's code again.
- **Closed app:** the Multiplayer menu offers "Rejoin party CODE" for 20 minutes.
- **Too few players left:** the match waits 20 seconds on the scoreboard, then goes back to the
  lobby.

Each phone keeps its own table of everyone's results, so the scores never depend on one phone. The
host keeps the roster and the clock and, over Game Center, carries the messages.

## Not proven yet

The lobby, a whole match, the host handover and rejoining are tested in memory
(`LoopingGameTests/PartyTests.swift`) and can be tried with bots (`-partyBots <n>`, or the debug
toggle under Party). What only real phones can show:

- the party of links itself. Builds 130 and 131 asked for one match of 2 to 16 and never paired
  two phones in the time anyone waited. The pieces the links are made of are measured (build 132's
  Game Center test, two phones): a match of exactly two pairs in about 6 seconds, the host and
  guest roles pair, and a phone can hold two matches at once. Not yet seen on phones: a party of
  three or more, that two guests are never paired with each other, how many links one host's
  phone holds steadily (a developer forum report says trouble starts past 7 to 10), and the
  take-over after the host's phone goes;
- that a phone that was cut off gets back in by itself in a few seconds.

## Trying it

`-partyBots 5` opens a lobby with five bots (add `-partyFormat duels`, `royale` or `royaleDuos` for the other formats). Each bot is a real `PartySession` on an in-memory
party, so everything but the playing is the real code.

## The relay

Game Center's own connection between phones fails on some Wi-Fi networks (see the journal section
below for what was measured), and the app cannot choose another. So from build 141 a party and a
duel run over a small server of our own, the relay (`relay/` in this repository, with its own
README and tests; `Relay.isOn` switches the app back to Game Center's connection while the relay
is being proven). It runs on Cloudflare Workers, where each party room and each duel group is one
Durable Object. Game Center still says who the player is and keeps the leaderboards.

- Every phone opens one WebSocket to the relay (`RelaySocket`), an ordinary secure connection
  that goes wherever the web does. The relay hands what a phone sends to the others in its room,
  and understands none of it.
- **Party** (`RelayPartyConnection`): the room is named after the code and the party protocol's
  version. It is there as soon as a phone is in it, so nothing is looked for: the host is in at
  once and a guest sees who else is. A guest alone in a room for 5 seconds is told nobody else is
  in that party yet.
- **Duel** (`RelayDuelMatchmaker`, `RelayDuelConnection`): the relay pairs the first two phones
  that ask in the same group (the format and difficulty), the one that waited is the host, and
  the same socket carries the duel.
- **A dropped line:** the phone pings the relay every 3 seconds and takes 9 seconds of silence
  for a dead line; the relay drops a phone it has not heard from for 10 seconds and tells the
  others. (Cloudflare answers the ping itself, without waking the room, so the ping must be
  spelled exactly as `relay/src/protocol.js` has it.)
  A party's socket is opened again by itself (after half a second, then 1, 2, 4 and every 5).
  Meanwhile that phone has nobody in reach, exactly as a phone cut off over Game Center, so it
  says hello afresh when it is back; and the others are told it left and joined. Every phone
  sends a player who comes into reach its results of the match again, and a host whose own line
  dropped sends everyone the party and the match as they stand (`PartySession.catchUp`), since
  nothing sent while a line was down arrived. A host gets 3 seconds to come back before the next
  in line takes over (`PartyConfig.overRelay`). A duel whose line drops is over.
- **The relay is deployed again:** every socket is closed, every phone connects again within a
  second or two and the party carries on from what the phones hold. A duel ends.
- **The day's allowance runs out** (Cloudflare's free plan, see `relay/README.md`): no phone can
  connect until midnight UTC, and the app says it cannot reach the game server.
- Not built: carrying on through a dropped line without anyone noticing (the relay would have to
  keep each phone's place and what it missed for a few seconds). The relay's log shows how often
  lines drop in real play, which says whether that is worth building.
- Not proven: any of it between phones. The relay has its own tests (`npm test` in `relay/`, which
  runs it on the machine) and a check of the deployed one (`npm run smoke`), the session's part is
  tested in memory, and `RelayLiveTests` plays two connections over a real relay when the tests
  are given its address.

## The connection journal (temporary)

Build 136 still left a second phone waiting for ever, with both phones on the same build and no
error shown, and reading the code did not say why. From build 137 the connection keeps a journal
(`PartyConnection.journal` and `standing`, `GameKitPartyConnection.note`): every request, match,
link, drop and refusal with the time of day, plus the session's hellos and rosters. `PartyJournal`
in `PartyView` shows it under the waiting screen's Cancel button and under the code in the lobby,
so one screenshot from each phone says where joining stops. Take `PartyJournal` and its two uses
out before the app goes to App Review (the journal itself can stay for the logs).

Build 137 also has the host leave a new link alone for 6 seconds before it asks Game Center for
the next player (`nextPlayerGap`), as the two-phone test did; whether asking at once breaks the
link just made is a guess, not a finding.

Build 137's journals showed Game Center pairing the two phones in about 4 seconds and the link
between them then dropping after 2 seconds or never coming up, and a Duel between the same phones
failed the same way, even as the first match after a fresh launch. So the fault is below the party
code. Build 138 adds, all temporary and all in `Core/Engine/LinkCheck.swift`:

- `NetCheck`: the iOS version, the network interfaces in use (Wi-Fi, cellular, a VPN), and whether
  iOS lets the app reach the local network. It publishes a Bonjour service and looks for it (the
  `NSBonjourServices` entry in `Config/LoopingGame-Info.plist` is only for this); the Multiplayer
  menu starts it, so iOS asks there and not during a search. Its two lines head both journals.
- `LinkJournal.duel` and `DuelJournal` in `DuelSetupView`: the same kind of journal for Duel's
  search and link, under the Duel menu.
- `NSLocalNetworkUsageDescription` in the Info.plist. The app had none. Whether Game Center's
  matches need the local network permission is a guess (Apple's TN3179 says an app's own traffic
  to local addresses does, and does not mention GameKit); if the journals show it does, this key
  stays and the rest goes.

Build 138's journals, from a phone on iOS 27.3 with the local network allowed and no VPN: every
match, Party and Duel alike, was paired and 2 seconds later failed with
`GameCenterFoundation.FastSyncTransportError 4`, and the matched player never connected. So the
local network was not it. In the iOS 27.0 simulator's copy of that private framework, case 4 of
that error is `groupSessionInvalidated`: "FastSync" is a match transport that runs over a
SharePlay group session (GroupActivities), and the framework checks for the Group Activities
entitlement, `com.apple.developer.group-session`, beside the Game Center one. The app did not
have it. A developer on Apple's forum (thread 743961) had real-time matches stop working and
fixed it by adding that entitlement, which Apple's real-time sample has. Build 139 adds it to
`LoopingGame.entitlements` (the App ID needs the Group Activities capability, which automatic
signing switches on). Whether that is the whole fix is not known until two phones connect.

Build 139 failed the same way, so the entitlement is not what the transport checks (Apple's
code agrees: it is consulted only for Game Center's SharePlay feature). Build 140 put the error's
full text on screen: "GroupSessionInvalidated: Game[...] session[...] changed to invalidated
state., connectionError". With that build, two phones on 2026-12-26:

- both on mobile data: Duel and Party connected (the first time Party ever did between phones);
- a phone on the tester's home Wi-Fi: failed every time, also against a phone on mobile data,
  where the two linked and swapped hello and roster before the Wi-Fi phone lost the session a
  second later (FaceTime works on that Wi-Fi);
- a phone on the other's Personal Hotspot: about half the tries connected.

The error always came 2 to 3 seconds after the match was made, and a link that outlived that
stayed up. So Game Center's connection fails while it is set up on some networks, the app cannot
pick another transport (the choice comes from Apple's server), and how common such networks are
is not known: one home network and one hotspot are all the evidence. Developers reported the
same kind of thing of the old transport (Apple forum thread 25872, 2015).

What the app does about it, from build 141:

- Duel (`DuelMatchmaker.findOpponent`) tries up to 4 matches, gives a match up as soon as it
  says it failed, and holds a new link for 6 seconds after the match before the duel starts on
  it (the connection keeps what arrives meanwhile), so a link that is about to fail costs a
  retry and not a duel that ends as it begins. When every try fails it suggests mobile data.
- Party asks again at once when a pending match says it failed, where it used to wait out the
  15 seconds, and after two failed links in a row shows `GameKitPartyConnection.wifiHint`.

Before App Review, take out `LinkCheck.swift`, `DuelJournal`, the `LinkJournal` lines in
`DuelConnection.swift`, `NetCheck.shared.start()` in `MultiplayerView` and the `NSBonjourServices`
entry, with `PartyJournal`.

## How the pairing times were measured

Build 131 still never paired two phones for a party, while a Duel between the same two phones
paired. A Duel asks Game Center for exactly 2 players; a party then asked for 2 to 16 in a group
made from the code. Build 132 carried a "Game Center test" row in the Multiplayer menu
(`PartyLab`, `PartyLabView`, commit 0153327, taken out again since): started on two phones, it
tried ten request shapes one after another, each in its own slot of the wall clock so the phones
stayed in step, and listed what each came to. Bring it back from that commit if Game Center needs
measuring again, and take it out before the app goes to App Review.
