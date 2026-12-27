// The Two Thumbs Up relay: passes Party and Duel messages between phones.
//
// A phone opens one WebSocket and the relay hands what it sends to the other phones in the same
// room. It keeps nothing and understands none of it: a message's body is a string it passes on
// untouched (the app's own JSON, whose 64-bit seeds JavaScript could not read without loss).
// The rules of a party or a duel live in the app (LoopingGame/Core/Party and Core/Duel).
//
//   wss://host/v1/party/<room>?id=<player>              up to 16 players who share a room name
//   wss://host/v1/duel/<group>?id=<player>&name=<name>  pairs the first two players in a group
//
// Every frame is a line of JSON text.
//
//   phone to relay   {"to":"<player>","d":"..."}       to one player (a party)
//                    {"d":"..."}                       to everyone else in the room, or the opponent
//                    {"t":"ping"}
//   relay to phone   {"t":"welcome","peers":[...]}     party: in the room, and who else is
//                    {"t":"join","id":"..."}  {"t":"leave","id":"..."}
//                    {"t":"full"}                      party: the room has 16, then the socket closes
//                    {"t":"waiting"}                   duel: nobody else in the group yet
//                    {"t":"paired","side":"host"|"guest","peer":{"id":"...","name":"..."}}
//                    {"t":"leave"}                     duel: the opponent has gone
//                    {"t":"msg","from":"<player>","d":"..."}   ("from" in a party only)
//                    {"t":"pong"}
//
// A player who joins a party room they are already in (their phone lost its connection and came
// back before the relay noticed) takes their old socket's place. The others are told they left
// and joined, because whatever was sent in between never reached them and the app sends it again
// to a player who joins.
//
// On Cloudflare each party room and each duel group is one Durable Object, found by its name, so
// every phone in a room reaches the same object wherever it is. A room that nobody is talking in
// is put to sleep with its sockets left open (WebSocket hibernation), and it forgets everything
// it held in memory. So nothing is held in memory that matters: who is in a room is the sockets
// Cloudflare holds for it, and what the relay knows about a socket rides on the socket (its
// attachment).

import { DurableObject } from 'cloudflare:workers';
import { closeCodes, PING, PLAYER, PONG, ROOM, settings } from './protocol.js';

/** A socket's `readyState` while it is open. */
const OPEN = 1;

/** A player in the log: enough to follow one phone through it, without its Game Center id. */
async function short(id) {
  const digest = await crypto.subtle.digest('SHA-256', new TextEncoder().encode(id));
  return [...new Uint8Array(digest).slice(0, 3)].map((byte) => byte.toString(16).padStart(2, '0')).join('');
}

/** One line of JSON in the Worker's log. */
function log(event, fields = {}) {
  console.log(JSON.stringify({ event, ...fields }));
}

/** A WebSocket the phone gets back, and our end of it. */
function socketPair() {
  const pair = new WebSocketPair();
  return { client: pair[0], server: pair[1] };
}

function upgraded(client) {
  return new Response(null, { status: 101, webSocket: client });
}

/**
 * What a party room and a duel group share: reading frames, the limit on how fast a socket may
 * send, and dropping phones that have gone silent.
 *
 * A socket's attachment is `{ key, id, who, build, at, gone, ... }`: `at` is when it last sent a
 * frame that reached this object, and `gone` marks a socket that has been taken out, whose
 * closing must not be told twice.
 */
class Room extends DurableObject {
  constructor(ctx, env) {
    super(ctx, env);
    this.config = settings(env);
    /**
     * How much each socket may still send, by its key. Lost when the room sleeps, which takes
     * longer than a bucket takes to fill again.
     * @type {Map<string, { tokens: number, at: number }>}
     */
    this.buckets = new Map();
    // The app pings every 3 seconds. Cloudflare answers for us without waking the room, and
    // remembers when (see `heardAt`).
    this.ctx.setWebSocketAutoResponse(new WebSocketRequestResponsePair(PING, PONG));
  }

