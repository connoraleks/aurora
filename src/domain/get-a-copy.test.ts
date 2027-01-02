import { describe, expect, it } from "vitest";
import {
  NO_SOURCES,
  appleBooksIdFrom,
  appleBooksSearch,
  drmFreePublisher,
  getACopy,
  librivoxIdFrom,
  librivoxSearch,
  printGroup,
  sameTitle,
  sourcesFromOpenLibrary,
  storeQuery,
} from "./get-a-copy";
import { NO_REFERRALS, REFERRAL_DISCLOSURE } from "./referrals";

// Shapes copied from openlibrary.org/search.json on 2026-12-13.
const PRIDE = {
  key: "/works/OL66554W",
  title: "Pride and Prejudice",
  ebook_access: "public",
  id_project_gutenberg: ["42671", "1342", "45186"],
  id_standard_ebooks: ["jane-austen/pride-and-prejudice"],
  id_librivox: ["orgullo-y-prejuicio-vol-2-by-jane-austen", "5349", "253", "969"],
  publisher: Array.from({ length: 1068 }, (_, i) => `Publisher ${i}`),
};
const WAY_OF_KINGS = {
  key: "/works/OL15358691W",
  title: "The Way of Kings",
  publisher: ["Orion Publishing Group, Limited", "Gollancz", "Tor: Tom Doherty Associates", "Tor Fantasy", "Tor"],
  editions: { docs: [{ key: "/books/OL24383834M", publisher: ["Tor"] }] },
};

describe("sourcesFromOpenLibrary", () => {
  it("takes the oldest Gutenberg and LibriVox editions and the Standard Ebooks path", () => {
    expect(sourcesFromOpenLibrary(PRIDE)).toEqual({
      publishers: [],
      gutenbergId: "1342",
      standardEbooksId: "jane-austen/pride-and-prejudice",
      librivoxId: "253",
      appleBooksId: null,
    });
  });

  it("prefers the matched edition's publisher over everyone who printed the work", () => {
    expect(sourcesFromOpenLibrary(WAY_OF_KINGS).publishers).toEqual(["Tor"]);
    const workOnly = { ...WAY_OF_KINGS, editions: undefined };
    expect(sourcesFromOpenLibrary(workOnly).publishers).toHaveLength(5);
  });

  it("drops ids that aren't shaped like ids", () => {
    const odd = sourcesFromOpenLibrary({
      id_project_gutenberg: ["../etc", "0", 12],
      id_standard_ebooks: ["../../evil", "A/B", "jane-austen"],
      id_librivox: "253",
    });
    expect(odd).toEqual(NO_SOURCES);
    expect(sourcesFromOpenLibrary(null)).toEqual(NO_SOURCES);
  });
});

describe("drmFreePublisher", () => {
  it("knows Tor's imprints and Baen however catalogs spell them", () => {
    for (const name of ["Tor", "Tor Books", "A Tor Book", "Tor: Tom Doherty Associates", "Tom Doherty Associates, LLC", "Tor.com", "Tor/Forge", "Tor Teen"]) {
      expect(drmFreePublisher([name]), name).toBe("Tor");
    }
    expect(drmFreePublisher(["Gollancz", "Baen Books"])).toBe("Baen");
  });

  it("doesn't match names that only contain a known one", () => {
    for (const name of ["Storey Publishing", "Editorial Planeta", "Torchwood Press", "Forge of Empires Ltd", "Penguin", "Random House"]) {
      expect(drmFreePublisher([name]), name).toBeNull();
    }
    expect(drmFreePublisher([])).toBeNull();
  });
});

describe("storeQuery and sameTitle", () => {
  it("searches by the main title and first author", () => {
    expect(storeQuery("The Way of Kings (The Stormlight Archive, #1)", ["Brandon Sanderson", "Someone Else"])).toBe("The Way of Kings Brandon Sanderson");
    expect(storeQuery("Dune: Deluxe Edition", ["Frank Herbert"])).toBe("Dune Frank Herbert");
    expect(storeQuery("It", [])).toBe("It");
    expect(storeQuery("2: A Number", ["Some Author"])).toBe("2: A Number Some Author");
  });

  it("cuts long titles by character, so an emoji at the cut can't break the card", () => {
    const title = `${"a".repeat(159)}😀 more`;
    const q = storeQuery(title, []);
    expect(Array.from(q)).toHaveLength(160);
    expect(q.endsWith("😀")).toBe(true);
    expect(() => getACopy({ title, authors: [] }, NO_SOURCES)).not.toThrow();
  });

  it("matches titles across subtitles, articles and punctuation", () => {
    expect(sameTitle("The Way of Kings", "Way of Kings: Book One of the Stormlight Archive")).toBe(true);
    expect(sameTitle("Pride & Prejudice", "Pride and Prejudice (Annotated)")).toBe(true);
    expect(sameTitle("Emma", "Persuasion")).toBe(false);
    expect(sameTitle("", "")).toBe(false);
  });
});

