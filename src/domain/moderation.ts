/**
 * Client-side profanity filter (App Store guideline 1.2 "filter objectionable material").
 * Applied when displaying other people's text if the viewer's profile has
 * filter_profanity on. The stored text is never changed.
 */

// Deliberately short and conservative; extend as needed. Matches whole words only,
// so "Scunthorpe"-style false positives are avoided.
const BLOCKLIST = ["fuck", "fucking", "shit", "bitch", "cunt", "asshole", "bastard", "dick", "motherfucker", "slut", "whore"];

const pattern = new RegExp(`\\b(${BLOCKLIST.join("|")})\\b`, "gi");

export function maskProfanity(text: string): string {
  return text.replace(pattern, (word) => word[0] + "•".repeat(word.length - 1));
}

export function containsProfanity(text: string): boolean {
  pattern.lastIndex = 0;
  const found = pattern.test(text);
  pattern.lastIndex = 0;
  return found;
}

export function displayText(text: string, filterOn: boolean): string {
  return filterOn ? maskProfanity(text) : text;
}
