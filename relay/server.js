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

import { createHash } from 'node:crypto';
import { createServer } from 'node:http';
import { fileURLToPath } from 'node:url';
import { WebSocketServer } from 'ws';

export const defaults = {
  /** Players in a party room. The app's `PartyRules.maxPlayers`. */
  roomSize: 16,
  /** Bytes in one frame. A match in progress, sent to a player who joins late, is the largest. */
  maxPayload: 256 * 1024,
  /** A socket is pinged this often and closed if it did not answer the ping before. */
  pingInterval: 5000,
  /**
   * Frames a socket may send: this many at once, refilled at `ratePerSecond`. A phone that comes
   * back to a long match sends its results again and, as host, the match to every player: under
   * a hundred frames at once.
   */
  burst: 240,
  ratePerSecond: 60,
  /** Sockets from one address (a household, or a mobile carrier's shared address), and in all. */
  socketsPerAddress: 200,
  maxSockets: 5000,
  /** A socket this far behind on what it has been sent is closed. */
  maxBuffered: 1024 * 1024,
  log: (entry) => console.log(JSON.stringify(entry)),
};

/** Close codes the app knows (4000 and up are free for applications). */
export const closeCodes = { replaced: 4000, full: 4001, opponentLeft: 4002, tooFast: 4008 };

const ROOM = /^[A-Za-z0-9_-]{1,64}$/;
const PLAYER = /^[^\s\p{Cc}]{1,128}$/u;

/** A player in the log: enough to follow one phone through it, without its Game Center id. */
function short(id) {
  return createHash('sha256').update(id).digest('hex').slice(0, 6);
}

/**
 * The relay as an HTTP server that is not listening yet.
 * @param {Partial<typeof defaults>} options
 */
