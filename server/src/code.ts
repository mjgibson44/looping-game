// A party's code, as in the apps (`PartyCode`): four letters, no I or O, which read as 1 and 0.

const ALPHABET = "ABCDEFGHJKLMNPQRSTUVWXYZ";
const LENGTH = 4;
const CODE_PATTERN = new RegExp(`^[${ALPHABET}]{${LENGTH}}$`);

export function randomCode(): string {
	let code = "";
	while (code.length < LENGTH) {
		for (const byte of crypto.getRandomValues(new Uint8Array(8))) {
			// 240 is the last multiple of 24 that fits in a byte: past it, early letters would come
			// up more often.
			if (byte < 240 && code.length < LENGTH) {
				code += ALPHABET[byte % ALPHABET.length];
			}
		}
	}
	return code;
}

/** The code in `text` (any case, spaces ignored), or null if it isn't one. */
export function normalizeCode(text: string): string | null {
	const code = text.toUpperCase().replaceAll(/\s/g, "");
	return CODE_PATTERN.test(code) ? code : null;
}
