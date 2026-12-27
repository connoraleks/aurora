import { describe, expect, it } from "vitest";
import {
  listPrivacy,
  wishFit,
  wishNote,
  wishRows,
  type ClubWish,
  type ShelfBook,
  type WishReader,
  type WishRowsInput,
} from "./club-wishlists";
import { matchKey } from "./discovery";
import type { SubjectProfile } from "./similar";

const ME = "me";
const JONAH = { id: "jonah", name: "Jonah Hill" };
const SASHA = { id: "sasha", name: "Sasha Park" };

const wish = (title: string, author: string, over: Partial<ClubWish> = {}): ClubWish => ({
  key: matchKey(null, title, [author]),
  bookId: `id-${title}`,
  title,
  authors: [author],
  coverUrl: null,
  pages: 300,
  isbn13: null,
  openLibraryId: null,
  genres: [],
  series: null,
  wantedBy: [JONAH.id],
  inClub: false,
  nominated: false,
  ...over,
});

const book = (title: string, author: string, status = "finished", rating: number | null = null): ShelfBook => ({
  title,
  authors: [author],
  openLibraryId: null,
  status,
  rating,
});

const reader = (over: Partial<WishReader> = {}): WishReader => ({
  shelf: [],
  favoriteAuthors: [],
  loved: [],
  seriesProgress: new Map(),
  mutedAuthors: new Set(),
  ...over,
});

const about = (specific: string[], genres: string[] = []): SubjectProfile => ({ specific, genres, fiction: true });

const rows = (wishes: ClubWish[], over: Partial<WishRowsInput> = {}) =>
  wishRows({
    viewerId: ME,
    sharers: [{ id: ME, name: "Me" }, JONAH, SASHA],
    wishes,
    reader: reader(),
    dismissed: new Set(),
    subjects: new Map(),
    suits: () => true,
    ...over,
  });

const titles = (row: { items: { candidate: { title: string } }[] } | undefined) =>
  row?.items.map((s) => s.candidate.title);

describe("why a clubmate's book might suit you", () => {
  const why = (w: ClubWish, r: Partial<WishReader>, subjects?: SubjectProfile) =>
    wishFit(w, reader(r), subjects)?.reason ?? null;

  it("knows the next book in a series you're in, and never skips one", () => {
    const seriesProgress = new Map([["redrising", 1]]);
    const golden = wish("Golden Son", "Pierce Brown", { series: { name: "Red Rising", position: 2 } });
    const third = wish("Morning Star", "Pierce Brown", { series: { name: "Red Rising", position: 3 } });
    expect(why(golden, { seriesProgress })).toBe("Book 2 of Red Rising, next for you");
    expect(why(third, { seriesProgress, shelf: [book("Red Rising", "Pierce Brown", "finished", 10)] })).toBeNull();
    expect(why(golden, {})).toBeNull();
    // The title says so when the catalog doesn't.
    expect(why(wish("Golden Son (Red Rising, #2)", "Pierce Brown"), { seriesProgress })).toBe(
      "Book 2 of Red Rising, next for you",
    );
  });

  it("knows an author from your shelf, best reason first", () => {
    const w = wish("Dark Age", "Pierce Brown");
    expect(why(w, { shelf: [book("Red Rising: A Novel", "Pierce Brown", "finished", 9)] })).toBe(
      "By Pierce Brown. You gave Red Rising 4.5★",
    );
    expect(why(w, { shelf: [book("Red Rising", "Pierce Brown", "finished", 6)] })).toBe(
      "By Pierce Brown. You've read Red Rising",
    );
    expect(why(w, { shelf: [book("Red Rising", "Pierce Brown", "reading")] })).toBe(
      "By Pierce Brown. You're reading Red Rising",
    );
    expect(why(w, { shelf: [book("Red Rising", "Pierce Brown", "want_to_read")] })).toBe(
      "By Pierce Brown. You want to read Red Rising too",
    );
    expect(why(w, { favoriteAuthors: ["pierce brown"] })).toBe("By Pierce Brown, one of your favorite authors");
    expect(why(wish("The Silmarillion", "J.R.R. Tolkien"), { shelf: [book("The Hobbit", "J. R. R. Tolkien")] })).toBe(
      "By J.R.R. Tolkien. You've read The Hobbit",
    );
  });

  it("says nothing for an author you turned down", () => {
    const w = wish("Dark Age", "Pierce Brown");
    const loved = [{ title: "Dune", profile: about(["space colonies", "politics"]) }];
    const same = about(["space colonies", "politics"]);
    expect(why(w, { loved }, same)).toBe("Space colonies and politics, like Dune");
    expect(why(w, { loved, shelf: [book("Red Rising", "Pierce Brown", "finished", 4)] }, same)).toBeNull();
    expect(why(w, { loved, shelf: [book("Red Rising", "Pierce Brown", "did_not_finish")] }, same)).toBeNull();
    expect(why(w, { loved, mutedAuthors: new Set(["pierce brown"]) }, same)).toBeNull();
  });

  it("finds what a book shares with one you loved", () => {
    const loved = [
      { title: "Piranesi", profile: about(["magical realism", "memory"], ["fantasy", "mystery"]) },
      { title: "Project Hail Mary", profile: about(["space flight", "survival"], ["science-fiction", "adventure"]) },
    ];
    expect(why(wish("The Martian", "Andy Weir"), { loved }, about(["survival", "space flight", "mars"]))).toBe(
      "Survival and space flight, like Project Hail Mary",
    );
    // One thing in common isn't enough; two genres are, when that's all anybody knows.
    expect(why(wish("Alive", "Piers Read"), { loved }, about(["survival"]))).toBeNull();
    expect(why(wish("Artemis", "Someone", { genres: ["science-fiction", "adventure"] }), { loved })).toBe(
      "Science fiction and adventure, like Project Hail Mary",
    );
    // A different kind of book, however much it shares.
    expect(
      why(wish("Space Kids", "Someone", { genres: ["science-fiction", "adventure", "children"] }), { loved }),
    ).toBeNull();
  });
});

