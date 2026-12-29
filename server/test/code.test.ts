import { expect, it } from "vite-plus/test";
import { normalizeCode, randomCode } from "../src/code.ts";

it("makes codes of four letters, never I or O", () => {
	const codes = Array.from({ length: 5000 }, randomCode);
	for (const code of codes) {
		expect(code).toMatch(/^[A-HJ-NP-Z]{4}$/);
	}
	expect(new Set(codes.join("")).size).toBe(24);
});

it("reads a code however it is typed", () => {
	expect(normalizeCode("ab cd ")).toBe("ABCD");
	for (const wrong of ["ABC", "ABCDE", "ABIO", "AB1D", ""]) {
		expect(normalizeCode(wrong)).toBeNull();
	}
});
