// What travels between a phone and the party server. README.md describes it for the apps.

/** The most players in a party: `PartyRules.maxPlayers` in the apps. */
export const MAX_PLAYERS = 16;
/** An empty party keeps its code this long, so players can come back: `PartyStore.rejoinWindow`. */
export const REJOIN_WINDOW_MS = 20 * 60 * 1000;
/** A phone that has sent nothing for this long is gone. Phones send "ping" every 2 seconds. */
export const SILENCE_LIMIT_MS = 8000;
/** The longest frame a phone may send, in characters. The largest message is a match's full table. */
export const MAX_FRAME_LENGTH = 256 * 1024;
/** A phone may send this many frames at once, and this many a second after that. */
export const FRAME_BURST = 120;
export const FRAMES_PER_SECOND = 30;

/** Why the server closed a phone's line. */
export const CloseCode = {
	/** The phone sent something that isn't a frame. */
	badFrame: 4000,
	/** The same player connected again; the new line has taken over. */
	replaced: 4001,
	/** Nothing heard for `SILENCE_LIMIT_MS`. */
	silent: 4002,
	/** Too many frames. */
	flooding: 4003,
	/** Not let in: a `refused` frame, sent first, says why. */
	refused: 4004,
} as const;

/** Why a phone isn't let in. */
export type Refusal =
	/** No party has this code. */
	| "unknown"
	/** The party plays another version of the rules (`PartyRules.protocolVersion`). */
	| "version"
	| "full"
	/** Someone else in this party has this player ID. */
	| "taken";

export type ServerFrame =
	/** First, once: who else is here. */
	| { type: "welcome"; peers: Array<string> }
	/** The other players connected now. Sent whenever that changes. */
	| { type: "peers"; peers: Array<string> }
	/** A message from another player. The server fills in `from`, so it can't be faked. */
	| { type: "message"; from: string; body: string }
	/** Not let in; the line closes. `version` is the party's. */
	| { type: "refused"; reason: Refusal; version?: number };

export interface SendFrame {
	/** One player, or everyone else when null. */
	to: string | null;
	/**
	 * The apps' message, as a string the server never reads. It must stay a string: a match's seed
	 * is a 64-bit number, which JavaScript would round if it parsed it.
	 */
	body: string;
}

/** The frame in `raw`, or null if it isn't one. */
export function parseSend(raw: string): SendFrame | null {
	let value: unknown;
	try {
		value = JSON.parse(raw);
	} catch {
		return null;
	}
	if (typeof value !== "object" || value === null || !("type" in value) || !("body" in value)) {
		return null;
	}
	const { type, body } = value;
	const to = "to" in value ? value.to : null;
	if (type !== "send" || typeof body !== "string" || (to !== null && typeof to !== "string")) {
		return null;
	}
	return { to, body };
}

export interface JoinRequest {
	player: string;
	/** The phone's secret, which proves it is the same player when it comes back. */
	key: string;
	version: number;
}

const PLAYER_PATTERN = /^[\w.:-]{1,64}$/;
const KEY_PATTERN = /^Bearer ([\w.~+/=-]{16,128})$/;

/** Who is asking to join, or null if the request doesn't say so properly. */
export function parseJoin(request: Request): JoinRequest | null {
	const query = new URL(request.url).searchParams;
	const player = query.get("player") ?? "";
	const key = KEY_PATTERN.exec(request.headers.get("Authorization") ?? "")?.[1];
	const version = parseVersion(Number(query.get("version") ?? Number.NaN));
	if (!PLAYER_PATTERN.test(player) || key === undefined || version === null) {
		return null;
	}
	return { player, key, version };
}

export function parseVersion(value: unknown): number | null {
	return Number.isInteger(value) && Number(value) >= 1 && Number(value) <= 1_000_000
		? Number(value)
		: null;
}
