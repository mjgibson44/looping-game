import { exports } from "cloudflare:workers";
import { vi } from "vite-plus/test";
import type { ServerFrame } from "../src/protocol.ts";

/** The rules version the test phones play. */
export const VERSION = 4;

let addresses = 0;

/** An address of its own, so one test doesn't use up another's rate limit. */
export function newAddress(): string {
	addresses += 1;
	return `address-${addresses}`;
}

export async function createParty(version: unknown = VERSION, address = newAddress()) {
	return exports.default.fetch("https://party.test/v1/parties", {
		method: "POST",
		headers: { "CF-Connecting-IP": address },
		body: JSON.stringify({ version }),
	});
}

export async function newCode(): Promise<string> {
	const { code }: { code: string } = await (await createParty()).json();
	return code;
}

export function room(code: string) {
	return exports.PartyRoom.getByName(code);
}

interface JoinOptions {
	key?: string;
	version?: number | string;
	address?: string;
	headers?: Record<string, string>;
}

export async function requestJoin(
	code: string,
	player: string,
	options: JoinOptions = {},
): Promise<Response> {
	const query = new URLSearchParams({ player, version: String(options.version ?? VERSION) });
	return exports.default.fetch(
		`https://party.test/v1/parties/${encodeURIComponent(code)}/socket?${query}`,
		{
			headers: {
				Upgrade: "websocket",
				Authorization: `Bearer ${options.key ?? `key-of-${player}-0123456789`}`,
				"CF-Connecting-IP": options.address ?? newAddress(),
				...options.headers,
			},
		},
	);
}

/** One phone's end of the line. */
export class Phone {
	readonly frames: Array<ServerFrame> = [];
	readonly pongs: Array<string> = [];
	closed: { code: number; reason: string } | null = null;

	constructor(
		readonly player: string,
		readonly socket: WebSocket,
	) {
		socket.addEventListener("message", ({ data }) => {
			const text = String(data);
			if (text === "pong") {
				this.pongs.push(text);
			} else {
				const frame: ServerFrame = JSON.parse(text);
				this.frames.push(frame);
			}
		});
		socket.addEventListener("close", ({ code, reason }) => {
			this.closed = { code, reason };
		});
		socket.accept();
	}

	send(body: string, to: string | null = null): void {
		this.socket.send(JSON.stringify({ type: "send", to, body }));
	}

	/** Who sent what, in the order it came. */
	get messages(): Array<[from: string, body: string]> {
		return this.frames.flatMap((frame): Array<[string, string]> =>
			frame.type === "message" ? [[frame.from, frame.body]] : [],
		);
	}

	/** Who the server last said is here. */
	get peers(): Array<string> | undefined {
		return this.frames.flatMap((frame) => ("peers" in frame ? [frame.peers] : [])).at(-1);
	}
}

export async function join(code: string, player: string, options?: JoinOptions): Promise<Phone> {
	const response = await requestJoin(code, player, options);
	if (response.webSocket === null) {
		throw new Error(`${player} got ${response.status}: ${await response.text()}`);
	}
	const phone = new Phone(player, response.webSocket);
	await vi.waitFor(() => {
		if (phone.frames.length === 0) {
			throw new Error(`${player} has heard nothing`);
		}
	});
	return phone;
}

export async function joinAll(code: string, ...players: Array<string>): Promise<Array<Phone>> {
	const phones: Array<Phone> = [];
	for (const player of players) {
		// One after another, so everyone's arrival is in a known order.
		phones.push(await join(code, player));
	}
	return phones;
}

/** Waits until everything `from` has sent so far has been handled. */
export async function settle(from: Phone, to: Phone): Promise<void> {
	const mark = `settled ${crypto.randomUUID()}`;
	from.send(mark, to.player);
	await vi.waitFor(() => {
		if (!to.messages.some(([, body]) => body === mark)) {
			throw new Error("not settled");
		}
	});
}