describe("the rows on a club's Wishlists page", () => {
  it("shows what each member wants that you don't have, and says who else wants it", () => {
    const got = rows(
      [
        wish("Both Want", "A One", { wantedBy: [JONAH.id, SASHA.id] }),
        wish("Only Jonah", "B Two"),
        wish("I Have It", "C Three"),
        wish("I Want It Too", "D Four", { wantedBy: [ME, JONAH.id] }),
        wish("Only Sasha", "E Five", { wantedBy: [SASHA.id], inClub: true }),
        wish("Not For Me", "F Six"),
      ],
      {
        reader: reader({ shelf: [book("I Have It", "C Three"), book("I Want It Too", "D Four", "want_to_read")] }),
        dismissed: new Set([matchKey(null, "Not For Me", ["F Six"])]),
      },
    );
    expect(got.map((r) => [r.id, r.title, r.note])).toEqual([
      ["member", "Jonah wants to read", "And 2 already in your library"],
      ["member", "Sasha wants to read", null],
    ]);
    expect(titles(got[0])).toEqual(["Both Want", "Only Jonah"]);
    expect(got[0].items.map((s) => s.social)).toEqual(["Sasha wants it too", null]);
    expect(got[1].items.map((s) => s.social)).toEqual(["Jonah wants it too", "Already a club book"]);
    expect(got[0].items[0].reason).toBe("");
  });

  it("leads with the books that suit you, best reason first, and keeps them in their owner's row", () => {
    const shelf = [book("Red Rising", "Pierce Brown", "finished", 10), book("Emma", "Jane Austen")];
    const got = rows(
      [
        wish("No Reason", "Nobody Known"),
        wish("Persuasion", "Jane Austen", { wantedBy: [SASHA.id], nominated: true }),
        wish("Dark Age", "Pierce Brown", { wantedBy: [JONAH.id, SASHA.id] }),
        wish("Club Read", "Pierce Brown", { inClub: true }),
      ],
      { reader: reader({ shelf }) },
    );
    expect(got[0]).toMatchObject({ id: "wishes", title: "You might like these" });
    expect(titles(got[0])).toEqual(["Dark Age", "Persuasion"]);
    expect(got[0].items.map((s) => s.social)).toEqual([
      "Jonah and Sasha want to read it",
      "Sasha wants to read it · Nominated for the next book",
    ]);
    expect(titles(got[1])).toEqual(["No Reason", "Dark Age", "Club Read"]);
    expect(got[1].items[1].reason).toBe("By Pierce Brown. You gave Red Rising 5★");
  });

  it("keeps the suggestions to your taste, two an author, and broad matches to a few", () => {
    const loved = [{ title: "Dune", profile: about([], ["science-fiction", "adventure"]) }];
    const broad = Array.from({ length: 8 }, (_, i) =>
      wish(`Broad ${i}`, `Author ${i}`, { genres: ["science-fiction", "adventure"] }),
    );
    const brown = ["One", "Two", "Three"].map((t) => wish(t, "Pierce Brown"));
    const shelf = [book("Red Rising", "Pierce Brown", "finished", 10)];
    const got = rows([...broad, ...brown], { reader: reader({ loved, shelf }) });
    expect(titles(got[0])).toEqual(["One", "Two", "Broad 0", "Broad 1"]);
    expect(got[1].items).toHaveLength(11);
    const short = rows(brown, { reader: reader({ shelf }), suits: (s) => s.candidate.title === "Three" });
    expect(titles(short[0])).toEqual(["Three"]);
  });

  it("gives somebody whose shelf is hidden no row: their books only show beside others'", () => {
    const got = rows([wish("Both Want", "A One", { wantedBy: [JONAH.id, SASHA.id] }), wish("Only Jonah", "B Two")]);
    expect(got.map((r) => r.title)).toEqual(["Jonah wants to read"]);
    expect(wishNote(got, 2)).toMatch(/^A list shows here when its owner shares their reading with you/);
    expect(wishNote([], 2)).toMatch(/^Nothing new to you on the other lists yet\. /);
    expect(wishNote(got, 1)).toBeNull();
    expect(wishNote([], 0)).toBeNull();
  });

  it("uses whole names when two members share a first name", () => {
    const got = rows([wish("One", "A One"), wish("Two", "B Two", { wantedBy: ["other"] })], {
      sharers: [JONAH, { id: "other", name: "Jonah Woods" }],
    });
    expect(got.map((r) => r.title)).toEqual(["Jonah Hill wants to read", "Jonah Woods wants to read"]);
  });

  it("says what bringing a list shows, by who can see your reading", () => {
    expect(listPrivacy("friends_and_clubs")).toBe(listPrivacy("everyone"));
    expect(listPrivacy("friends")).toMatch(/^Friends in the club see/);
    expect(listPrivacy("only_me")).toMatch(/hidden from everyone/);
    // A shared book shows its readers' names, theirs too.
    for (const hidden of ["friends", "only_me"]) expect(listPrivacy(hidden)).toMatch(/your name on books several of you want/);
  });
});
