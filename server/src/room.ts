import { DurableObject } from "cloudflare:workers";
import {
	CloseCode,
	FRAME_BURST,
	FRAMES_PER_SECOND,
	MAX_FRAME_LENGTH,
	MAX_PLAYERS,
	parseJoin,
	parseSend,
	REJOIN_WINDOW_MS,
	SILENCE_LIMIT_MS,
} from "./protocol.ts";
import type { Refusal, ServerFrame } from "./protocol.ts";

/** Players remembered in a party, here or not. Past this the ones who left first are forgotten. */
const MAX_SEATS = 64;

/** What a party must not forget while the object sleeps. */
interface Party {
	/** The version of the rules it plays (`PartyRules.protocolVersion`). */
	version: number;
	/** When the last player left, or null while someone is here. */
	emptySince: number | null;
	/** Everyone who has been in, by player ID: a hash of their key, and when they last came in. */
	seats: Record<string, { keyHash: string; joinedAt: number }>;
}

/** Kept with each socket, so it outlives a sleep. */
interface Line {
	player: string;
	joinedAt: number;
}

/**
 * One party: the phones joined with its code. It passes their messages on and says who is here.
 *
 * It knows nothing of the game. The phones decide who hosts, what is played and who wins, exactly
 * as they do over Game Center, so a change to the game needs no change here.
 *
 * The sockets are hibernatable: while nobody sends anything the object is put to sleep and costs
 * nothing, with every phone still connected. So whatever matters is in storage or in the sockets'
 * attachments, and the fields below may be lost at any time.
 */
export class PartyRoom extends DurableObject<Env> {
	/** Frames each phone may still send, for `FRAME_BURST`. */
	private readonly allowance = new WeakMap<WebSocket, { frames: number; at: number }>();
	/** When each phone last sent a message. Pings are timed by the runtime. */
	private readonly lastMessage = new WeakMap<WebSocket, number>();
	private lastSweep = 0;

	constructor(ctx: DurableObjectState, env: Env) {
		super(ctx, env);
		// Answered without waking the object.
		ctx.setWebSocketAutoResponse(new WebSocketRequestResponsePair("ping", "pong"));
	}

	/** Makes this code a party. False if it is one already. */
	async open(version: number): Promise<boolean> {
		if (this.party !== undefined) {
			return false;
		}
		const now = Date.now();
		this.save({ version, emptySince: now, seats: {} });
		await this.ctx.storage.setAlarm(now + REJOIN_WINDOW_MS);
		return true;
	}

	/** A phone joins: the Worker has checked that this is a WebSocket request. */
	override async fetch(request: Request): Promise<Response> {
		const join = parseJoin(request);
		if (join === null) {
			return new Response("Bad join request", { status: 400 });
		}
		const keyHash = await hash(join.key);

		// No awaits from here on, so two phones can't both take the last place.
		const { 0: client, 1: server } = new WebSocketPair();
		const party = this.party;
		const refusal = this.refusal(party, join.player, keyHash, join.version);
		if (party === undefined || refusal !== null) {
			server.accept();
			transmit(server, { type: "refused", reason: refusal ?? "unknown", version: party?.version });
			server.close(CloseCode.refused, refusal ?? "unknown");
			return new Response(null, { status: 101, webSocket: client });
		}

		const now = Date.now();
		party.emptySince = null;
		party.seats[join.player] = { keyHash, joinedAt: now };
		this.forgetOldSeats(party);
		this.save(party);

		// The player's old line, if they have one, is dead or about to be.
		const old = this.lines().filter(({ line }) => line.player === join.player);
		for (const { socket } of old) {
			socket.close(CloseCode.replaced, "replaced");
		}

		this.ctx.acceptWebSocket(server);
		server.serializeAttachment({ player: join.player, joinedAt: now } satisfies Line);
		transmit(server, { type: "welcome", peers: this.peers(join.player) });
		if (old.length === 0) {
			this.announce(server);
		}
		return new Response(null, { status: 101, webSocket: client });
	}

	override async webSocketMessage(socket: WebSocket, raw: string | ArrayBuffer): Promise<void> {
		// A phone that was let go can still have messages on the way.
		if (socket.readyState !== WebSocket.OPEN) {
			return;
		}
		const now = Date.now();
		this.lastMessage.set(socket, now);
		if (!this.spendFrame(socket, now)) {
			await this.drop(socket, CloseCode.flooding, "too many messages");
			return;
		}
		const frame = typeof raw === "string" && raw.length <= MAX_FRAME_LENGTH ? parseSend(raw) : null;
		if (frame === null) {
			await this.drop(socket, CloseCode.badFrame, "not a message");
			return;
		}

		const from = lineOf(socket).player;
		const message = JSON.stringify({
			type: "message",
			from,
			body: frame.body,
		} satisfies ServerFrame);
		for (const { socket: other, line } of this.lines()) {
			if (line.player !== from && (frame.to === null || frame.to === line.player)) {
				other.send(message);
			}
		}
		await this.sweep(now);
	}

	override async webSocketClose(socket: WebSocket): Promise<void> {
		await this.left(socket);
	}

	override async webSocketError(socket: WebSocket): Promise<void> {
		await this.left(socket);
	}

