const CODE_ALPHABET = /^[ABCDEFGHJKMNPQRSTUVWXYZ23456789]{10}$/;

/** Accept codes typed with spaces, dashes or lower case. */
export function normalizeInviteCode(input: string): string {
  return input.toUpperCase().replace(/[^A-Z0-9]/g, "");
}

export function isWellFormedInviteCode(input: string): boolean {
  return CODE_ALPHABET.test(normalizeInviteCode(input));
}

/** Show as XXXXX-XXXXX for easier reading aloud. */
export function formatInviteCode(code: string): string {
  const c = normalizeInviteCode(code);
  return c.length === 10 ? `${c.slice(0, 5)}-${c.slice(5)}` : c;
}