  /** What a socket carries, or null. */
  meta(ws) {
    try {
      return ws.deserializeAttachment() ?? null;
    } catch {
      return null;
    }
  }

  /** The sockets that are in: open, and not taken out by `drop`. */
  live() {
    const live = [];
    for (const ws of this.ctx.getWebSockets()) {
      const meta = this.meta(ws);
      if (meta && !meta.gone && ws.readyState === OPEN) live.push({ ws, meta });
    }
    return live;
  }

  send(ws, frame) {
    try {
      ws.send(typeof frame === 'string' ? frame : JSON.stringify(frame));
    } catch {
      // It closed a moment ago. Its closing is handled where it is heard.
    }
  }

  /** When a socket last sent anything: a ping Cloudflare answered, or a frame that reached here. */
  heardAt(ws, meta) {
    return Math.max(meta.at, this.ctx.getWebSocketAutoResponseTimestamp(ws)?.getTime() ?? 0);
  }

  /** Whether this socket may send another frame now. */
  allowed(meta) {
    const now = Date.now();
    const bucket = this.buckets.get(meta.key) ?? { tokens: this.config.burst, at: now };
    bucket.tokens = Math.min(this.config.burst, bucket.tokens + ((now - bucket.at) / 1000) * this.config.ratePerSecond);
    bucket.at = now;
    this.buckets.set(meta.key, bucket);
    if (bucket.tokens < 1) return false;
    bucket.tokens -= 1;
    return true;
  }

  /** Reads a frame and returns it, with what its socket carries, if it is a message to pass on. */
  read(ws, message) {
    const meta = this.meta(ws);
    // A socket whose place was taken says no more.
    if (!meta || meta.gone) return null;
    if (!this.allowed(meta)) {
      log('too-fast', { who: meta.who });
      this.drop(ws, { code: closeCodes.tooFast, reason: 'too fast' });
      return null;
    }
    const now = Date.now();
    if (now - meta.at >= 1000) {
      meta.at = now;
      ws.serializeAttachment(meta);
    }
    if (typeof message !== 'string' || message.length > this.config.maxFrame) return null;
    let frame;
    try {
      frame = JSON.parse(message);
    } catch {
      return null;
    }
    if (frame === null || typeof frame !== 'object') return null;
    if (frame.t === 'ping') {
      // A ping that is not spelled the way the automatic answer expects.
      this.send(ws, PONG);
      return null;
    }
    return typeof frame.d === 'string' ? { frame, meta } : null;
  }

  /**
   * Takes a socket out, once, and tells whoever should hear (`left`). `close` is the code and
   * reason to close it with; without one the phone closed it, and `code` is what it gave.
   */
  drop(ws, close = null, code = close?.code) {
    const meta = this.meta(ws);
    if (!meta || meta.gone) return;
    try {
      ws.serializeAttachment({ ...meta, gone: true });
    } catch {
      // Closed already: `live` leaves it out by its state.
    }
    try {
      ws.close(close?.code ?? 1000, close?.reason ?? 'bye');
    } catch {
      // Closed already.
    }
    this.buckets.delete(meta.key);
    this.left(ws, meta, code);
  }

  /** Overridden: `ws` has gone, tell the others. */
  left(_ws, _meta, _code) {}

  webSocketClose(ws, code) {
    this.drop(ws, null, code);
  }

  webSocketError(ws) {
    this.drop(ws, null, 1006);
  }

  /** When to look for silent phones next: when the one heard from longest ago would be one. */
  nextSweep() {
    const now = Date.now();
    let earliest = now;
    for (const { ws, meta } of this.live()) earliest = Math.min(earliest, this.heardAt(ws, meta));
    return Math.max(now, earliest + this.config.silentAfter) + this.config.sweepSlack;
  }