export function createRelay(options = {}) {
  const config = { ...defaults, ...options };
  const startedAt = Date.now();
  /** @type {Map<string, Map<string, import('ws').WebSocket>>} party room name -> player -> socket */
  const rooms = new Map();
  /** @type {Map<string, import('ws').WebSocket>} duel group -> the socket waiting in it */
  const waiting = new Map();
  /** @type {Map<string, number>} */
  const perAddress = new Map();

  const log = (event, fields = {}) => config.log({ time: new Date().toISOString(), event, ...fields });

  const send = (ws, frame) => {
    if (ws.readyState !== ws.OPEN) return;
    if (ws.bufferedAmount > config.maxBuffered) {
      ws.terminate();
      return;
    }
    ws.send(typeof frame === 'string' ? frame : JSON.stringify(frame));
  };

  /** Whether this socket may send another frame now. */
  const allowed = (ws) => {
    const now = Date.now();
    const meta = ws.meta;
    meta.tokens = Math.min(config.burst, meta.tokens + ((now - meta.refilledAt) / 1000) * config.ratePerSecond);
    meta.refilledAt = now;
    if (meta.tokens < 1) return false;
    meta.tokens -= 1;
    return true;
  };

  /** Reads a frame, answers a ping, and returns the frame if it carries a message. */
  const read = (ws, data, isBinary) => {
    ws.meta.alive = true;
    if (isBinary) return null;
    if (!allowed(ws)) {
      log('too-fast', { who: ws.meta.who });
      ws.close(closeCodes.tooFast, 'too fast');
      return null;
    }
    let frame;
    try {
      frame = JSON.parse(data.toString());
    } catch {
      return null;
    }
    if (frame === null || typeof frame !== 'object') return null;
    if (frame.t === 'ping') {
      send(ws, '{"t":"pong"}');
      return null;
    }
    return typeof frame.d === 'string' ? frame : null;
  };

  // MARK: Party

  const joinParty = (ws, name, id) => {
    let room = rooms.get(name);
    const old = room?.get(id);
    if (!old && room && room.size >= config.roomSize) {
      log('party-full', { room: name, who: ws.meta.who });
      send(ws, { t: 'full' });
      ws.close(closeCodes.full, 'full');
      return;
    }
    if (!room) {
      room = new Map();
      rooms.set(name, room);
    }
    room.set(id, ws);
    if (old) old.close(closeCodes.replaced, 'replaced');
    const left = JSON.stringify({ t: 'leave', id });
    const joined = JSON.stringify({ t: 'join', id });
    for (const [peer, socket] of room) {
      if (peer === id) continue;
      if (old) send(socket, left);
      send(socket, joined);
    }
    log(old ? 'party-back' : 'party-join', { room: name, who: ws.meta.who, players: room.size, build: ws.meta.build });
    send(ws, { t: 'welcome', peers: [...room.keys()].filter((peer) => peer !== id) });

    ws.on('message', (data, isBinary) => {
      const frame = read(ws, data, isBinary);
      // A socket whose place was taken over says no more.
      if (!frame || room.get(id) !== ws) return;
      const out = JSON.stringify({ t: 'msg', from: id, d: frame.d });
      if (typeof frame.to === 'string') {
        const socket = room.get(frame.to);
        if (socket && socket !== ws) send(socket, out);
      } else {
        for (const [peer, socket] of room) if (peer !== id) send(socket, out);
      }
    });

    ws.on('close', (code) => {
      if (room.get(id) !== ws) return;
      room.delete(id);
      const left = JSON.stringify({ t: 'leave', id });
      for (const socket of room.values()) send(socket, left);
      if (room.size === 0 && rooms.get(name) === room) rooms.delete(name);
      log('party-leave', { room: name, who: ws.meta.who, players: room.size, code });
    });
  };

  // MARK: Duel

  const joinDuel = (ws, group, id, name) => {
    ws.meta.name = name;
    const other = waiting.get(group);
    if (other && other.readyState === other.OPEN && other.meta.id !== id) {
      waiting.delete(group);
      other.meta.peer = ws;
      ws.meta.peer = other;
      // Whoever waited is the host, so the two phones never have to agree on it themselves.
      send(other, { t: 'paired', side: 'host', peer: { id, name } });
      send(ws, { t: 'paired', side: 'guest', peer: { id: other.meta.id, name: other.meta.name } });
      log('duel-paired', { group, host: other.meta.who, guest: ws.meta.who, build: ws.meta.build });
    } else {
      // The same player again: their newer socket is the one that waits.
      if (other) other.close(closeCodes.replaced, 'replaced');
      waiting.set(group, ws);
      send(ws, { t: 'waiting' });
      log('duel-waiting', { group, who: ws.meta.who, build: ws.meta.build });
    }

    ws.on('message', (data, isBinary) => {
      const frame = read(ws, data, isBinary);
      if (frame && ws.meta.peer) send(ws.meta.peer, JSON.stringify({ t: 'msg', d: frame.d }));
    });

    ws.on('close', (code) => {
      if (waiting.get(group) === ws) waiting.delete(group);
      const peer = ws.meta.peer;
      if (peer) {
        ws.meta.peer = null;
        peer.meta.peer = null;
        send(peer, { t: 'leave' });
        peer.close(closeCodes.opponentLeft, 'opponent left');
      }
      log('duel-leave', { group, who: ws.meta.who, paired: Boolean(peer), code });
    });
  };

  // MARK: Sockets

  const wss = new WebSocketServer({ noServer: true, maxPayload: config.maxPayload });

  const server = createServer((request, response) => {
    const path = new URL(request.url ?? '/', 'http://relay').pathname;
    if (path === '/health') {
      let players = 0;
      for (const room of rooms.values()) players += room.size;
      response.writeHead(200, { 'content-type': 'application/json' });
      response.end(JSON.stringify({
        ok: true, rooms: rooms.size, players, waiting: waiting.size, sockets: wss.clients.size,
        uptime: Math.round((Date.now() - startedAt) / 1000),
      }));
    } else if (path === '/') {
      response.writeHead(200, { 'content-type': 'text/plain' });
      response.end('Two Thumbs Up relay\n');
    } else {
      response.writeHead(404, { 'content-type': 'text/plain' });
      response.end('Not found\n');
    }
  });

  const refuse = (socket, status) => {
    socket.write(`HTTP/1.1 ${status}\r\nConnection: close\r\n\r\n`);
    socket.destroy();
  };

  server.on('upgrade', (request, socket, head) => {
    const url = new URL(request.url ?? '/', 'http://relay');
    const [, version, kind, place, ...rest] = url.pathname.split('/');
    const id = url.searchParams.get('id') ?? '';
    if (version !== 'v1' || !['party', 'duel'].includes(kind) || rest.length > 0
        || !ROOM.test(place ?? '') || !PLAYER.test(id)) {
      refuse(socket, '400 Bad Request');
      return;
    }
    // Behind a proxy the phone's address is the first one it adds.
    const forwarded = String(request.headers['x-forwarded-for'] ?? '').split(',')[0].trim();
    const address = forwarded || socket.remoteAddress || 'unknown';
    const fromAddress = perAddress.get(address) ?? 0;
    if (wss.clients.size >= config.maxSockets || fromAddress >= config.socketsPerAddress) {
      log('refused', { why: wss.clients.size >= config.maxSockets ? 'relay full' : 'address full' });
      refuse(socket, '503 Service Unavailable');
      return;
    }
    perAddress.set(address, fromAddress + 1);
    let counted = true;
    const uncount = () => {
      if (!counted) return;
      counted = false;
      const left = (perAddress.get(address) ?? 1) - 1;
      if (left > 0) perAddress.set(address, left); else perAddress.delete(address);
    };
    socket.once('close', uncount);

    wss.handleUpgrade(request, socket, head, (ws) => {
      ws.meta = {
        id, who: short(id), alive: true, tokens: config.burst, refilledAt: Date.now(), peer: null, name: '',
        build: (url.searchParams.get('b') ?? '').slice(0, 12),
      };
      ws.on('pong', () => { ws.meta.alive = true; });
      ws.on('error', () => {});
      if (kind === 'party') {
        joinParty(ws, place, id);
      } else {
        const name = (url.searchParams.get('name') ?? '').replace(/\p{Cc}/gu, '').slice(0, 64) || 'Player';
        joinDuel(ws, place, id, name);
      }
    });
  });

  // A phone that vanished without closing its socket (no signal, the app suspended) stops
  // answering pings: it is closed, which tells the others it has gone.
  const heartbeat = setInterval(() => {
    for (const ws of wss.clients) {
      if (!ws.meta?.alive) {
        ws.terminate();
        continue;
      }
      ws.meta.alive = false;
      ws.ping();
    }
  }, config.pingInterval);
  heartbeat.unref();

  /** Closes every socket, so the phones look for the relay again at once, and stops listening. */
  const close = () => new Promise((resolve) => {
    clearInterval(heartbeat);
    for (const ws of wss.clients) ws.close(1012, 'restarting');
    wss.close();
    server.close(() => resolve());
    server.closeAllConnections?.();
  });

  const stats = () => ({ rooms: rooms.size, waiting: waiting.size, sockets: wss.clients.size, addresses: perAddress.size });

  return { server, close, stats, log };
}

if (process.argv[1] === fileURLToPath(import.meta.url)) {
  const relay = createRelay();
  const port = Number(process.env.PORT ?? 8080);
  // No address: Node listens on IPv6 and IPv4 where the machine has both.
  relay.server.listen(port, () => relay.log('listening', { port }));
  for (const signal of ['SIGTERM', 'SIGINT']) {
    process.on(signal, () => {
      relay.log('stopping', { signal });
      relay.close().then(() => process.exit(0));
      setTimeout(() => process.exit(0), 3000).unref();
    });
  }
}