describe("getACopy", () => {
  const classic = getACopy({ title: "Pride and Prejudice", authors: ["Jane Austen"] }, sourcesFromOpenLibrary(PRIDE))!;
  const tor = getACopy({ title: "The Way of Kings", authors: ["Brandon Sanderson"] }, sourcesFromOpenLibrary(WAY_OF_KINGS))!;
  const unknown = getACopy({ title: "The Tidewater Almanac", authors: ["Noor Haddad"] }, NO_SOURCES)!;

  it("offers a free classic first and folds the shops away", () => {
    expect(classic.note).toMatchObject({ tone: "good", lead: "Free to read." });
    expect(classic.foldPurchases).toBe(true);
    expect(classic.groups.map((g) => [g.key, g.title, g.purchase])).toEqual([
      ["free", "Free", false],
      ["library", "Borrow from your library", false],
      ["ebook", "Ebook", true],
      ["audiobook", "Audiobook", true],
      ["apps", "Popular stores", true],
    ]);
    expect(classic.groups[0].links.map((l) => l.url)).toEqual([
      "https://standardebooks.org/ebooks/jane-austen/pride-and-prejudice",
      "https://www.gutenberg.org/ebooks/1342",
      "https://librivox.org/253",
    ]);
    // Tor prints classics too; that says nothing about a public-domain book.
    expect(classic.groups[2].links.every((l) => l.tag === "check")).toBe(true);
    expect(classic.groups[2].note).toBeNull();
  });

  it("links to Project Gutenberg's page when Standard Ebooks has none", () => {
    const card = getACopy({ title: "Old Book", authors: [] }, { ...NO_SOURCES, gutenbergId: "84" })!;
    expect(card.note).toMatchObject({ tone: "good", lead: "Free to read.", purchase: false });
    expect(card.foldPurchases).toBe(true);
    expect(card.groups[0]).toMatchObject({ key: "free", title: "Free", links: [{ id: "gutenberg", url: "https://www.gutenberg.org/ebooks/84" }] });
  });

  it("offers the one-tap download only to an app that reads Gutenberg's catalog, with Standard Ebooks as a link", () => {
    const card = getACopy({ title: "Pride and Prejudice", authors: ["Jane Austen"] }, sourcesFromOpenLibrary(PRIDE), undefined, { catalogDownloads: true })!;
    expect(card.freeEbook).toEqual({
      source: "gutenberg",
      name: "Project Gutenberg",
      pageUrl: "https://www.gutenberg.org/ebooks/1342",
      catalogUrl: "https://www.gutenberg.org/ebooks/1342.opds",
    });
    expect(card.groups[0]).toMatchObject({ key: "free", title: "Also free" });
    expect(card.groups[0].links.map((l) => l.id)).toEqual(["standard_ebooks", "librivox"]);
    // The website, and iPhones on 1.3 or older, get links to pages alone.
    expect(classic.freeEbook).toBeNull();
    // Without a Gutenberg edition there is nothing to download, only Standard Ebooks' page.
    const only = getACopy({ title: "Old Book", authors: [] }, { ...NO_SOURCES, standardEbooksId: "a-writer/old-book" }, undefined, { catalogDownloads: true })!;
    expect(only.freeEbook).toBeNull();
    expect(only.groups[0].links.map((l) => [l.id, l.detail])).toEqual([["standard_ebooks", "Ebook · download the EPUB there"]]);
  });

  it("never points at a book's file", () => {
    for (const catalogDownloads of [false, true]) {
      const card = getACopy({ title: "Pride and Prejudice", authors: ["Jane Austen"] }, sourcesFromOpenLibrary(PRIDE), undefined, { catalogDownloads });
      expect(JSON.stringify(card)).not.toMatch(/\.epub|\/downloads\//);
    }
    // A stored id that isn't a path under /ebooks/ is ignored, not turned into a link.
    const odd = getACopy({ title: "X Book", authors: [] }, { ...NO_SOURCES, standardEbooksId: "../../x/y" })!;
    expect(odd.groups.some((g) => g.key === "free")).toBe(false);
  });

  it("says a DRM-free publisher's ebook usually works, ebooks first", () => {
    expect(tor.note).toMatchObject({ tone: "good", lead: "Usually works in Book Worms." });
    expect(tor.note!.text).toContain("Tor sells its ebooks without DRM");
    expect(tor.foldPurchases).toBe(false);
    expect(tor.groups.map((g) => g.key)).toEqual(["library", "ebook", "audiobook", "apps"]);
    expect(tor.groups[1].links.map((l) => [l.id, l.tagLabel])).toEqual([
      ["bookshop", "Usually DRM-free"],
      ["kobo", "Usually DRM-free"],
      ["ebooks_com", "Usually DRM-free"],
    ]);
  });

  it("doesn't guess for other books: the audiobook leads and ebooks say to check", () => {
    expect(unknown.note).toBeNull();
    expect(unknown.groups.map((g) => g.key)).toEqual(["library", "audiobook", "ebook", "apps"]);
    expect(unknown.groups[1].links[0]).toMatchObject({ id: "libro_fm", tag: "drm_free", url: "https://libro.fm/search?q=The%20Tidewater%20Almanac%20Noor%20Haddad" });
    expect(unknown.groups[2].note?.tone).toBe("warn");
    expect(unknown.groups[2].links.map((l) => l.url)).toEqual([
      "https://bookshop.org/search?keywords=The%20Tidewater%20Almanac%20Noor%20Haddad",
      "https://www.kobo.com/search?query=The%20Tidewater%20Almanac%20Noor%20Haddad",
      "https://www.ebooks.com/en-us/searchapp/searchresults.net?term=The%20Tidewater%20Almanac%20Noor%20Haddad",
    ]);
    expect(unknown.groups.filter((g) => !g.purchase).map((g) => g.key)).toEqual(["library"]);
  });

  it("lists Kindle and Audible last, marked as locked to their own apps", () => {
    const apps = unknown.groups[3];
    expect(apps.note).toMatchObject({ tone: "plain", purchase: true });
    expect(apps.note!.text).toContain("won't open in Book Worms");
    expect(apps.links.map((l) => [l.id, l.tagLabel, l.tagTone, l.allowedEverywhere, l.url])).toEqual([
      ["kindle", "Has DRM", "plain", false, "https://www.amazon.com/s?k=The%20Tidewater%20Almanac%20Noor%20Haddad&i=digital-text"],
      ["audible", "Has DRM", "plain", false, "https://www.audible.com/search?keywords=The%20Tidewater%20Almanac%20Noor%20Haddad"],
    ]);
    // The stores we can vouch for keep their colours.
    expect(unknown.groups[1].links[0].tagTone).toBe("good");
    expect(unknown.groups[2].links[0].tagTone).toBe("warn");
  });

  it("adds Apple Books only when Apple's search found the book, as a link every App Store allows", () => {
    const card = getACopy({ title: "The Tidewater Almanac", authors: ["Noor Haddad"] }, { ...NO_SOURCES, appleBooksId: "597682312" })!;
    expect(card.groups[3].links[2]).toMatchObject({
      id: "apple_books",
      url: "https://books.apple.com/us/book/id597682312",
      tag: "locked",
      allowedEverywhere: true,
    });
    const odd = getACopy({ title: "X Book", authors: [] }, { ...NO_SOURCES, appleBooksId: "12/../x" })!;
    expect(odd.groups[3].links.map((l) => l.id)).toEqual(["kindle", "audible"]);
  });

  it("offers Libby and hoopla for a library card, as borrowing and not as a shop", () => {
    for (const card of [classic, tor, unknown]) {
      const library = card.groups.find((g) => g.key === "library")!;
      // Not a purchase, so the iPhone app shows it on every App Store and never folds it away.
      expect(library).toMatchObject({ title: "Borrow from your library", purchase: false, note: { purchase: false } });
      // Borrowed books open in the library's app, so they don't get the green "opens here" label.
      expect(library.links.map((l) => [l.id, l.tagLabel, l.tagTone])).toEqual([
        ["libby", "Library card", "plain"],
        ["hoopla", "Library card", "plain"],
      ]);
    }
    expect(unknown.groups[0].links.map((l) => l.url)).toEqual([
      "https://www.overdrive.com/search?q=The%20Tidewater%20Almanac%20Noor%20Haddad",
      "https://www.hoopladigital.com/search?q=The%20Tidewater%20Almanac%20Noor%20Haddad",
    ]);
  });

  it("has no card for comics", () => {
    expect(getACopy({ title: "Saga #1", authors: ["Brian K. Vaughan"], isComic: true }, NO_SOURCES)).toBeNull();
  });
});

describe("appleBooksIdFrom", () => {
  const book = { title: "The Way of Kings (The Stormlight Archive, #1)", authors: ["Brandon Sanderson"] };
  const results = {
    resultCount: 3,
    results: [
      { kind: "ebook", trackId: 111, trackName: "Summary of The Way of Kings", artistName: "Quick Reads" },
      { kind: "ebook", trackId: 222, trackName: "The Way of Kings", artistName: "Some Other Writer" },
      { kind: "ebook", trackId: 357659358, trackName: "The Way of Kings: Book One of the Stormlight Archive", artistName: "Brandon Sanderson" },
    ],
  };

  it("takes the ebook with this title and this author", () => {
    expect(appleBooksIdFrom(results, book)).toBe("357659358");
    expect(appleBooksIdFrom(results, { title: "The Way of Kings", authors: ["Jane Austen"] })).toBeNull();
    expect(appleBooksIdFrom(results, { title: "The Way of Kings", authors: ["Brandon Sandérson"] })).toBe("357659358");
  });

  it("goes by title alone when we have no author, and finds nothing in anything else", () => {
    expect(appleBooksIdFrom(results, { title: "The Way of Kings", authors: [] })).toBe("222");
    expect(appleBooksIdFrom(results, { title: "Words of Radiance", authors: ["Brandon Sanderson"] })).toBeNull();
    expect(appleBooksIdFrom({ results: [{ trackId: "1/../2", trackName: "The Way of Kings", artistName: "Brandon Sanderson" }] }, book)).toBeNull();
    for (const junk of [null, {}, { results: "x" }, { results: [null, 3, {}] }]) expect(appleBooksIdFrom(junk, book)).toBeNull();
  });

  it("searches Apple's US ebook store by title and first author", () => {
    expect(appleBooksSearch(book.title, book.authors)).toBe(
      "https://itunes.apple.com/search?term=The%20Way%20of%20Kings%20Brandon%20Sanderson&media=ebook&entity=ebook&country=us&limit=8",
    );
  });
});

describe("LibriVox's own list", () => {
  const shelley = [{ first_name: "Mary Wollstonecraft", last_name: "Shelley" }];
  const answer = {
    books: [
      { id: "2030", title: "Frankenstein; or The Modern Prometheus (1818)", language: "English", authors: shelley },
      { id: "381", title: "Frankenstein, or The Modern Prometheus", language: "English", authors: shelley },
      { id: "12", title: "Frankenstein (Dramatic Reading)", language: "English", authors: shelley },
      { id: "9", title: "Frankenstein", language: "German", authors: shelley },
      { id: "8", title: "Frankenstein's Guest", language: "English", authors: shelley },
      { id: "7", title: "Frankenstein", language: "English", authors: [{ first_name: "Peter", last_name: "Shelley" }] },
    ],
  };

  it("asks for titles that start like the book's", () => {
    expect(librivoxSearch("The Time Machine: An Invention")).toContain("title=%5ETime%20Machine&format=json");
  });

  it("finds the book's usual reading, by the same author", () => {
    expect(librivoxIdFrom(answer, { title: "Frankenstein", authors: ["Mary Shelley"] })).toBe("381");
    expect(librivoxIdFrom({ books: [answer.books[2]] }, { title: "Frankenstein", authors: ["Mary Shelley"] })).toBe("12");
  });

  it("finds nothing rather than another book", () => {
    expect(librivoxIdFrom(answer, { title: "Frankenstein", authors: ["Junji Ito"] })).toBeNull();
    expect(librivoxIdFrom(answer, { title: "Frankenstein", authors: [] })).toBeNull();
    expect(librivoxIdFrom({ error: "Audiobooks could not be found" }, { title: "Emma", authors: ["Jane Austen"] })).toBeNull();
    expect(librivoxIdFrom(null, { title: "Emma", authors: ["Jane Austen"] })).toBeNull();
  });
});

describe("the print book", () => {
  const SOFT = "9780593135228";

  it("is one link to that edition's own page, and says who sells it", () => {
    expect(printGroup(SOFT, { ids: NO_REFERRALS, surface: "app_us" })).toEqual({
      key: "print",
      title: "Print book",
      purchase: true,
      note: null,
      links: [
        {
          id: "bookshop", name: "Bookshop.org", monogram: "B", detail: "Supports local bookshops", url: `https://bookshop.org/book/${SOFT}`,
          tag: "print", tagLabel: "Buy", tagTone: "plain", allowedEverywhere: false,
        },
      ],
      footnote: "Book Worms doesn't sell books; you buy from the store.",
    });
  });

  it("carries our code where the note about it shows", () => {
    const ids = { ...NO_REFERRALS, bookshop: "1234" };
    const group = printGroup(SOFT, { ids, surface: "app_us" });
    expect(group.links[0]).toMatchObject({ url: `https://bookshop.org/a/1234/${SOFT}`, referral: true });
    expect(group.footnote).toBe(`Book Worms doesn't sell books; you buy from the store. ${REFERRAL_DISCLOSURE}`);
  });
});
