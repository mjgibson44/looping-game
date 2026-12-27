// Plays phones against the relay, run on this machine by `wrangler dev` with its waits shortened.

import assert from 'node:assert/strict';
import { spawn } from 'node:child_process';
import { createServer } from 'node:net';
import { after, before, describe, test } from 'node:test';
import { fileURLToPath } from 'node:url';
import { WebSocket } from 'ws';
import { closeCodes, PING } from '../src/protocol.js';

/** How the tests set the relay up: see `settings` in src/protocol.js. */
const vars = { SILENT_AFTER_MS: 600, SWEEP_SLACK_MS: 100, BURST: 20, RATE_PER_SECOND: 20 };
/** How often a test phone pings. The app's is every 3 seconds against 10 of silence allowed. */
const pingEvery = 150;

/**
 * A phone: a socket to the relay that pings, keeps the frames it is sent and can wait for one.
 * With `pings` off it pings once and goes silent.
 */
class Phone {
  constructor(url, { pings = true } = {}) {
    this.frames = [];
    this.waiters = [];
    this.pongs = 0;
    this.socket = new WebSocket(url);
    this.socket.on('open', () => {
      // A phone that goes silent pings once and no more, as one that lost its signal would.
      this.socket.send(PING);
      if (pings) this.pinging = setInterval(() => this.socket.send(PING), pingEvery);
    });
    this.socket.on('message', (data) => {
      const frame = JSON.parse(data.toString());
      // Pongs are counted, not kept, so that a test sees only what the room sent.
      if (frame.t === 'pong') this.pongs += 1; else this.frames.push(frame);
      this.wake();
    });
    this.closed = new Promise((resolve) => {
      this.socket.on('close', (code) => {
        clearInterval(this.pinging);
        this.closeCode = code;
        this.wake();
        resolve(code);
      });
    });
    this.socket.on('error', () => {});
  }

  wake() {
    const waiters = this.waiters;
    this.waiters = [];
    waiters.forEach((waiter) => waiter());
  }

  /** Waits until `ready` gives something, and returns it. */
  async until(ready, what, timeout = 3000) {
    const deadline = Date.now() + timeout;
    for (;;) {
      const found = ready();
      if (found !== undefined) return found;
      const left = deadline - Date.now();
      if (left <= 0 || this.closeCode !== undefined) {
        throw new Error(`no ${what} (closed: ${this.closeCode}, have: ${JSON.stringify(this.frames)})`);
      }
      await new Promise((resolve) => {
        const timer = setTimeout(resolve, left);
        this.waiters.push(() => { clearTimeout(timer); resolve(); });
      });
    }
  }

  /** The next frame of type `t` not handed out yet. */
  next(t, timeout) {
    return this.until(() => {
      const index = this.frames.findIndex((frame) => frame.t === t);
      return index >= 0 ? this.frames.splice(index, 1)[0] : undefined;
    }, `"${t}" frame`, timeout);
  }

  /** A pong that answers a ping sent from now on. */
  pong(timeout) {
    const seen = this.pongs;
    this.socket.send(PING);
    return this.until(() => (this.pongs > seen ? true : undefined), 'pong', timeout);
  }

  send(frame) { this.socket.send(JSON.stringify(frame)); }
  close() { this.socket.close(); return this.closed; }
}

const pause = (ms) => new Promise((resolve) => setTimeout(resolve, ms));

/** A port nothing is listening on. */
function freePort() {
  return new Promise((resolve, reject) => {
    const server = createServer();
    server.on('error', reject);
    server.listen(0, '127.0.0.1', () => {
      const { port } = server.address();
      server.close(() => resolve(port));
    });
  });
}