  /**
   * Makes sure the room will look for silent phones while anyone is in it. A look that is
   * already set comes before a socket that has just joined could be silent.
   */
  async watch() {
    if ((await this.ctx.storage.getAlarm()) === null) await this.ctx.storage.setAlarm(this.nextSweep());
  }

  /**
   * The look for silent phones, which Cloudflare runs at the time `watch` or the look before
   * set (the object's alarm). A phone that vanished without closing its socket (no signal, the
   * app suspended) stops pinging: it is closed, which tells the others it has gone. An empty
   * room stops looking and keeps nothing.
   */
  async alarm() {
    try {
      const now = Date.now();
      for (const { ws, meta } of this.live()) {
        if (now - this.heardAt(ws, meta) <= this.config.silentAfter) continue;
        log('silent', { who: meta.who });
        this.drop(ws, { code: closeCodes.silent, reason: 'silent' });
      }
    } catch (error) {
      log('sweep-failed', { error: String(error) });
    }
    if (this.live().length > 0) {
      await this.ctx.storage.setAlarm(this.nextSweep());
    } else {
      await this.ctx.storage.deleteAlarm();
      await this.ctx.storage.deleteAll();
    }
  }
}

/** A party room: up to 16 players, and what one sends goes to the others or to the one it names. */
export class PartyRoom extends Room {
  async fetch(request) {
    const url = new URL(request.url);
    const room = url.pathname.split('/')[3];
    const id = url.searchParams.get('id') ?? '';
    const build = (url.searchParams.get('b') ?? '').slice(0, 12);
    // Before anything is read from the room, so that nothing changes between reading and acting.
    const who = await short(id);
    const { client, server } = socketPair();

    const before = this.live();
    const mine = before.filter(({ meta }) => meta.id === id);
    const others = before.filter(({ meta }) => meta.id !== id);
    if (mine.length === 0 && others.length >= this.config.roomSize) {
      log('party-full', { room, who });
      server.accept();
      server.send(JSON.stringify({ t: 'full' }));
      server.close(closeCodes.full, 'full');
      return upgraded(client);
    }
    // The others hear that the old socket's player left, and next that they joined.
    for (const old of mine) this.drop(old.ws, { code: closeCodes.replaced, reason: 'replaced' });

    this.ctx.acceptWebSocket(server);
    server.serializeAttachment({ key: crypto.randomUUID(), id, who, build, room, at: Date.now() });
    const joined = JSON.stringify({ t: 'join', id });
    for (const other of others) this.send(other.ws, joined);
    this.send(server, { t: 'welcome', peers: others.map(({ meta }) => meta.id) });
    log(mine.length > 0 ? 'party-back' : 'party-join', { room, who, players: others.length + 1, build });
    await this.watch();
    return upgraded(client);
  }

  webSocketMessage(ws, message) {
    const heard = this.read(ws, message);
    if (!heard) return;
    const { frame, meta } = heard;
    const out = JSON.stringify({ t: 'msg', from: meta.id, d: frame.d });
    for (const other of this.live()) {
      if (other.ws === ws) continue;
      if (typeof frame.to === 'string' && other.meta.id !== frame.to) continue;
      this.send(other.ws, out);
    }
  }

  left(ws, meta, code) {
    const others = this.live().filter((other) => other.ws !== ws);
    const frame = JSON.stringify({ t: 'leave', id: meta.id });
    for (const other of others) this.send(other.ws, frame);
    log('party-leave', { room: meta.room, who: meta.who, players: others.length, code });
  }
}

/**
 * A duel group: everyone looking for a duel with the same settings. The first two are a pair,
 * the next two another. A paired socket carries its opponent's key (`peer`), and every socket
 * is tagged with its own key so that it can be found by it.
 */
