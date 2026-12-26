# Two Thumbs Up relay

Passes Party and Duel messages between phones. Game Center's own connection between two phones
fails on some Wi-Fi networks (see `docs/PARTY_MODE.md`), so the app opens a WebSocket to this
server and the server hands each message to the other phones in the room. It keeps nothing and
knows none of the rules: those are in the app (`LoopingGame/Core/Party`, `LoopingGame/Core/Duel`),
and the app's side of the connection is `LoopingGame/Core/Relay`.

It runs on Cloudflare Workers. Each party room and each duel group is one Durable Object, found
by its name, so every phone in a room reaches the same object. The protocol is described at the
top of `src/index.js`, and what the app and the relay must agree on (the ping's spelling, the
close codes, the limits) is in `src/protocol.js`.

## Run and test

    npm install
    npm test          # starts the relay on this machine (wrangler dev) and plays phones against it
    npm run dev       # the relay on this machine, at ws://localhost:8787

Neither needs a Cloudflare account. To play against a relay on a Mac, start it with
`npx wrangler dev --ip 0.0.0.0` and launch a Debug build with `-relay ws://<the Mac's address>:8787`.
The app's live tests (`RelayLiveTests`) run when xcodebuild is given
`TEST_RUNNER_RELAY=<a relay's address>`, local or deployed.

## Deploy

    npx wrangler login      # once on a machine: opens Cloudflare in the browser
    npm run deploy          # prints the address, https://two-thumbs-up-relay.<subdomain>.workers.dev
    npm run smoke -- wss://two-thumbs-up-relay.<subdomain>.workers.dev

It is deployed at `wss://two-thumbs-up-relay.mjgibson44.workers.dev`, which is what the app's
`Relay.home` holds. Builds that are out keep using the address they were built with, so it has
to stay. A deploy closes every socket:
the phones connect again by themselves within a second or two and the app brings everyone up to
date (`PartySession.catchUp`); a duel in progress ends. So deploy when few are playing.

`npm run tail` shows the log as it happens, and Cloudflare keeps a week of it (Workers Logs, in
the dashboard under the Worker's Observability tab). Every join, leave and pairing is one line of
JSON, with players as six letters of a hash, never their Game Center id. Cloudflare's own line
per request is turned off in `wrangler.jsonc`, because the address a phone opens holds its id.

## What it will and will not do

- A party room is there when its first player joins and gone when its last one leaves. It holds
  16 players; a seventeenth is told it is full.
- A duel group pairs the first two players who ask, and the one who waited is the host. Every
  duel with the same settings goes through one object, which is plenty for now and the first
  thing to split if thousands play at once.
- The app pings every 3 seconds, and Cloudflare answers for the relay without waking the room. A
  phone that has sent nothing for 10 seconds is dropped, and the others are told, within half a
  second after that.
- A socket may send 240 frames at once and 60 a second after that (pings aside), and a frame may
  be 256,000 characters.
- A room that nobody is talking in is put to sleep with its sockets open, and wakes with nothing
  in memory. Nothing that matters is kept there: who is in a room is the sockets Cloudflare holds
  for it, and what the relay knows about each one rides on the socket.
- Nobody's identity is checked: a phone says who it is. That is enough for games among friends
  who share a 4-letter code, and no more.

## What it costs

It fits Cloudflare's Workers Free plan, which allows 100,000 Durable Object requests a day. A
connection is one request, a look for silent phones is one (about 400 an hour for each room in
use), and 20 messages from phones count as one. That is room for somewhere around a hundred
hours of rooms in use a day. Past the day's allowance Cloudflare refuses connections until
midnight UTC and the app says it cannot reach the game server; the Workers Paid plan ($5 a
month) takes the limit away. Whether the pings Cloudflare answers by itself count as messages is
not stated in its pricing; if they do, a full room of 16 adds about 1,000 requests an hour.
(Figures from Cloudflare's pricing page in December 2026.)