	/** Ends a party that has stood empty for `REJOIN_WINDOW_MS`, which frees its code. */
	override async alarm(): Promise<void> {
		const now = Date.now();
		this.lastSweep = 0;
		await this.sweep(now);
		const emptySince = this.party?.emptySince;
		if (emptySince === undefined) {
			return;
		}
		if (emptySince !== null && now >= emptySince + REJOIN_WINDOW_MS) {
			await this.ctx.storage.deleteAll();
			return;
		}
		await this.ctx.storage.setAlarm((emptySince ?? now) + REJOIN_WINDOW_MS);
	}

	// MARK: Players

	private get party(): Party | undefined {
		return this.ctx.storage.kv.get<Party>("party");
	}

	private save(party: Party): void {
		this.ctx.storage.kv.put("party", party);
	}

	private refusal(
		party: Party | undefined,
		player: string,
		keyHash: string,
		version: number,
	): Refusal | null {
		if (party === undefined) {
			return "unknown";
		}
		if (party.version !== version) {
			return "version";
		}
		const seat = party.seats[player];
		if (seat !== undefined && seat.keyHash !== keyHash) {
			return "taken";
		}
		return this.peers(player).length >= MAX_PLAYERS ? "full" : null;
	}

	/** The connected phones. */
	private lines(): Array<{ socket: WebSocket; line: Line }> {
		return this.ctx
			.getWebSockets()
			.filter((socket) => socket.readyState === WebSocket.OPEN)
			.map((socket) => ({ socket, line: lineOf(socket) }));
	}

	/** Everyone connected but `player`. */
	private peers(player: string): Array<string> {
		return this.lines()
			.map(({ line }) => line.player)
			.filter((id) => id !== player)
			.toSorted();
	}

	/** Tells every phone, but the one at `except`, who else is here. */
	private announce(except?: WebSocket): void {
		for (const { socket, line } of this.lines()) {
			if (socket !== except) {
				transmit(socket, { type: "peers", peers: this.peers(line.player) });
			}
		}
	}

	private async drop(socket: WebSocket, code: number, reason: string): Promise<void> {
		socket.close(code, reason);
		await this.left(socket);
	}

	/** A phone's line is gone: tells the others, unless the player is back on a new one. */
	private async left(socket: WebSocket): Promise<void> {
		const { player } = lineOf(socket);
		const lines = this.lines().filter((other) => other.socket !== socket);
		if (lines.some(({ line }) => line.player === player)) {
			return;
		}
		this.announce(socket);
		const party = this.party;
		if (lines.length > 0 || party === undefined || party.emptySince !== null) {
			return;
		}
		party.emptySince = Date.now();
		this.save(party);
		await this.ctx.storage.setAlarm(party.emptySince + REJOIN_WINDOW_MS);
	}

	/**
	 * Lets go of phones that have gone silent: one that loses its signal doesn't say goodbye.
	 * Runs at most once a second, when a message comes in. The host says "still here" every second,
	 * and if the host is the silent one, the phone that takes over does.
	 */
	private async sweep(now: number): Promise<void> {
		if (now - this.lastSweep < 1000) {
			return;
		}
		this.lastSweep = now;
		for (const { socket, line } of this.lines()) {
			const pinged = this.ctx.getWebSocketAutoResponseTimestamp(socket)?.getTime() ?? 0;
			const heard = Math.max(line.joinedAt, pinged, this.lastMessage.get(socket) ?? 0);
			if (now - heard > SILENCE_LIMIT_MS) {
				await this.drop(socket, CloseCode.silent, "silent");
			}
		}
	}

	private spendFrame(socket: WebSocket, now: number): boolean {
		const last = this.allowance.get(socket) ?? { frames: FRAME_BURST, at: now };
		const refill = ((now - last.at) / 1000) * FRAMES_PER_SECOND;
		const frames = Math.min(FRAME_BURST, last.frames + refill) - 1;
		this.allowance.set(socket, { frames, at: now });
		return frames >= 0;
	}

	private forgetOldSeats(party: Party): void {
		const here = new Set(this.lines().map(({ line }) => line.player));
		const gone = Object.entries(party.seats)
			.filter(([player]) => !here.has(player))
			.toSorted(([, a], [, b]) => a.joinedAt - b.joinedAt);
		const extra = Math.max(0, Object.keys(party.seats).length - MAX_SEATS);
		for (const [player] of gone.slice(0, extra)) {
			delete party.seats[player];
		}
	}
}

function isLine(value: unknown): value is Line {
	return typeof value === "object" && value !== null && "player" in value && "joinedAt" in value;
}

function lineOf(socket: WebSocket): Line {
	const line: unknown = socket.deserializeAttachment();
	if (!isLine(line)) {
		throw new Error("A socket without a player");
	}
	return line;
}

function transmit(socket: WebSocket, frame: ServerFrame): void {
	socket.send(JSON.stringify(frame));
}

async function hash(key: string): Promise<string> {
	const digest = await crypto.subtle.digest("SHA-256", new TextEncoder().encode(key));
	return Array.from(new Uint8Array(digest), (byte) => byte.toString(16).padStart(2, "0")).join("");
}
