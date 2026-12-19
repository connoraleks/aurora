/**
 * Client-side profanity filter (App Store guideline 1.2 "filter objectionable material").
 * Applied when displaying other people's text if the viewer's profile has
 * filter_profanity on. The stored text is never changed.
 */

// Deliberately short and conservative; extend as needed. Matches whole words only,
// so "Scunthorpe"-style false positives are avoided.
const BLOCKLIST = ["fuck", "fucking", "shit", "bitch", "cunt", "asshole", "bastard", "dick", "motherfucker", "slut", "whore"];

// Words that are also names. Capitalized they are left alone, because in a book app that is
// nearly always a title or an author ("Moby-Dick", "Philip K. Dick", "Gentleman Bastard").
// Keep in step with DiscussionCopy.display in ios/Aurora/Services/SocialAPI.swift.
const ALSO_NAMES = new Set(["dick", "bastard"]);

const pattern = new RegExp(`\\b(${BLOCKLIST.join("|")})\\b`, "gi");

const isName = (word: string) => ALSO_NAMES.has(word.toLowerCase()) && word[0] !== word[0].toLowerCase();

export function maskProfanity(text: string): string {
  return text.replace(pattern, (word) => (isName(word) ? word : word[0] + "•".repeat(word.length - 1)));
}

export function containsProfanity(text: string): boolean {
  return maskProfanity(text) !== text;
}

export function displayText(text: string, filterOn: boolean): string {
  return filterOn ? maskProfanity(text) : text;
}
