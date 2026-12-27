// Checks a relay that is running, the deployed one or a local one: two phones in a party room
// hear each other, and two looking for a duel are paired.
//
//   npm run smoke -- wss://two-thumbs-up-relay.<subdomain>.workers.dev

import { WebSocket } from 'ws';
import { PING } from '../src/protocol.js';

const base = (process.argv[2] ?? '').replace(/\/+$/, '');
if (!/^wss?:\/\//.test(base)) {
  console.error('Give the relay\'s address: npm run smoke -- wss://<host>');
  process.exit(2);
}

/** A socket whose frames can be waited for by type. */
function phone(path) {
  const socket = new WebSocket(base + path);
  const frames = [];
  let wake = () => {};
  socket.on('message', (data) => { frames.push(JSON.parse(data.toString())); wake(); });
  socket.on('error', (error) => { frames.push({ t: 'error', error: error.message }); wake(); });
  socket.on('close', (code) => { frames.push({ t: 'closed', code }); wake(); });
  const next = async (t, timeout = 10_000) => {
    const deadline = Date.now() + timeout;
    for (;;) {
      const index = frames.findIndex((frame) => frame.t === t);
      if (index >= 0) return frames.splice(index, 1)[0];
      const stopped = frames.find((frame) => frame.t === 'error' || frame.t === 'closed');
      if (stopped || Date.now() >= deadline) throw new Error(`no "${t}" from ${path}: ${JSON.stringify(stopped ?? 'timed out')}`);
      await new Promise((resolve) => { wake = resolve; setTimeout(resolve, 250); });
    }
  };
  return { socket, next, send: (frame) => socket.send(typeof frame === 'string' ? frame : JSON.stringify(frame)) };
}

const tag = Math.random().toString(36).slice(2, 8);
const started = Date.now();
const phones = [];
try {
  const health = await (await fetch(`${base.replace(/^ws/, 'http')}/health`)).json();
  if (!health.ok) throw new Error(`health: ${JSON.stringify(health)}`);

  const room = `/v1/party/smoke-${tag}`;
  const ann = phone(`${room}?id=smoke-ann&b=smoke`);
  phones.push(ann);
  if ((await ann.next('welcome')).peers.length !== 0) throw new Error('the room was not empty');
  const bob = phone(`${room}?id=smoke-bob&b=smoke`);
  phones.push(bob);
  await bob.next('welcome');
  await ann.next('join');
  const seed = '{"seed":18446744073709551615}';
  ann.send({ d: seed });
  if ((await bob.next('msg')).d !== seed) throw new Error('the party message changed on the way');
  bob.send({ to: 'smoke-ann', d: 'back' });
  if ((await ann.next('msg')).from !== 'smoke-bob') throw new Error('the party reply came from the wrong player');
  ann.send(PING);
  await ann.next('pong');
  console.log(`party: ok (${Date.now() - started} ms)`);

  const group = `/v1/duel/smoke-${tag}`;
  const host = phone(`${group}?id=smoke-ann&name=Ann&b=smoke`);
  phones.push(host);
  await host.next('waiting');
  const guest = phone(`${group}?id=smoke-bob&name=Bob&b=smoke`);
  phones.push(guest);
  if ((await guest.next('paired')).side !== 'guest') throw new Error('the second player was not the guest');
  if ((await host.next('paired')).peer.name !== 'Bob') throw new Error('the host was not told who it plays');
  guest.send({ d: 'hello' });
  if ((await host.next('msg')).d !== 'hello') throw new Error('the duel message changed on the way');
  guest.socket.close();
  await host.next('leave');
  console.log(`duel: ok (${Date.now() - started} ms)`);
  console.log(`The relay at ${base} works.`);
} catch (error) {
  console.error(`FAILED: ${error.message}`);
  process.exitCode = 1;
} finally {
  phones.forEach(({ socket }) => socket.close());
  setTimeout(() => process.exit(), 1500).unref();
}
