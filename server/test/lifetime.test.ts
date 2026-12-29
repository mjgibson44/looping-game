import { evictDurableObject, runDurableObjectAlarm, runInDurableObject } from "cloudflare:test";
import { afterEach, beforeEach, expect, it, vi } from "vite-plus/test";
import { CloseCode, REJOIN_WINDOW_MS, SILENCE_LIMIT_MS } from "../src/protocol.ts";
import { join, joinAll, newCode, room, settle, VERSION } from "./party.ts";

// Only the clock is faked: timers and the runtime's own ping times stay real.
beforeEach(() => {
	vi.useFakeTimers({ toFake: ["Date"] });
});
afterEach(() => {
	vi.useRealTimers();
});

function wait(milliseconds: number): void {
	vi.setSystemTime(Date.now() + milliseconds);
}

it("lets go of a phone that has gone silent", async () => {
	const [host, guest, lost] = await joinAll(await newCode(), "host", "guest", "lost");
	wait(SILENCE_LIMIT_MS - 1000);
	guest.send("still here");
	await settle(host, guest);
	expect(host.peers).toEqual(["guest", "lost"]);

	wait(2000);
	host.send("still here");
	await vi.waitFor(() => {
		expect(host.peers).toEqual(["guest"]);
		expect(lost.closed?.code).toBe(CloseCode.silent);
	});
	expect(guest.closed).toBeNull();
});

it("counts a ping as a sign of life, even across a sleep", async () => {
	vi.useRealTimers();
	const code = await newCode();
	const [host, quiet] = await joinAll(code, "host", "quiet");
	// As if both joined long ago: only the ping now says that the quiet phone is there.
	await runInDurableObject(room(code), (_, state) => {
		for (const socket of state.getWebSockets()) {
			const line: { player: string } = socket.deserializeAttachment();
			socket.serializeAttachment({ ...line, joinedAt: 0 });
		}
	});
	quiet.socket.send("ping");
	await vi.waitFor(() => expect(quiet.pongs).toEqual(["pong"]));
	await evictDurableObject(room(code));
	host.send("still here");
	await settle(host, quiet);
	expect(quiet.closed).toBeNull();
	expect(host.peers).toEqual(["quiet"]);
});

it("keeps an empty party's code for 20 minutes, then frees it", async () => {
	const code = await newCode();
	const host = await join(code, "host");
	host.socket.close(1000);
	const emptied = async () =>
		runInDurableObject(room(code), (_, state) => {
			const party = state.storage.kv.get<{ emptySince: number | null }>("party");
			return party !== undefined && party.emptySince !== null;
		});
	await vi.waitFor(async () => expect(await emptied()).toBe(true));

	wait(REJOIN_WINDOW_MS - 1000);
	await runDurableObjectAlarm(room(code));
	expect(await room(code).open(VERSION)).toBe(false);
	const back = await join(code, "host");
	expect(back.frames).toEqual([{ type: "welcome", peers: [] }]);

	back.socket.close(1000);
	await vi.waitFor(async () => expect(await emptied()).toBe(true));
	wait(REJOIN_WINDOW_MS);
	await runDurableObjectAlarm(room(code));
	expect((await join(code, "host")).frames).toMatchObject([{ reason: "unknown" }]);
	expect(await room(code).open(VERSION)).toBe(true);
});

it("never ends a party with someone in it", async () => {
	const code = await newCode();
	const host = await join(code, "host");
	wait(REJOIN_WINDOW_MS * 2);
	host.send("still here");
	await settle(host, await join(code, "guest"));
	await runDurableObjectAlarm(room(code));
	expect(await room(code).open(VERSION)).toBe(false);
	expect(host.closed).toBeNull();
});

it("frees the code of a party nobody ever joined", async () => {
	const code = await newCode();
	wait(REJOIN_WINDOW_MS);
	await runDurableObjectAlarm(room(code));
	expect((await join(code, "host")).frames).toMatchObject([{ reason: "unknown" }]);
});

it("stores a hash of each player's key, not the key", async () => {
	const code = await newCode();
	await join(code, "host", { key: "a-key-nobody-should-see" });
	const stored = await runInDurableObject(room(code), (_, state) =>
		JSON.stringify([...state.storage.kv.list()]),
	);
	expect(stored).toContain("host");
	expect(stored).not.toContain("a-key-nobody-should-see");
});