describe('relay', () => {
  let wrangler;
  let base;
  let output = '';
  const phones = [];

  /** The relay's own log lines so far. */
  const logged = () => output.split('\n')
    .map((line) => line.slice(line.indexOf('{"event"')))
    .filter((line) => line.startsWith('{"event"'))
    .map((line) => { try { return JSON.parse(line); } catch { return null; } })
    .filter(Boolean);

  const party = (room, id, options) => {
    const phone = new Phone(`${base}/v1/party/${room}?id=${encodeURIComponent(id)}&b=141`, options);
    phones.push(phone);
    return phone;
  };
  const duel = (group, id, name, options) => {
    const phone = new Phone(`${base}/v1/duel/${group}?id=${encodeURIComponent(id)}&name=${encodeURIComponent(name)}&b=141`, options);
    phones.push(phone);
    return phone;
  };

  before(async () => {
    const port = await freePort();
    const inspector = await freePort();
    const root = fileURLToPath(new URL('..', import.meta.url));
    wrangler = spawn(
      fileURLToPath(new URL('../node_modules/.bin/wrangler', import.meta.url)),
      ['dev', '--ip', '127.0.0.1', '--port', String(port), '--inspector-port', String(inspector),
        '--show-interactive-dev-session=false',
        ...Object.entries(vars).flatMap(([name, value]) => ['--var', `${name}:${value}`])],
      // In its own process group, so that stopping it stops the Workers runtime it starts too.
      { cwd: root, detached: true, env: { ...process.env, WRANGLER_SEND_METRICS: 'false', WRANGLER_HIDE_BANNER: 'true', CI: 'true' } },
    );
    wrangler.stdout.on('data', (data) => { output += data; });
    wrangler.stderr.on('data', (data) => { output += data; });
    let exited = false;
    wrangler.on('exit', () => { exited = true; });

    const http = `http://127.0.0.1:${port}`;
    for (let tries = 0; ; tries += 1) {
      if (exited || tries > 240) throw new Error(`wrangler dev did not start:\n${output}`);
      try {
        if ((await fetch(`${http}/health`)).ok) break;
      } catch {
        // Not listening yet.
      }
      await pause(250);
    }
    base = `ws://127.0.0.1:${port}`;
  }, { timeout: 90_000 });

  after(async () => {
    phones.forEach((phone) => phone.socket.terminate());
    if (!wrangler?.pid) return;
    const gone = new Promise((resolve) => wrangler.on('exit', resolve));
    const stop = (signal) => { try { process.kill(-wrangler.pid, signal); } catch { /* gone */ } };
    stop('SIGTERM');
    await Promise.race([gone, pause(3000)]);
    stop('SIGKILL');
  });

  test('a party room tells each player who is there', async () => {
    const ann = party('p4-AAAA', 'A:_ann');
    assert.deepEqual((await ann.next('welcome')).peers, []);
    const bob = party('p4-AAAA', 'A:_bob');
    assert.deepEqual((await bob.next('welcome')).peers, ['A:_ann']);
    assert.equal((await ann.next('join')).id, 'A:_bob');
    const cat = party('p4-AAAA', 'A:_cat');
    assert.deepEqual((await cat.next('welcome')).peers.sort(), ['A:_ann', 'A:_bob']);

    await bob.close();
    assert.equal((await ann.next('leave')).id, 'A:_bob');
    assert.equal((await cat.next('leave')).id, 'A:_bob');
  });

  test('a party message goes to everyone else, or to the one player named, untouched', async () => {
    const [ann, bob, cat] = ['A:_ann', 'A:_bob', 'A:_cat'].map((id) => party('p4-BBBB', id));
    await Promise.all([ann, bob, cat].map((phone) => phone.next('welcome')));
    // A 64-bit seed, which JSON.parse would round, and text that needs escaping.
    const body = '{"start":{"seed":18446744073709551615,"name":"Zoë \\"Z\\" 👍"}}';
    ann.send({ d: body });
    assert.deepEqual(await bob.next('msg'), { t: 'msg', from: 'A:_ann', d: body });
    assert.deepEqual(await cat.next('msg'), { t: 'msg', from: 'A:_ann', d: body });

    bob.send({ to: 'A:_cat', d: 'just for cat' });
    assert.deepEqual(await cat.next('msg'), { t: 'msg', from: 'A:_bob', d: 'just for cat' });
    // To oneself, or to nobody in the room, goes nowhere.
    bob.send({ to: 'A:_bob', d: 'to myself' });
    bob.send({ to: 'A:_nobody', d: 'to nobody' });
    // The room takes frames in order, so by the marker everything before it has been dealt with.
    bob.send({ d: 'marker' });
    assert.equal((await ann.next('msg')).d, 'marker');
    assert.equal((await cat.next('msg')).d, 'marker');
    for (const phone of [ann, bob, cat]) assert.deepEqual(phone.frames.filter((frame) => frame.t === 'msg'), []);
  });

  test('rooms are apart', async () => {
    const ann = party('p4-CCCC', 'A:_ann');
    const bob = party('p4-DDDD', 'A:_bob');
    assert.deepEqual((await ann.next('welcome')).peers, []);
    assert.deepEqual((await bob.next('welcome')).peers, []);
    const zed = party('p4-CCCC', 'A:_zed');
    assert.deepEqual((await zed.next('welcome')).peers, ['A:_ann']);
    ann.send({ d: 'hello' });
    assert.equal((await zed.next('msg')).d, 'hello');
    await pause(100);
    assert.deepEqual(bob.frames, []);
  });

  test('a player who comes back takes their old socket\'s place and the others hear leave, then join', async () => {
    const ann = party('p4-EEEE', 'A:_ann');
    await ann.next('welcome');
    const bob = party('p4-EEEE', 'A:_bob');
    await bob.next('welcome');
    await ann.next('join');

    const bobAgain = party('p4-EEEE', 'A:_bob');
    assert.deepEqual((await bobAgain.next('welcome')).peers, ['A:_ann']);
    assert.equal(await bob.closed, closeCodes.replaced);
    assert.deepEqual(ann.frames.map((frame) => frame.t), ['leave', 'join']);
    ann.frames.length = 0;
    ann.send({ d: 'still there?' });
    assert.equal((await bobAgain.next('msg')).d, 'still there?');
    bobAgain.send({ d: 'yes' });
    assert.equal((await ann.next('msg')).d, 'yes');
    assert.deepEqual(ann.frames, []);

    await bobAgain.close();
    assert.equal((await ann.next('leave')).id, 'A:_bob');
  });

  test('a party room holds 16', async () => {
    const players = Array.from({ length: 16 }, (_, index) => party('p4-FFFF', `A:_player${index}`));
    await Promise.all(players.map((phone) => phone.next('welcome')));
    const late = party('p4-FFFF', 'A:_late');
    await late.next('full');
    assert.equal(await late.closed, closeCodes.full);
    // Someone already in can still come back.
    const back = party('p4-FFFF', 'A:_player3');
    assert.equal((await back.next('welcome')).peers.length, 15);
    // The old socket's closing does not take the new one out of the room.
    await players[3].closed;
    await pause(30);
    players[0].send({ to: 'A:_player3', d: 'hi' });
    assert.equal((await back.next('msg')).d, 'hi');
    // And when one leaves there is room for another.
    await players[5].close();
    await players[0].next('leave');
    const next = party('p4-FFFF', 'A:_late');
    assert.equal((await next.next('welcome')).peers.length, 15);
  });

  test('a duel pairs the first two players in a group', async () => {
    const ann = duel('4001', 'A:_ann', 'Ann');
    await ann.next('waiting');
    const other = duel('4002', 'A:_cat', 'Cat');
    await other.next('waiting');
    const bob = duel('4001', 'A:_bob', 'Bob B');
    assert.deepEqual(await ann.next('paired'), { t: 'paired', side: 'host', peer: { id: 'A:_bob', name: 'Bob B' } });
    assert.deepEqual(await bob.next('paired'), { t: 'paired', side: 'guest', peer: { id: 'A:_ann', name: 'Ann' } });

    ann.send({ d: '{"hello":4}' });
    assert.deepEqual(await bob.next('msg'), { t: 'msg', d: '{"hello":4}' });
    bob.send({ d: 'back' });
    assert.deepEqual(await ann.next('msg'), { t: 'msg', d: 'back' });
    assert.deepEqual(other.frames, []);

    // The group is free again: the next two are a new pair, apart from the first.
    const dan = duel('4001', 'A:_dan', 'Dan');
    await dan.next('waiting');
    const eve = duel('4001', 'A:_eve', 'Eve');
    assert.equal((await eve.next('paired')).peer.id, 'A:_dan');
    assert.equal((await dan.next('paired')).side, 'host');
    eve.send({ d: 'second pair' });
    assert.equal((await dan.next('msg')).d, 'second pair');
    ann.send({ d: 'first pair' });
    assert.equal((await bob.next('msg')).d, 'first pair');
    assert.deepEqual([ann, dan, eve].flatMap((phone) => phone.frames), []);

    await ann.close();
    await bob.next('leave');
    assert.equal(await bob.closed, closeCodes.opponentLeft);
    // The other pair plays on.
    dan.send({ d: 'still playing' });
    assert.equal((await eve.next('msg')).d, 'still playing');
  });

  test('a player who stopped waiting is not paired', async () => {
    const ann = duel('4003', 'A:_ann', 'Ann');
    await ann.next('waiting');
    await ann.close();
    await pause(30);
    const bob = duel('4003', 'A:_bob', 'Bob');
    await bob.next('waiting');
    // The same player asking twice waits once, on the newer socket.
    const bobAgain = duel('4003', 'A:_bob', 'Bob');
    await bobAgain.next('waiting');
    assert.equal(await bob.closed, closeCodes.replaced);
    const cat = duel('4003', 'A:_cat', 'Cat');
    assert.equal((await cat.next('paired')).peer.id, 'A:_bob');
    assert.equal((await bobAgain.next('paired')).side, 'host');
  });

  test('a player who searches again while in a duel ends that duel', async () => {
    const ann = duel('4004', 'A:_ann', 'Ann');
    await ann.next('waiting');
    const bob = duel('4004', 'A:_bob', 'Bob');
    await bob.next('paired');
    await ann.next('paired');
    const annAgain = duel('4004', 'A:_ann', 'Ann');
    await annAgain.next('waiting');
    assert.equal(await ann.closed, closeCodes.replaced);
    await bob.next('leave');
    assert.equal(await bob.closed, closeCodes.opponentLeft);
  });

  test('a phone that stops pinging is dropped and the others are told', async () => {
    const ann = party('p4-GGGG', 'A:_ann');
    await ann.next('welcome');
    const silent = party('p4-GGGG', 'A:_silent', { pings: false });
    await silent.next('welcome');
    await ann.next('join');
    assert.equal((await ann.next('leave', 5000)).id, 'A:_silent');
    assert.equal(await silent.closed, closeCodes.silent);
    // Ann pings, so she is still in well after the silence allowed.
    await pause(2 * vars.SILENT_AFTER_MS);
    await ann.pong();
    const bob = party('p4-GGGG', 'A:_bob');
    assert.deepEqual((await bob.next('welcome')).peers, ['A:_ann']);
  });

  test('a silent phone waiting for a duel is not paired, and a silent opponent ends the duel', async () => {
    const ghost = duel('4005', 'A:_ghost', 'Ghost', { pings: false });
    await ghost.next('waiting');
    await pause(vars.SILENT_AFTER_MS + 50);
    const ann = duel('4005', 'A:_ann', 'Ann');
    await ann.next('waiting');
    assert.equal(await ghost.closed, closeCodes.silent);

    const quiet = duel('4005', 'A:_quiet', 'Quiet', { pings: false });
    assert.equal((await quiet.next('paired')).peer.id, 'A:_ann');
    await ann.next('paired');
    await ann.next('leave', 5000);
    assert.equal(await ann.closed, closeCodes.opponentLeft);
  });

  test('a socket that sends too fast is closed', async () => {
    const ann = party('p4-HHHH', 'A:_ann');
    await ann.next('welcome');
    const bob = party('p4-HHHH', 'A:_bob');
    await bob.next('welcome');
    for (let index = 0; index < 60; index += 1) ann.send({ d: 'x' });
    assert.equal(await ann.closed, closeCodes.tooFast);
    assert.equal((await bob.next('leave')).id, 'A:_ann');
  });

  test('junk is ignored and bad addresses are refused', async () => {
    const ann = party('p4-JJJJ', 'A:_ann');
    await ann.next('welcome');
    ann.socket.send('not json');
    ann.socket.send('null');
    ann.socket.send(JSON.stringify({ d: 42 }));
    ann.socket.send(Buffer.from([1, 2, 3]));
    // A ping the automatic answer does not know is answered by the room.
    const pongs = ann.pongs;
    ann.socket.send('{ "t": "ping" }');
    await ann.until(() => (ann.pongs > pongs ? true : undefined), 'pong');
    const bob = party('p4-JJJJ', 'A:_bob');
    await bob.next('welcome');
    assert.equal((await ann.next('join')).id, 'A:_bob');
    ann.send({ d: 'after the junk' });
    assert.equal((await bob.next('msg')).d, 'after the junk');
    assert.deepEqual(bob.frames, []);

    for (const path of ['/v1/party/p4-JJJJ', '/v1/party/bad%20room?id=a', '/v2/party/x?id=a', '/v1/chat/x?id=a', '/v1/party/x/y?id=a']) {
      const refused = new Phone(base + path);
      phones.push(refused);
      await refused.closed;
      assert.deepEqual(refused.frames, [], path);
    }
  });

  test('health answers, and the log never holds a player id', async () => {
    const http = base.replace('ws:', 'http:');
    const health = await (await fetch(`${http}/health`)).json();
    assert.equal(health.ok, true);
    assert.equal((await fetch(`${http}/nothing`)).status, 404);
    assert.equal((await fetch(`${http}/v1/party/p4-KKKK?id=a`)).status, 426);
    await pause(200);
    const entries = logged();
    assert.ok(entries.some((entry) => entry.event === 'party-join' && entry.build === '141'), output.slice(-2000));
    assert.ok(entries.some((entry) => entry.event === 'duel-paired'));
    assert.ok(entries.some((entry) => entry.event === 'silent'));
    assert.ok(!JSON.stringify(entries).includes('A:_'));
  });
});
