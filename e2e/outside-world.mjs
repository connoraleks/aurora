// Stands in for every site the website asks for book information, so the click-through tests
// give the same answer every time and lean on nobody's servers. Loaded into the website with
// `node --import` (playwright.config.ts); the app itself has no test code in it.
const CATALOG = [
  { key: "/works/OL900001W", title: "The Lantern Keeper", author_name: ["Ada Whitcombe"], first_publish_year: 2021, number_of_pages_median: 320, edition_count: 12, readinglog_count: 900 },
  { key: "/works/OL900002W", title: "The Salt Road", author_name: ["Idris Okonjo"], first_publish_year: 2019, number_of_pages_median: 410, edition_count: 9, readinglog_count: 700 },
  // Out of copyright: a free ebook and audiobook, so it can go in a club's library.
  { key: "/works/OL900003W", title: "The Time Machine", author_name: ["H. G. Wells"], first_publish_year: 1895, number_of_pages_median: 120, edition_count: 40, readinglog_count: 500, id_standard_ebooks: ["h-g-wells/the-time-machine"], id_librivox: ["2150"] },
].map((book, i) => ({
  ...book,
  editions: { numFound: 1, start: 0, docs: [{ key: `/books/OL90000${i + 1}M`, title: book.title, language: ["eng"], isbn: [`978000000001${i}`], publisher: ["Test Press"] }] },
}));

// Books that say their series, for the series search and a series' page.
const SERIES = ["Tidewater", "The Low Bridge", "Lamplight"].map((title, i) => ({
  key: `/works/OL90010${i}W`, title, author_name: ["Ada Whitcombe"], first_publish_year: 2010 + i, number_of_pages_median: 300, edition_count: 5, readinglog_count: 600 - i,
  series_name: ["The Harbor Books"], series_position: [String(i + 1)],
  editions: { numFound: 1, start: 0, docs: [{ key: `/books/OL90010${i}M`, title, language: ["eng"], isbn: [`978000000010${i}`], publisher: ["Test Press"] }] },
}));

const LANTERN_COMIC = { id: 9001, series: "Lantern Watch (2018)", year_began: 2018, volume: 1, issue_count: 12, publisher: { name: "Test Comics" }, series_type: { name: "Ongoing Series" } };

// Every edition of one book, for the printed one a shop in the US sells. The ebook's number comes first and is newer.
const EDITIONS = {
  "/works/OL900004W/editions.json": [
    { title: "The Kite Maker", isbn_13: ["9781636180014"], physical_format: "ebook", publish_date: "2024" },
    { title: "The Kite Maker", isbn_13: ["9781636180007"], physical_format: "Paperback", publishers: ["Test Press"], publish_places: ["New York"], publish_date: "2022" },
  ].map((edition) => ({ ...edition, languages: [{ key: "/languages/eng" }] })),
};

const json = (body, status = 200) => new Response(JSON.stringify(body), { status, headers: { "content-type": "application/json" } });

function answer(url) {
  if (url.host === "openlibrary.org" && url.pathname === "/search.json") {
    const q = url.searchParams.get("q") ?? "";
    if (q.startsWith("series_name:")) {
      const docs = /harbor/i.test(q) ? SERIES : [];
      return json({ numFound: docs.length, start: 0, docs });
    }
    const words = q.toLowerCase().replace(/[^a-z0-9 ]/g, " ").split(/\s+/).filter(Boolean);
    const docs = CATALOG.filter((b) => words.some((w) => w.length > 3 && `${b.title} ${b.author_name}`.toLowerCase().includes(w)));
    return json({ numFound: docs.length, start: 0, docs });
  }
  if (url.host === "openlibrary.org" && EDITIONS[url.pathname]) return json({ size: EDITIONS[url.pathname].length, entries: EDITIONS[url.pathname] });
  if (url.host === "metron.cloud" && url.pathname === "/api/series/") {
    const fits = /^lantern/i.test(url.searchParams.get("name") ?? "");
    return json({ count: fits ? 1 : 0, results: fits ? [LANTERN_COMIC] : [] });
  }
  return json({ error: "not in the click-through tests" }, 404);
}

const real = globalThis.fetch;
globalThis.fetch = async (input, init) => {
  const url = new URL(typeof input === "string" || input instanceof URL ? input : input.url);
  return ["127.0.0.1", "localhost"].includes(url.hostname) ? real(input, init) : answer(url);
};
