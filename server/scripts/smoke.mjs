// Plays a small party against a running server over real connections, the way the apps would:
//   npm run dev                    (in another terminal)
//   npm run smoke                  or: npm run smoke -- https://the-server
import { setTimeout as sleep } from "node:timers/promises";

const server = new URL(process.argv[2] ?? "http://localhost:5173");
const version = 4;

function check(what, passed) {
	console.log(`${passed ? "ok  " : "FAIL"} ${what}`);
	if (!passed) {
		process.exitCode = 1;
	}
}

class Phone {
	peers = [];
	messages = [];
	refused = "";
	closed = 0;
	constructor(code, player) {
		const url = new URL(`/v1/parties/${code}/socket?player=${player}&version=${version}`, server);
		url.protocol = url.protocol.replace("http", "ws");
		// Node's WebSocket takes headers, as the phones' do. A browser's doesn't.
		this.socket = new WebSocket(url, {
			headers: { Authorization: `Bearer smoke-test-key-of-${player}` },
		});
		this.socket.addEventListener("message", ({ data }) => this.receive(String(data)));
		this.socket.addEventListener("close", ({ code: why }) => {
			this.closed = why;
			clearInterval(this.pinging);
		});
		this.pinging = setInterval(() => this.ping(), 2000);
	}

	receive(text) {
		if (text === "pong") {
			return;
		}
		const frame = JSON.parse(text);
		if (frame.type === "message") {
			this.messages.push(`${frame.from}: ${frame.body}`);
		} else if (frame.type === "refused") {
			this.refused = frame.reason;
		} else {
			this.peers = frame.peers;
		}
	}

	ping() {
		if (this.socket.readyState === WebSocket.OPEN) {
			this.socket.send("ping");
		}
	}

	send(body, to = null) {
		this.socket.send(JSON.stringify({ type: "send", to, body }));
	}

	/** Stops saying anything, as a phone with no signal does, but leaves the line up. */
	goSilent() {
		clearInterval(this.pinging);
	}

	leave() {
		this.socket.close(1000);
	}
}

/** Waits up to `seconds` for something to be so. */
async function until(what, isSo, seconds = 5) {
	const end = Date.now() + seconds * 1000;
	while (!isSo() && Date.now() < end) {
		await sleep(20);
	}
	check(what, isSo());
}

const response = await fetch(new URL("/v1/parties", server), {
	method: "POST",
	body: JSON.stringify({ version }),
});
const { code } = await response.json();
check(`made a party: ${code}`, response.status === 201);

const host = new Phone(code, "host");
await until("the host is in", () => host.peers.length === 0 && host.closed === 0);
const guests = ["ann", "bob", "cat"].map((name) => new Phone(code, name));
const [ann, bob, cat] = guests;
await until("everyone sees everyone", () =>
	[host, ...guests].every((phone) => phone.peers.length === 3),
);

const start = '{"start":{"_0":{"match":1,"seed":18446744073709551557}}}';
host.send(start);
await until("every guest gets the match's exact seed", () =>
	guests.every((guest) => guest.messages.at(-1) === `host: ${start}`),
);

const sentAt = performance.now();
ann.send('{"result":{}}');
await until("a result reaches the others", () =>
	[host, bob, cat].every((phone) => phone.messages.at(-1) === 'ann: {"result":{}}'),
);
console.log(`     in ${(performance.now() - sentAt).toFixed(0)} ms`);

bob.leave();
await until("the others see a guest leave", () => !host.peers.includes("bob"));
const bobAgain = new Phone(code, "bob");
await until("and come back", () => host.peers.includes("bob") && bobAgain.peers.length === 3);

// The host's messages every second are what let the room notice.
cat.goSilent();
const beats = setInterval(() => host.send('{"beat":{"epoch":1}}'), 1000);
await until("a phone that goes silent is let go", () => !host.peers.includes("cat"), 15);
clearInterval(beats);
check("the quiet but pinging phones stay", host.peers.join() === "ann,bob");

const lost = new Phone("ZZZZ", "lost");
await until("an unknown code is refused, in words", () => lost.refused === "unknown");

for (const phone of [host, ann, bobAgain]) {
	phone.leave();
}
await until("everyone can leave", () =>
	[host, ann, bobAgain].every((phone) => phone.closed === 1000),
);
