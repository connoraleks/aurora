/**
 * Client-side profanity filter (App Store guideline 1.2 "filter objectionable material").
 * Applied when displaying other people's text if the viewer's profile has
 * filter_profanity on. The stored text is never changed.
 */

// Swear words and slurs in the forms people type, whole words only, so "Scunthorpe"-style false
// positives are avoided. The iPhone app has the same list (moderation.test.ts holds them together).
export const BLOCKLIST = [
  "fuck", "fucks", "fucked", "fucker", "fuckers", "fucking", "fuckin", "motherfucker", "motherfuckers",
  "motherfucking", "shit", "shits", "shitty", "bullshit", "bitch", "bitches", "cunt", "cunts", "asshole",
  "assholes", "arsehole", "arseholes", "bastard", "bastards", "dick", "dicks", "dickhead", "dickheads",
  "cocksucker", "cocksuckers", "twat", "twats", "wanker", "wankers", "pussy", "slut",
  "sluts", "slutty", "whore", "whores", "blowjob", "blowjobs", "handjob", "handjobs", "dumbass", "dumbasses",
  "nigger", "niggers", "nigga", "niggas", "faggot", "faggots", "fag", "fags", "dyke", "dykes", "tranny",
  "trannies", "retard", "retards", "retarded", "kike", "kikes", "spic", "spics", "gook", "gooks", "wetback",
  "wetbacks", "paki", "pakis", "raghead", "ragheads", "towelhead", "towelheads", "kys",
];

// Words that are also names. Capitalized they are left alone, because in a book app that is
// nearly always a title or an author ("Moby-Dick", "Philip K. Dick", "Gentleman Bastard", "Van Dyke").
// Keep in step with DiscussionCopy.display in ios/Aurora/Services/SocialAPI.swift.
export const ALSO_NAMES = new Set(["dick", "bastard", "dyke"]);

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