export class DuelGroup extends Room {
  async fetch(request) {
    const url = new URL(request.url);
    const group = url.pathname.split('/')[3];
    const id = url.searchParams.get('id') ?? '';
    const name = (url.searchParams.get('name') ?? '').replace(/\p{Cc}/gu, '').slice(0, 64) || 'Player';
    const build = (url.searchParams.get('b') ?? '').slice(0, 12);
    const who = await short(id);
    const { client, server } = socketPair();
    const now = Date.now();

    // The same player again: their newer socket is the one that counts.
    for (const old of this.live()) {
      if (old.meta.id === id) this.drop(old.ws, { code: closeCodes.replaced, reason: 'replaced' });
    }
    // Whoever waits must have been heard from lately, or this player would be paired with a
    // phone that has gone and the sweep has not seen yet.
    let waiter = null;
    for (const other of this.live()) {
      if (other.meta.peer) continue;
      if (now - this.heardAt(other.ws, other.meta) > this.config.silentAfter) {
        log('silent', { who: other.meta.who });
        this.drop(other.ws, { code: closeCodes.silent, reason: 'silent' });
      } else {
        waiter ??= other;
      }
    }

    const key = crypto.randomUUID();
    this.ctx.acceptWebSocket(server, [key]);
    const mine = { key, id, who, name, build, group, at: now, peer: null };
    if (waiter) {
      server.serializeAttachment({ ...mine, peer: waiter.meta.key });
      waiter.ws.serializeAttachment({ ...waiter.meta, peer: key });
      // Whoever waited is the host, so the two phones never have to agree on it themselves.
      this.send(waiter.ws, { t: 'paired', side: 'host', peer: { id, name } });
      this.send(server, { t: 'paired', side: 'guest', peer: { id: waiter.meta.id, name: waiter.meta.name } });
      log('duel-paired', { group, host: waiter.meta.who, guest: who, build });
    } else {
      server.serializeAttachment(mine);
      this.send(server, { t: 'waiting' });
      log('duel-waiting', { group, who, build });
    }
    await this.watch();
    return upgraded(client);
  }

  /** The socket a paired one plays against, if it is still in. */
  opponent(meta) {
    if (!meta.peer) return null;
    const [ws] = this.ctx.getWebSockets(meta.peer);
    const theirs = ws ? this.meta(ws) : null;
    return theirs && !theirs.gone && ws.readyState === OPEN ? { ws, meta: theirs } : null;
  }

  webSocketMessage(ws, message) {
    const heard = this.read(ws, message);
    if (!heard) return;
    const other = this.opponent(heard.meta);
    if (other) this.send(other.ws, JSON.stringify({ t: 'msg', d: heard.frame.d }));
  }

  left(_ws, meta, code) {
    // A duel is over when either phone goes: the other is told and let go.
    const other = this.opponent(meta);
    if (other) {
      other.ws.serializeAttachment({ ...other.meta, gone: true });
      this.buckets.delete(other.meta.key);
      this.send(other.ws, { t: 'leave' });
      try {
        other.ws.close(closeCodes.opponentLeft, 'opponent left');
      } catch {
        // Closed already.
      }
    }
    log('duel-leave', { group: meta.group, who: meta.who, paired: Boolean(meta.peer), code });
  }
}

export default {
  async fetch(request, env) {
    const url = new URL(request.url);
    if (url.pathname === '/') return new Response('Two Thumbs Up relay\n');
    if (url.pathname === '/health') return Response.json({ ok: true, protocol: 1 });

    const [, version, kind, place, ...rest] = url.pathname.split('/');
    let rooms = null;
    if (version === 'v1' && rest.length === 0) {
      if (kind === 'party') rooms = env.PARTY;
      if (kind === 'duel') rooms = env.DUEL;
    }
    if (!rooms) return new Response('Not found\n', { status: 404 });
    if (!ROOM.test(place ?? '') || !PLAYER.test(url.searchParams.get('id') ?? '')) {
      return new Response('Bad request\n', { status: 400 });
    }
    if (request.headers.get('Upgrade')?.toLowerCase() !== 'websocket') {
      return new Response('Expected a WebSocket\n', { status: 426 });
    }
    return rooms.getByName(place).fetch(request);
  },
};
