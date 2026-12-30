/**
 * Whether a reader can read what the catalog (Open Library) files a book as, and the title to
 * show it under. One work gathers every edition, so it can carry the title or the cover of a
 * translation, and a translation is sometimes filed as a book of its own ("Carl el
 * Mazmorrero"). Shared by an author's page and every row of suggestions.
 */
import { searchResultEdition } from "./covers";
import { bookKey, searchWords } from "./search";

// Words every other English title has and titles in other languages don't.
const ENGLISH = new Set(["the", "of", "and", "in", "to", "for", "on", "at", "with", "from", "by", "my", "is", "who", "when", "s"]);
const englishWords = (title: string) => title.toLowerCase().split(/[^\p{L}\p{N}]+/u).filter((w) => ENGLISH.has(w)).length;
/** Letters English titles don't use: another script, or accents. */
const foreignLetters = (title: string) => /[^\p{Script=Latin}\p{N}\p{P}\p{S}\p{Z}\p{M}]/u.test(title) || /[ąćęłńśźżščřžůěőűğışãõñß¿¡]/i.test(title);

// Small words of other languages that English titles don't borrow by themselves. Left out on
// purpose: "die", "de", "van", "con" and the like, which they do ("Die Trying", "Con Man").
const FOREIGN = new Set([
  "el", "la", "los", "las", "del", "una", "por", // Spanish
  "le", "les", "du", "des", "une", "et", "ou", // French
  "der", "das", "und", "ein", "eine", "dem", // German
  "il", "gli", "della", "dei", "delle", // Italian
  "os", "um", "uma", "dos", "das", // Portuguese
  "het", "een", // Dutch
]);

/** Reads as another language than English. Only for a book the catalog gives no language. */
export function looksForeign(title: string): boolean {
  if (foreignLetters(title)) return true;
  return englishWords(title) === 0 && searchWords(title).some((w) => FOREIGN.has(w));
}

/**
 * The title to list a work under. The catalog files works under their first title in any
 * language ("A Torre Negra") and offers an edition in the reader's ("The Waste Lands"), but that
 * edition is often named after the series or cut short ("The Dark Tower" for The Gunslinger), so
 * an English work keeps its own title unless the edition's reads as English and its own doesn't.
 */
export function workTitle(own: string, edition: string | null, lang: string): string {
  if (!edition || bookKey(own) === bookKey(edition)) return own;
  if (lang !== "eng") return edition;
  if (foreignLetters(own) && !foreignLetters(edition)) return edition;
  return englishWords(edition) > 0 && englishWords(own) === 0 && !within(own, edition) ? edition : own;
}

/**
 * The subtitle to show under `title`, the name a search result goes by. A work's subtitle can be a
 * translation's, like its title: The Waste Lands is filed as "A Torre Negra: As Terras Devastadas".
 * One in another language than the title, or that came with a title we replaced, gives way to the
 * edition's own subtitle or to none. One that reads as English stays, whatever the title.
 */
export function workSubtitle(doc: Record<string, unknown>, title: string, lang: string): string | null {
  const own = typeof doc.subtitle === "string" ? doc.subtitle.trim() : "";
  if (!own) return null;
  if (lang === "eng" && englishWords(own) > 0) return own;
  const workTitle = String(doc.title);
  const renamed = bookKey(workTitle) !== bookKey(title) && !within(workTitle, title);
  // "de" is left out of looksForeign for the sake of titles; a subtitle has only itself to lose.
  const translated = lang === "eng" && (looksForeign(own) || searchWords(own).includes("de")) && !looksForeign(title);
  return renamed || translated ? searchResultEdition(doc, lang).subtitle : own;
}

/** One title is the other with words around it: "Danse Macabre", "Stephen King's Danse Macabre". */
function within(a: string, b: string): boolean {
  const [x, y] = [searchWords(a).join(" "), searchWords(b).join(" ")].map((t) => ` ${t} `);
  return x.includes(y) || y.includes(x);
}

/** A search result's own title, and the one to show a reader of `lang`. */
export function titlesOf(doc: Record<string, unknown>, lang: string): { own: string; edition: string | null; title: string } {
  const own = String(doc.title).replace(/\s+/g, " ").trim().slice(0, 500);
  const edition = searchResultEdition(doc, lang).title;
  return { own, edition, title: workTitle(own, edition, lang) };
}

/**
 * False when the best edition the catalog has for this reader is in another language, or when
 * no edition says its language and the title isn't English. Ask the search for `editions` and
 * `editions.language` with the reader's language, or only the title can tell.
 */
export function inLanguage(doc: Record<string, unknown>, lang: string): boolean {
  const edition = (doc.editions as { docs?: { language?: unknown }[] } | undefined)?.docs?.[0];
  const languages = Array.isArray(edition?.language) ? edition.language : [];
  if (languages.length === 0) return lang !== "eng" || !looksForeign(titlesOf(doc, lang).title);
  return languages.includes(lang) || languages.includes("und") || languages.includes("mul");
}
