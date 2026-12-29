import { normalizeCode, randomCode } from "./code.ts";
import { parseJoin, parseVersion } from "./protocol.ts";

export { PartyRoom } from "./room.ts";

/** Codes tried before giving up. There are 331,776, so even a second try is rare. */
const CODE_ATTEMPTS = 10;

export default {
	async fetch(request, env, ctx): Promise<Response> {
		const { pathname } = new URL(request.url);
		const address = request.headers.get("CF-Connecting-IP") ?? "unknown";

		if (pathname === "/health") {
			return new Response("ok");
		}

		if (pathname === "/v1/parties") {
			if (request.method !== "POST") {
				return failure(405, "Use POST");
			}
			if (!(await env.CREATE_LIMIT.limit({ key: address })).success) {
				return failure(429, "Too many parties. Wait a minute.");
			}
			const version = await versionIn(request);
			if (version === null) {
				return failure(400, 'Expected {"version": <number>}');
			}
			for (let attempt = 0; attempt < CODE_ATTEMPTS; attempt++) {
				const code = randomCode();
				if (await ctx.exports.PartyRoom.getByName(code).open(version)) {
					return Response.json({ code }, { status: 201 });
				}
			}
			return failure(503, "No free code. Try again.");
		}

		const typed = /^\/v1\/parties\/([^/]+)\/socket$/.exec(pathname)?.[1];
		if (typed !== undefined) {
			if (request.headers.get("Upgrade")?.toLowerCase() !== "websocket") {
				return failure(426, "Expected a WebSocket");
			}
			const code = normalizeCode(typed);
			if (code === null || parseJoin(request) === null) {
				return failure(400, "Bad join request");
			}
			if (!(await env.JOIN_LIMIT.limit({ key: address })).success) {
				return failure(429, "Too many tries. Wait a minute.");
			}
			return ctx.exports.PartyRoom.getByName(code).fetch(request);
		}

		return failure(404, "Not found");
	},
} satisfies ExportedHandler<Env>;

async function versionIn(request: Request): Promise<number | null> {
	try {
		const body: { version?: unknown } | null = await request.json();
		return parseVersion(body?.version);
	} catch {
		return null;
	}
}

function failure(status: number, error: string): Response {
	return Response.json({ error }, { status });
}
