import { expect, it, vi } from "vite-plus/test";
import { CloseCode, MAX_PLAYERS } from "../src/protocol.ts";
import { createParty, join, joinAll, newAddress, newCode, requestJoin, settle } from "./party.ts";

it("gives a new party a code, and lets players in with it", async () => {
	const response = await createParty();
	expect(response.status).toBe(201);
	const { code }: { code: string } = await response.json();
	const host = await join(code, "host");
	expect(host.frames).toEqual([{ type: "welcome", peers: [] }]);

	const guest = await join(code.toLowerCase(), "guest");
	expect(guest.frames).toEqual([{ type: "welcome", peers: ["host"] }]);
	await vi.waitFor(() => expect(host.peers).toEqual(["guest"]));
});

it("tells everyone when a player leaves", async () => {
	const [a, b, c] = await joinAll(await newCode(), "a", "b", "c");
	expect(c.peers).toEqual(["a", "b"]);
	b.socket.close(1000);
	await vi.waitFor(() => {
		expect(a.peers).toEqual(["c"]);
		expect(c.peers).toEqual(["a"]);
	});
});

it("says why a player isn't let in", async () => {
	const code = await newCode();
	await join(code, "host");
	// No party opens itself, so a code nobody was given (all but surely) has none.
	const cases = [
		{ phone: await join("ZZZZ", "lost"), refused: { reason: "unknown" } },
		{
			phone: await join(code, "old", { version: 3 }),
			refused: { reason: "version", version: 4 },
		},
		{
			phone: await join(code, "host", { key: "somebody-elses-key" }),
			refused: { reason: "taken", version: 4 },
		},
	];
	for (const { phone, refused } of cases) {
		expect(phone.frames).toEqual([{ type: "refused", ...refused }]);
	}
	await vi.waitFor(() => {
		for (const { phone, refused } of cases) {
			expect(phone.closed).toEqual({ code: CloseCode.refused, reason: refused.reason });
		}
	});
});

it("holds 16 players, and has room again when one leaves", async () => {
	const code = await newCode();
	const names = Array.from({ length: MAX_PLAYERS }, (_, index) => `player-${index}`);
	const phones = await joinAll(code, ...names);
	expect(phones.at(-1)!.peers).toHaveLength(MAX_PLAYERS - 1);
	expect((await join(code, "late")).frames).toMatchObject([{ type: "refused", reason: "full" }]);

	// One of the 16 coming back isn't a 17th.
	const back = await join(code, "player-3");
	expect(back.peers).toHaveLength(MAX_PLAYERS - 1);

	phones[0].socket.close(1000);
	await vi.waitFor(() => expect(back.peers).toHaveLength(MAX_PLAYERS - 2));
	expect((await join(code, "late")).peers).toHaveLength(MAX_PLAYERS - 1);
});

it("gives a player who connects again their place back, on the new line only", async () => {
	const code = await newCode();
	const [host, old] = await joinAll(code, "host", "guest");
	const before = host.frames.length;
	const back = await join(code, "guest");
	expect(back.peers).toEqual(["host"]);
	await vi.waitFor(() => expect(old.closed?.code).toBe(CloseCode.replaced));

	host.send("hello again");
	await settle(host, back);
	expect(back.messages[0]).toEqual(["host", "hello again"]);
	expect(old.messages).toEqual([]);
	// The others never saw the guest go.
	expect(host.frames.slice(before)).toEqual([]);
});

it("turns away requests that aren't proper", async () => {
	const code = await newCode();
	expect((await createParty("four")).status).toBe(400);
	expect((await requestJoin(code, "a", { headers: { Upgrade: "" } })).status).toBe(426);
	expect((await requestJoin(code, "a", { key: "short" })).status).toBe(400);
	expect((await requestJoin(code, "a", { version: "x" })).status).toBe(400);
	expect((await requestJoin(code, "no spaces")).status).toBe(400);
	expect((await requestJoin("ABCDE", "a")).status).toBe(400);
});

it("slows down an address that makes party after party", async () => {
	const address = newAddress();
	const statuses: Array<number> = [];
	for (let made = 0; made < 12; made++) {
		statuses.push((await createParty(4, address)).status);
	}
	expect(statuses.slice(0, 10)).toEqual(Array.from({ length: 10 }, () => 201));
	expect(statuses.at(-1)).toBe(429);
	expect((await createParty()).status).toBe(201);
});
