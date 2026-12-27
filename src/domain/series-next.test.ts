import { describe, expect, it } from "vitest";
import { friendsReason, matchKey, seriesHint, type SeriesHint, type Suggestion, type SuggestionPerson } from "./discovery";
import { lovedSeriesReason, nextPosition, seriesReached, stepFor, stepKey, swapSkips } from "./series-next";

const DCC = ["Dungeon Crawler Carl", "Carl’s Doomsday Scenario", "The Dungeon Anarchist’s Cookbook", "The Gate of the Feral Gods", "The Butcher’s Masquerade", "The Eye of the Bedlam Bride", "This Inevitable Ruin", "A Parade of Horribles"];
const place = (title: string): SeriesHint | null =>
  DCC.includes(title) ? { name: "Dungeon Crawler Carl", position: DCC.indexOf(title) + 1 } : seriesHint(title);

const person = (name: string, rating = 10): SuggestionPerson => ({ username: name.toLowerCase(), displayName: name, avatarUrl: null, rating });
const book = (title: string, people: SuggestionPerson[] = [], over: Partial<Suggestion> = {}): Suggestion => ({
  key: matchKey(null, title, ["Matt Dinniman"]),
  bookId: null,
  candidate: { title, subtitle: null, authors: ["Matt Dinniman"], coverUrl: null, publishedYear: null, pageCount: null, isbn13: null, openLibraryId: null, googleBooksId: null },
  reason: people.length ? friendsReason(people) : "",
  people,
  rating: null,
  pages: null,
  moods: [],
  genres: [],
  social: null,
  ...over,
});

const shelf = (titles: string[], status = "finished", over = {}) =>
  titles.map((title) => ({
    id: title,
    status,
    updated_at: "2026-12-24",
    book: { title, authors: ["Matt Dinniman"], series_name: place(title)?.name ?? null, series_position: place(title)?.position ?? null, series_count: 9 },
    ...over,
  }));

/** The friends row for somebody with this shelf, when every book of the series can be found. */
function friendsRow(items: Suggestion[], read: Parameters<typeof seriesReached>[0], missing = false) {
  const { progress } = seriesReached(read);
  const found = new Map(
    DCC.map((t, i) => [stepKey({ name: "Dungeon Crawler Carl", position: i + 1 }), missing ? null : book(t)] as const),
  );
  return swapSkips(items, (s) => place(s.candidate.title), progress, found, (step, _, people) => lovedSeriesReason(people, step))
    .map((s) => `${s.candidate.title}: ${s.reason}`);
}

describe("a friend's later book in a series", () => {
  const ruin = book("This Inevitable Ruin", [person("Maya")]);

  it("becomes the first book for somebody new to the series", () => {
    expect(friendsRow([ruin], [])).toEqual(["Dungeon Crawler Carl: Book 1 of a series Maya loves"]);
  });

  it("becomes the next book for somebody partway through", () => {
    expect(friendsRow([ruin], shelf(DCC.slice(0, 5)))).toEqual(["The Eye of the Bedlam Bride: Next for you in a series Maya loves"]);
    expect(friendsRow([ruin], [...shelf(DCC.slice(0, 4)), ...shelf([DCC[4]], "reading")])).toEqual([
      "The Eye of the Bedlam Bride: Next for you in a series Maya loves",
    ]);
  });

  it("stays itself when it is the next one", () => {
    expect(friendsRow([ruin], shelf(DCC.slice(0, 6)))).toEqual(["This Inevitable Ruin: Maya rated it 5★"]);
  });

  it("doesn't count books only on the want-to-read list, or given up on", () => {
    expect(friendsRow([ruin], [...shelf(DCC.slice(0, 5), "want_to_read"), ...shelf([DCC[5]], "did_not_finish")])).toEqual([
      "Dungeon Crawler Carl: Book 1 of a series Maya loves",
    ]);
  });

  it("is left out when the right book can't be found", () => {
    expect(friendsRow([ruin, book("Dune", [person("Sam", 9)])], [], true)).toEqual(["Dune: Sam rated it 4.5★"]);
  });
});

describe("several books of one series", () => {
  it("come down to one card naming everybody", () => {
    const row = [book(DCC[6], [person("Maya")]), book("Dune", [person("Ava", 8)]), book(DCC[3], [person("Sam"), person("Maya")]), book(DCC[2], [person("Jo"), person("Kim")])];
    expect(friendsRow(row, [])).toEqual([
      "Dungeon Crawler Carl: Book 1 of a series Maya, Sam and 2 others love",
      "Dune: Ava rated it 4★",
    ]);
  });

  it("keep the first book's own rating when nobody else is added", () => {
    const first = book(DCC[0], [person("Maya", 9)]);
    expect(friendsRow([first, book(DCC[6], [person("Maya")])], [])).toEqual(["Dungeon Crawler Carl: Maya rated it 4.5★"]);
    expect(friendsRow([book(DCC[6], [person("Maya")]), first], [])).toEqual(["Dungeon Crawler Carl: Maya rated it 4.5★"]);
    expect(friendsRow([book(DCC[6], [person("Sam")]), first], [])).toEqual(["Dungeon Crawler Carl: Book 1 of a series Maya and Sam love"]);
  });
});

describe("how far a reader has got", () => {
  it("counts a book under the reader's own series and the catalog's", () => {
    const own = shelf(DCC.slice(0, 2), "finished").map((e) => ({ ...e, series_name: "Carl and Donut", series_position: DCC.indexOf(e.id) + 1 }));
    const { progress, info } = seriesReached(own);
    expect([...progress]).toEqual([["carlanddonut", 2], ["dungeoncrawlercarl", 2]]);
    expect([...info.keys()]).toEqual(["carlanddonut"]);
  });

  it("knows a book the reader said is in no series, without offering to continue it", () => {
    const { progress, info } = seriesReached(shelf([DCC[0]], "finished", { series_name: "" }));
    expect(progress.get("dungeoncrawlercarl")).toBe(1);
    expect(info.size).toBe(0);
  });

  it("goes on to the next whole number", () => {
    expect([nextPosition(undefined), nextPosition(2), nextPosition(3.1)]).toEqual([1, 3, 4]);
  });
});

describe("stepFor", () => {
  it("leaves first books, next books and books in no series alone", () => {
    const progress = new Map([["dungeoncrawlercarl", 5]]);
    expect(stepFor(null, progress)).toBeNull();
    expect(stepFor({ name: "Mistborn", position: 1 }, progress)).toBeNull();
    expect(stepFor({ name: "Dungeon Crawler Carl", position: 6 }, progress)).toBeNull();
    expect(stepFor({ name: "Dungeon Crawler Carl", position: 8 }, progress)).toEqual({ name: "Dungeon Crawler Carl", position: 6, start: false });
    expect(stepFor({ name: "Mistborn", position: 3 }, progress)).toEqual({ name: "Mistborn", position: 1, start: true });
  });
});
