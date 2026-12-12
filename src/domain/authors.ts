/**
 * Cleaning up a book's author list.
 *
 * Open Library lists a translated book's authors in every script it has seen, plus any
 * joint credit a cataloguer typed in. "Roadside Picnic" comes back as
 * ["Аркадий Стругацкий", "Борис Стругацкий", "Arkady and Boris Strugatsky"]. A reader of
 * an English (or other Latin-script) app should see "Arkady Strugatsky, Boris Strugatsky".
 *
 * Pure functions, so they're tested without the network. The same rules run in SQL in
 * migration 20261214000500_clean_book_authors.sql to repair books already saved.
 */

/** Languages (Open Library MARC codes) whose readers get names in their own script, as listed. */
const NON_LATIN_LANGUAGES = new Set(["rus", "jpn", "chi", "kor", "gre", "heb", "ara"]);

const LATIN = /\p{Script=Latin}/u;
const CYRILLIC = /\p{Script=Cyrillic}/u;
const LETTER = /\p{L}/u;

const hasLatin = (name: string) => LATIN.test(name);
/** A name written in a script other than Latin (no Latin letters at all). */
const isNonLatin = (name: string) => LETTER.test(name) && !hasLatin(name);

// Russian names, romanized the way English publishers usually do ("Стругацкий" →
// "Strugatsky", "Фёдор" → "Fyodor", "Толстой" → "Tolstoy").
const CYRILLIC_TO_LATIN: Record<string, string> = {
  а: "a", б: "b", в: "v", г: "g", д: "d", е: "e", ё: "yo", ж: "zh", з: "z", и: "i", й: "y",
  к: "k", л: "l", м: "m", н: "n", о: "o", п: "p", р: "r", с: "s", т: "t", у: "u", ф: "f",
  х: "kh", ц: "ts", ч: "ch", ш: "sh", щ: "shch", ъ: "", ы: "y", ь: "", э: "e", ю: "yu", я: "ya",
  // Ukrainian and Belarusian letters.
  є: "ye", і: "i", ї: "yi", ґ: "g", ў: "u",
};

/** A Cyrillic name in Latin letters. Other scripts are returned unchanged. */
export function transliterate(name: string): string {
  // "-ий" and "-ый" endings read as "-y" in English ("Аркадий" → "Arkady").
  const words = name.replace(/([ИиЫы])[Йй](?=$|[^\p{L}])/gu, (_, vowel: string) => (vowel === vowel.toUpperCase() ? "Y" : "y"));
  return Array.from(words)
    .map((ch) => {
      const lower = ch.toLowerCase();
      const latin = CYRILLIC_TO_LATIN[lower];
      if (latin === undefined) return ch;
      return ch !== lower && latin ? latin[0].toUpperCase() + latin.slice(1) : latin;
    })
    .join("");
}

/** Lowercase, accents and punctuation stripped: "Arkadiĭ Strugat͡skiĭ" → "arkadii strugatskii". */
export function nameKey(name: string): string {
  return name
    .normalize("NFKD")
    .replace(/\p{M}/gu, "")
    .toLowerCase()
    .replace(/[^\p{L}\p{N}]+/gu, " ")
    .trim();
}

function editDistance(a: string, b: string): number {
  let prev = Array.from({ length: b.length + 1 }, (_, j) => j);
  for (let i = 1; i <= a.length; i++) {
    const row = [i];
    for (let j = 1; j <= b.length; j++) {
      row[j] = Math.min(prev[j] + 1, row[j - 1] + 1, prev[j - 1] + (a[i - 1] === b[j - 1] ? 0 : 1));
    }
    prev = row;
  }
  return prev[b.length];
}

/**
 * Whether a romanized name is the same person as a name already in Latin letters.
 * Romanizations drift ("Strugatskiy", "Strugatski", "Strugatsky"), so each word may be a
 * couple of letters off; the words must otherwise line up.
 */
function sameRomanizedName(romanized: string, latin: string): boolean {
  const a = nameKey(romanized).split(" ").filter(Boolean);
  const b = nameKey(latin).split(" ").filter(Boolean);
  if (!a.length || a.length !== b.length) return false;
  return a.every((word, i) => editDistance(word, b[i]) <= Math.max(1, Math.floor(Math.min(word.length, b[i].length) / 4)));
}

/**
 * A joint credit split into people: "Arkady and Boris Strugatsky" → ["Arkady Strugatsky",
 * "Boris Strugatsky"]; "Ilf & Petrov" → ["Ilf", "Petrov"]. Anything else comes back alone.
 */
export function splitJointCredit(name: string): string[] {
  const parts = name.split(/\s+(?:and|&|и)\s+/i).map((p) => p.trim()).filter(Boolean);
  if (parts.length !== 2) return [name];
  const [first, second] = parts;
  const secondWords = second.split(/\s+/);
  // "Arkady and Boris Strugatsky": a lone first name shares the second person's surname.
  if (!/\s/.test(first) && secondWords.length >= 2 && /^\p{Lu}/u.test(first)) {
    return [`${first} ${secondWords[secondWords.length - 1]}`, second];
  }
  return [first, second];
}

/**
 * The author list a reader of `lang` (a MARC code, "eng" by default) should see: joint
 * credits split into people, the same person listed once, and, for Latin-script readers,
 * names in Latin letters (Cyrillic ones romanized when no Latin spelling is listed).
 */
export function cleanAuthors(names: readonly string[], lang = "eng", max = 10): string[] {
  const listed = names.map((n) => n.replace(/\s+/g, " ").trim()).filter(Boolean);
  const people = listed.flatMap(splitJointCredit);
  const out: string[] = [];
  const add = (name: string) => {
    if (!out.some((n) => nameKey(n) === nameKey(name))) out.push(name);
  };

  if (NON_LATIN_LANGUAGES.has(lang)) {
    people.forEach(add);
    return out.slice(0, max);
  }

  // Latin spellings first, in the order given; then anyone listed only in another script.
  people.filter((n) => !isNonLatin(n)).forEach(add);
  const latinCount = out.length;
  for (const name of people.filter(isNonLatin)) {
    if (CYRILLIC.test(name)) {
      const romanized = transliterate(name);
      if (!out.some((n) => sameRomanizedName(romanized, n))) add(romanized);
    } else if (latinCount === 0) {
      // Japanese, Chinese…: no romanization to compare, so keep them only when nothing
      // else names the author.
      add(name);
    }
  }
  return out.slice(0, max);
}
