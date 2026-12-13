import { describe, expect, it } from "vitest";
import {
  NO_SOURCES,
  drmFreePublisher,
  FREE_EBOOK_HOSTS,
  getACopy,
  sameTitle,
  sourcesFromOpenLibrary,
  standardEbooksEpub,
  storeQuery,
} from "./get-a-copy";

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
    expect(classic.freeEbook).toEqual({
      source: "standard_ebooks",
      name: "Standard Ebooks",
      pageUrl: "https://standardebooks.org/ebooks/jane-austen/pride-and-prejudice",
      downloadUrl: "https://standardebooks.org/ebooks/jane-austen/pride-and-prejudice/downloads/jane-austen_pride-and-prejudice.epub",
    });
    expect(classic.foldPurchases).toBe(true);
    expect(classic.groups.map((g) => [g.key, g.title, g.purchase])).toEqual([
      ["free", "Also free", false],
      ["ebook", "Ebook", true],
      ["audiobook", "Audiobook", true],
    ]);
    expect(classic.groups[0].links.map((l) => l.url)).toEqual(["https://www.gutenberg.org/ebooks/1342", "https://librivox.org/253"]);
    // Tor prints classics too; that says nothing about a public-domain book.
    expect(classic.groups[1].links.every((l) => l.tag === "check")).toBe(true);
    expect(classic.groups[1].note).toBeNull();
  });

  it("falls back to Project Gutenberg's EPUB when Standard Ebooks has none", () => {
    const card = getACopy({ title: "Old Book", authors: [] }, { ...NO_SOURCES, gutenbergId: "84" })!;
    expect(card.freeEbook).toMatchObject({ source: "gutenberg", downloadUrl: "https://www.gutenberg.org/ebooks/84.epub3.images" });
    expect(card.groups.some((g) => g.key === "free")).toBe(false);
  });

  it("only ever points free downloads at the two free libraries", () => {
    for (const card of [classic, getACopy({ title: "Old Book", authors: [] }, { ...NO_SOURCES, gutenbergId: "84" })!]) {
      expect(FREE_EBOOK_HOSTS).toContain(new URL(card.freeEbook!.downloadUrl).host);
    }
    expect(standardEbooksEpub("leo-tolstoy/war-and-peace/louise-maude_aylmer-maude")).toBe(
      "https://standardebooks.org/ebooks/leo-tolstoy/war-and-peace/louise-maude_aylmer-maude/downloads/leo-tolstoy_war-and-peace_louise-maude_aylmer-maude.epub",
    );
    // A stored id that isn't a path under /ebooks/ is ignored, not turned into a link.
    expect(getACopy({ title: "X Book", authors: [] }, { ...NO_SOURCES, standardEbooksId: "../../x/y" })!.freeEbook).toBeNull();
  });

  it("says a DRM-free publisher's ebook usually works, ebooks first", () => {
    expect(tor.note).toMatchObject({ tone: "good", lead: "Usually works in Book Worms." });
    expect(tor.note!.text).toContain("Tor sells its ebooks without DRM");
    expect(tor.freeEbook).toBeNull();
    expect(tor.foldPurchases).toBe(false);
    expect(tor.groups.map((g) => g.key)).toEqual(["ebook", "audiobook"]);
    expect(tor.groups[0].links.map((l) => [l.id, l.tagLabel])).toEqual([
      ["bookshop", "Usually DRM-free"],
      ["kobo", "Usually DRM-free"],
      ["ebooks_com", "Usually DRM-free"],
    ]);
  });

  it("doesn't guess for other books: the audiobook leads and ebooks say to check", () => {
    expect(unknown.note).toBeNull();
    expect(unknown.groups.map((g) => g.key)).toEqual(["audiobook", "ebook"]);
    expect(unknown.groups[0].links[0]).toMatchObject({ id: "libro_fm", tag: "drm_free", url: "https://libro.fm/search?q=The%20Tidewater%20Almanac%20Noor%20Haddad" });
    expect(unknown.groups[1].note?.tone).toBe("warn");
    expect(unknown.groups[1].links.map((l) => l.url)).toEqual([
      "https://bookshop.org/search?keywords=The%20Tidewater%20Almanac%20Noor%20Haddad",
      "https://www.kobo.com/search?query=The%20Tidewater%20Almanac%20Noor%20Haddad",
      "https://www.ebooks.com/en-us/searchapp/searchresults.net?term=The%20Tidewater%20Almanac%20Noor%20Haddad",
    ]);
    expect(unknown.groups.every((g) => g.purchase)).toBe(true);
  });

  it("has no card for comics", () => {
    expect(getACopy({ title: "Saga #1", authors: ["Brian K. Vaughan"], isComic: true }, NO_SOURCES)).toBeNull();
  });
});
