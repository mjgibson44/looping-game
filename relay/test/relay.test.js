import assert from 'node:assert/strict';
import { after, before, describe, test } from 'node:test';
import { WebSocket } from 'ws';
import { closeCodes, createRelay } from '../server.js';

/** A phone: a socket to the relay that keeps the frames it is sent and can wait for one. */
class Phone {
  constructor(url, options = {}) {
    this.frames = [];
    this.waiters = [];
    this.socket = new WebSocket(url, options);
    this.socket.on('message', (data) => {
      this.frames.push(JSON.parse(data.toString()));
      this.wake();
    });
    this.closed = new Promise((resolve) => {
      this.socket.on('close', (code) => {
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

  /** The next frame of type `t` not handed out yet. */
  async next(t, timeout = 2000) {
    const deadline = Date.now() + timeout;
    for (;;) {
      const index = this.frames.findIndex((frame) => frame.t === t);
      if (index >= 0) return this.frames.splice(index, 1)[0];
      const left = deadline - Date.now();
      if (left <= 0 || this.closeCode !== undefined) {
        throw new Error(`no "${t}" frame (closed: ${this.closeCode}, have: ${JSON.stringify(this.frames)})`);
      }
      await new Promise((resolve) => {
        const timer = setTimeout(resolve, left);
        this.waiters.push(() => { clearTimeout(timer); resolve(); });
      });
    }
  }

  send(frame) { this.socket.send(JSON.stringify(frame)); }
  close() { this.socket.close(); return this.closed; }
}

const pause = (ms) => new Promise((resolve) => setTimeout(resolve, ms));

describe('relay', () => {
  let relay;
  let base;
  const phones = [];
  const logged = [];

  const party = (room, id, options) => {
    const phone = new Phone(`${base}/v1/party/${room}?id=${encodeURIComponent(id)}&b=141`, options);
    phones.push(phone);
    return phone;
  };
  const duel = (group, id, name) => {
    const phone = new Phone(`${base}/v1/duel/${group}?id=${encodeURIComponent(id)}&name=${encodeURIComponent(name)}`);
    phones.push(phone);
    return phone;
  };

  before(async () => {
    relay = createRelay({ pingInterval: 150, burst: 20, ratePerSecond: 20, log: (entry) => logged.push(entry) });
    await new Promise((resolve) => relay.server.listen(0, '127.0.0.1', resolve));
    base = `ws://127.0.0.1:${relay.server.address().port}`;
  });

  after(async () => {
    phones.forEach((phone) => phone.socket.terminate());
    await relay.close();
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
    bob.send({ d: 'marker' });
    assert.equal((await ann.next('msg')).d, 'marker');
    assert.equal(ann.frames.filter((frame) => frame.t === 'msg').length, 0);
  });

  test('rooms are apart', async () => {
    const ann = party('p4-CCCC', 'A:_ann');
    const bob = party('p4-DDDD', 'A:_bob');
    assert.deepEqual((await ann.next('welcome')).peers, []);
    assert.deepEqual((await bob.next('welcome')).peers, []);
    ann.send({ d: 'hello' });
    bob.send({ t: 'ping' });
    await bob.next('pong');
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
    await pause(30);
    players[0].send({ to: 'A:_player3', d: 'hi' });
    assert.equal((await back.next('msg')).d, 'hi');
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

    // The group is free again: the next two are a new pair.
    const dan = duel('4001', 'A:_dan', 'Dan');
    await dan.next('waiting');

    await ann.close();
    await bob.next('leave');
    assert.equal(await bob.closed, closeCodes.opponentLeft);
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

  test('a phone that stops answering is dropped and the others are told', async () => {
    const ann = party('p4-GGGG', 'A:_ann');
    await ann.next('welcome');
    const silent = party('p4-GGGG', 'A:_silent', { autoPong: false });
    await silent.next('welcome');
    await ann.next('join');
    assert.equal((await ann.next('leave', 1500)).id, 'A:_silent');
    // Ann answers pings, so she is still in.
    ann.send({ t: 'ping' });
    await ann.next('pong');
  });

  test('a socket that sends too fast is closed', async () => {
    const ann = party('p4-HHHH', 'A:_ann');
    await ann.next('welcome');
    for (let index = 0; index < 60; index += 1) ann.send({ d: 'x' });
    assert.equal(await ann.closed, closeCodes.tooFast);
  });

  test('junk is ignored and bad addresses are refused', async () => {
    const ann = party('p4-JJJJ', 'A:_ann');
    await ann.next('welcome');
    ann.socket.send('not json');
    ann.socket.send('null');
    ann.socket.send(JSON.stringify({ d: 42 }));
    ann.socket.send(Buffer.from([1, 2, 3]));
    ann.send({ t: 'ping' });
    await ann.next('pong');

    for (const path of ['/v1/party/p4-JJJJ', '/v1/party/bad%20room?id=a', '/v2/party/x?id=a', '/v1/chat/x?id=a', '/v1/party/x/y?id=a']) {
      const refused = new Phone(base + path);
      phones.push(refused);
      await refused.closed;
      assert.deepEqual(refused.frames, [], path);
    }
  });

  test('health says what is open, and the log never holds a player id', async () => {
    const http = base.replace('ws:', 'http:');
    const health = await (await fetch(`${http}/health`)).json();
    assert.equal(health.ok, true);
    assert.ok(health.sockets >= 1);
    assert.equal((await fetch(`${http}/nothing`)).status, 404);
    assert.ok(logged.some((entry) => entry.event === 'party-join' && entry.build === '141'));
    assert.ok(!JSON.stringify(logged).includes('A:_'));
  });
});
