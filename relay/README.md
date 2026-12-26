# Two Thumbs Up relay

Passes Party and Duel messages between phones. Game Center's own connection between two phones
fails on some Wi-Fi networks (see `docs/PARTY_MODE.md`), so the app opens a WebSocket to this
server and the server hands each message to the other phones in the room. It keeps nothing and
knows none of the rules: those are in the app (`LoopingGame/Core/Party`, `LoopingGame/Core/Duel`),
and the app's side of the connection is `LoopingGame/Core/Relay`.

The protocol is described at the top of `server.js`.

## Run and test

    npm install
    npm test        # starts the relay on a free port and plays phones against it
    npm start       # listens on $PORT, or 8080

`GET /health` says how many rooms and sockets are open. Every join, leave and pairing is one line
of JSON on standard output, with players as six letters of a hash, never their Game Center id.

To play against a relay on a Mac, start it and launch a Debug build with
`-relay ws://<the Mac's address>:8080`. The app's live tests (`RelayLiveTests`) run when xcodebuild
is given `TEST_RUNNER_RELAY=ws://127.0.0.1:8080`.

## What it will and will not do

- A party room is made when its first player joins and goes when its last one leaves. It holds
  16 players; a seventeenth is told it is full.
- A duel group pairs the first two players who ask, and the one who waited is the host.
- A phone that stops answering pings (5 seconds apart) is dropped, and the others are told.
- A socket may send 240 frames at once and 60 a second after that, and a frame may be 256 KB.
- Rooms live in this process's memory, so there is one instance, and a restart empties every
  room. The phones connect again by themselves within a second or two and the app brings
  everyone up to date (`PartySession.catchUp`); a duel in progress ends.
- Nobody's identity is checked: a phone says who it is. That is enough for games among friends
  who share a 4-letter code, and no more.
