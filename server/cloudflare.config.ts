import { bindings, defineConfig, exports } from "cf/config";
import * as entrypoint from "./src/index.ts" with { type: "cf-worker" };

export default defineConfig({
	worker: {
		name: "two-thumbs-party",
		compatibilityDate: "2026-12-17",
		entrypoint,
		observability: {
			enabled: true,
			// Errors only: no line per request, so nobody's address or player ID is kept.
			logs: { enabled: true, invocationLogs: false },
			traces: { enabled: false },
			issues: { enabled: true },
		},
		env: {
			// Per address, so one phone can't fill the code space or try every code. A whole party
			// can share one address (a home's Wi-Fi), so joining leaves room for 16 phones.
			CREATE_LIMIT: bindings.rateLimit({ namespace: "1001", simple: { limit: 10, period: 60 } }),
			JOIN_LIMIT: bindings.rateLimit({ namespace: "1002", simple: { limit: 60, period: 60 } }),
		},
		exports: {
			PartyRoom: exports.durableObject({ storage: "sqlite" }),
		},
	},
});
