import "server-only";

import { awardLine, AWARD_CATEGORIES, awardYears, type Award, type AwardCategory, type AwardFile, type AwardYear } from "@/domain/awards";
import { keysFor } from "@/domain/discovery";
import lists from "@/data/awards/lists.json";

const FILES = lists as unknown as Record<string, AwardFile>;

const years = new Map<string, AwardYear[]>();

/** Everything one category of an award has honored, newest year first. */
export function awardList(award: string, category: string): AwardYear[] {
  const key = `${award}/${category}`;
  const known = years.get(key) ?? awardYears(FILES[award] ?? {}, category);
  years.set(key, known);
  return known;
}

/** An award's categories that have a list. */
export const categoriesOf = (award: Award): AwardCategory[] => award.categories.filter((c) => awardList(award.slug, c.slug).length > 0);

/** One line on a book's page: "Won the Pulitzer Prize for Fiction, 2025". */
export interface BookAward {
  text: string;
  won: boolean;
  award: string;
  name: string;
  category: string;
  year: number;
}

let byBook: Map<string, BookAward[]> | null = null;

/** The awards a book won, then the ones it was up for, the best known first. */
export function awardsOf(book: { open_library_id: string | null; title: string; authors: string[] }): BookAward[] {
  if (!byBook) {
    byBook = new Map();
    for (const { award, category } of AWARD_CATEGORIES)
      for (const { year, entries } of awardList(award.slug, category.slug))
        for (const e of entries) {
          const line = { text: awardLine(award, category, year, e.won, "full"), won: e.won, award: award.slug, name: award.name, category: category.slug, year };
          for (const key of keysFor(e.workId, e.title, e.authors)) byBook.set(key, [...(byBook.get(key) ?? []), line]);
        }
  }
  const found = keysFor(book.open_library_id, book.title, book.authors).flatMap((k) => byBook?.get(k) ?? []);
  return [...new Set(found)].sort((a, b) => Number(b.won) - Number(a.won));
}
