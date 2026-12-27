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

const json = (body, status = 200) => new Response(JSON.stringify(body), { status, headers: { "content-type": "application/json" } });

function answer(url) {
  if (url.host === "openlibrary.org" && url.pathname === "/search.json") {
    const words = (url.searchParams.get("q") ?? "").toLowerCase().replace(/[^a-z0-9 ]/g, " ").split(/\s+/).filter(Boolean);
    const docs = CATALOG.filter((b) => words.some((w) => w.length > 3 && `${b.title} ${b.author_name}`.toLowerCase().includes(w)));
    return json({ numFound: docs.length, start: 0, docs });
  }
  return json({ error: "not in the click-through tests" }, 404);
}

const real = globalThis.fetch;
globalThis.fetch = async (input, init) => {
  const url = new URL(typeof input === "string" || input instanceof URL ? input : input.url);
  return ["127.0.0.1", "localhost"].includes(url.hostname) ? real(input, init) : answer(url);
};
