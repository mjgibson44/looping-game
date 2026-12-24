import { evictDurableObject } from "cloudflare:test";
import { expect, it, vi } from "vite-plus/test";
import { CloseCode, FRAME_BURST, MAX_FRAME_LENGTH } from "../src/protocol.ts";
import { joinAll, newCode, room, settle } from "./party.ts";

it("passes a message to everyone else, or to one player", async () => {
	const [a, b, c] = await joinAll(await newCode(), "a", "b", "c");
	a.send("to all");
	a.send("to b", "b");
	a.send("to nobody here", "z");
	a.send("to myself", "a");
	await settle(a, b);
	await settle(a, c);
	expect(b.messages.slice(0, 2)).toEqual([
		["a", "to all"],
		["a", "to b"],
	]);
	expect(c.messages[0]).toEqual(["a", "to all"]);
	expect(c.messages).toHaveLength(2);
	expect(a.messages).toEqual([]);
});

it("keeps each player's messages in order", async () => {
	const [a, b] = await joinAll(await newCode(), "a", "b");
	const sent = Array.from({ length: 100 }, (_, index) => `message ${index}`);
	for (const body of sent) {
		a.send(body);
	}
	await settle(a, b);
	expect(b.messages.slice(0, 100).map(([, body]) => body)).toEqual(sent);
});

it("passes a match's 64-bit seed on exactly, whatever the message holds", async () => {
	const [a, b] = await joinAll(await newCode(), "a", "b");
	// JavaScript would round this seed to 18446744073709552000.
	const start = String.raw`{"start":{"_0":{"match":1,"seed":18446744073709551557,"name":"Zoë 🎲 \"Z\""}}}`;
	a.send(start);
	await settle(a, b);
	expect(b.messages[0]).toEqual(["a", start]);
});

it("fills in the sender itself", async () => {
	const [a, b] = await joinAll(await newCode(), "a", "b");
	a.socket.send(JSON.stringify({ type: "send", from: "host", to: null, body: "I'm the host" }));
	await settle(a, b);
	expect(b.messages[0]).toEqual(["a", "I'm the host"]);
});

it("keeps parties apart", async () => {
	const [a, b] = await joinAll(await newCode(), "a", "b");
	const [other, friend] = await joinAll(await newCode(), "a", "c");
	other.send("our secret");
	await settle(other, friend);
	await settle(a, b);
	expect(b.messages).toHaveLength(1);
});

it("carries on after the room has slept", async () => {
	const code = await newCode();
	const [a, b, c] = await joinAll(code, "a", "b", "c");
	await evictDurableObject(room(code));
	a.send("still here?");
	await settle(a, b);
	expect(b.messages[0]).toEqual(["a", "still here?"]);

	await evictDurableObject(room(code));
	c.socket.close(1000);
	await vi.waitFor(() => expect(a.peers).toEqual(["b"]));
});

it("closes the line of a phone that sends nonsense, too much or too often", async () => {
	const nonsense: Array<string | ArrayBuffer> = [
		"hello",
		"null",
		'{"type":"send"}',
		'{"type":"send","body":{"beat":1}}',
		'{"type":"send","to":7,"body":""}',
		new ArrayBuffer(4),
		JSON.stringify({ type: "send", body: "x".repeat(MAX_FRAME_LENGTH) }),
	];
	const names = nonsense.map((_, index) => `bad-${index}`);
	const [host, flood, ...bad] = await joinAll(await newCode(), "host", "flood", ...names);
	for (const [index, phone] of bad.entries()) {
		phone.socket.send(nonsense[index]);
	}
	for (let sent = 0; sent < FRAME_BURST * 2; sent++) {
		flood.send(`${sent}`);
	}
	await vi.waitFor(() => {
		expect(bad.map((phone) => phone.closed?.code)).toEqual(bad.map(() => CloseCode.badFrame));
		expect(flood.closed?.code).toBe(CloseCode.flooding);
		expect(host.peers).toEqual([]);
	});
	expect(host.messages.length).toBeLessThan(FRAME_BURST * 2);
});
