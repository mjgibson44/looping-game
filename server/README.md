# Party server

Lets phones in a party reach each other by its 4-letter code, on iPhone and Android alike. It is a
[Cloudflare Worker](https://developers.cloudflare.com/workers/) with one
[Durable Object](https://developers.cloudflare.com/durable-objects/), `PartyRoom`, for each party.

**This is a prototype.** It isn't deployed anywhere and neither app connects to it yet: iPhone
parties still go over Game Center (`docs/PARTY_MODE.md`).

The server passes messages on and says who is connected. It knows nothing about the game: the phones
still decide who hosts, what is played and who wins, as they do over Game Center. So a change to a
game or to party mode's rules needs no change here.

## Run it

Needs Node 22.19 or newer. No Cloudflare account is needed for any of this.

```sh
cd server
npm ci
npm run dev      # a local server on http://localhost:5173
npm run smoke    # in another terminal: plays a small party against it
npm test         # the tests, in Cloudflare's own runtime
npm run check    # formatting, lint and types
```

GitHub runs all of these on every pull request (`.github/workflows/server.yml`).

| File                   | What it holds                                                                      |
| ---------------------- | ---------------------------------------------------------------------------------- |
| `src/index.ts`         | The addresses below, and the limits on each caller                                 |
| `src/room.ts`          | `PartyRoom`: joining, passing messages on, noticing who has gone, ending the party |
| `src/protocol.ts`      | The frames, limits and close codes                                                 |
| `src/code.ts`          | Party codes                                                                        |
| `cloudflare.config.ts` | The Worker's settings                                                              |

## How a phone uses it

**1. The host asks for a code.** `version` is `PartyRules.protocolVersion`.

```
POST /v1/parties            {"version": 4}
201                         {"code": "KXTR"}
```

**2. Everyone, the host too, connects** with a WebSocket:

```
GET /v1/parties/KXTR/socket?player=<id>&version=4
Authorization: Bearer <key>
```

- `player`: the phone's ID, 1 to 64 letters, digits or `_ . : -`. The other players see it.
- `key`: the phone's secret, 16 to 128 characters. The others never see it. The first phone to use an
  ID in a party sets its key, so nobody else can take that player's place. The server keeps a hash.

The app should make both at random once and keep them, so that a phone that reconnects is the same
player.

**3. They talk** in JSON text frames.

| From the phone                           |                                            |
| ---------------------------------------- | ------------------------------------------ |
| `{"type":"send","to":null,"body":"…"}`   | To everyone else                           |
| `{"type":"send","to":"<id>","body":"…"}` | To one player. Dropped if they aren't here |
| `ping` (just that text)                  | Every 2 seconds. The server answers `pong` |

| From the server                               |                                                                    |
| --------------------------------------------- | ------------------------------------------------------------------ |
| `{"type":"welcome","peers":["<id>"]}`         | First: who else is here                                            |
| `{"type":"peers","peers":["<id>"]}`           | Who else is here now, whenever that changes                        |
| `{"type":"message","from":"<id>","body":"…"}` | A message. The server fills in `from`                              |
| `{"type":"refused","reason":"…"}`             | Not let in: `unknown` code, other `version`, `full`, or ID `taken` |

**`body` is a string** holding the app's own message (a `PartyMessage` as JSON). Don't send it as a
nested object: a match's seed is a 64-bit number, and JavaScript would round it.

| Close code | Meaning                                           | What the app should do                       |
| ---------- | ------------------------------------------------- | -------------------------------------------- |
| 4000       | Sent something that isn't a frame, or over 256 KB | A bug: don't retry                           |
| 4001       | The same player connected again                   | Nothing: the new line has taken over         |
| 4002       | Silent for 8 seconds                              | Reconnect                                    |
| 4003       | Too many messages (120 at once, then 30 a second) | A bug: don't retry                           |
| 4004       | Refused                                           | Show the reason                              |
| Any other  | The line dropped, or the server was updated       | Reconnect, waiting a little longer each time |

Ignore frames whose `type` you don't know, so the server can gain new ones.

## How long things last

- A party that empties keeps its code for 20 minutes (`PartyStore.rejoinWindow`), then ends.
- A phone that loses its signal is dropped after 8 seconds, once another phone sends something. The
  host sends a beat every second, so that is soon.
- An address can make 10 parties and join 60 times a minute. These limits are approximate.

## Connecting the iPhone app

It would be another `PartyConnection`, beside `GameKitPartyConnection` and
`LoopbackPartyConnection`. `PartySession` shouldn't need to change.

| `PartyConnection`      | Here                                                                           |
| ---------------------- | ------------------------------------------------------------------------------ |
| `localID`, `localName` | The phone's own ID, and a name the player picks (Game Center gives both today) |
| `status`               | `connected` from `welcome` on, `searching` while reconnecting                  |
| `peers`                | The latest `welcome` or `peers`                                                |
| `trouble`              | The words for a `refused`                                                      |
| `send`                 | A `send` frame                                                                 |
| `setOpen`              | Nothing to do: anyone with the code can join until the party is full           |

The host's code comes from the server, so `PartyRoom` in the app has to ask for one before it makes
the session. Today the phone makes it up.

## Before it goes live

- Create a Cloudflare account for the project, and choose an address the apps will always use, set as
  `domains` in `cloudflare.config.ts`. An installed app keeps the address it shipped with.
- `npm run deploy` puts the server live. `npx cf deploy --dry-run` only checks that it builds.
- Review both apps' privacy answers. IDs, and names inside messages, pass through the server. It
  stores IDs and hashed keys until the party ends, never messages.
- Names reach other players unchecked. That is fine between friends with a code; matching strangers
  would need a filter.
- The phones report their own scores, so they can be faked, as they can over Game Center.
