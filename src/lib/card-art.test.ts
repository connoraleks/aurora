import { afterEach, beforeEach, describe, expect, it, vi } from "vitest";

vi.mock("server-only", () => ({}));
const { loadCover } = await import("./card-art");

const OPEN_LIBRARY = "https://covers.openlibrary.org/b/id/13012357-L.jpg";
const ARCHIVE = "https://archive.org/download/olcovers1301/olcovers1301-L.zip/13012357-L.jpg";
const SERVER = "https://ia800505.us.archive.org/view_archive.php?archive=/35/items/olcovers1301/olcovers1301-L.zip&file=13012357-L.jpg";

const sentOn = (location: string) => new Response(null, { status: 302, headers: { location } });
const picture = (bytes = 4000, type = "image/jpeg") => new Response(new Uint8Array(bytes), { status: 200, headers: { "content-type": type } });

/** Answers each address from a table and keeps the order they were asked in. */
function catalog(answers: Record<string, () => Response>) {
  const asked: string[] = [];
  vi.stubGlobal("fetch", async (url: string) => {
    asked.push(String(url));
    const answer = answers[String(url)];
    if (!answer) throw new Error(`unexpected fetch: ${url}`);
    return answer();
  });
  return asked;
}

describe("loadCover", () => {
  // No stored copies unless a test says so (CI sets the storage address).
  beforeEach(() => vi.stubEnv("NEXT_PUBLIC_SUPABASE_URL", ""));
  afterEach(() => {
    vi.unstubAllGlobals();
    vi.unstubAllEnvs();
  });

  const COPY = "https://abc.supabase.co/storage/v1/object/public/catalog-covers/ol/13012357-L.jpg";

  it("reads our own copy of an Open Library cover first", async () => {
    vi.stubEnv("NEXT_PUBLIC_SUPABASE_URL", "https://abc.supabase.co");
    const asked = catalog({ [COPY]: () => picture() });
    expect(await loadCover(OPEN_LIBRARY)).not.toBeNull();
    expect(asked).toEqual([COPY]);
  });

  it("goes on to Open Library when there's no copy yet", async () => {
    vi.stubEnv("NEXT_PUBLIC_SUPABASE_URL", "https://abc.supabase.co");
    const missing = () => new Response("not found", { status: 404, headers: { "content-type": "application/json" } });
    const asked = catalog({ [COPY]: missing, [OPEN_LIBRARY]: () => sentOn(ARCHIVE), [ARCHIVE]: () => picture() });
    expect(await loadCover(OPEN_LIBRARY)).not.toBeNull();
    expect(asked).toEqual([COPY, OPEN_LIBRARY, ARCHIVE]);
  });

  it("follows an Open Library cover through the Internet Archive to the picture", async () => {
    const asked = catalog({ [OPEN_LIBRARY]: () => sentOn(ARCHIVE), [ARCHIVE]: () => sentOn(SERVER), [SERVER]: () => picture() });
    const cover = await loadCover(OPEN_LIBRARY);
    expect(asked).toEqual([OPEN_LIBRARY, ARCHIVE, SERVER]);
    expect(cover?.startsWith("data:image/jpeg;base64,")).toBe(true);
  });

  it("asks over https when a catalog sends a cover on over plain http", async () => {
    const asked = catalog({ [OPEN_LIBRARY]: () => sentOn(ARCHIVE.replace("https:", "http:")), [ARCHIVE]: () => picture() });
    expect(await loadCover(OPEN_LIBRARY)).not.toBeNull();
    expect(asked).toEqual([OPEN_LIBRARY, ARCHIVE]);
  });

  it("stops when a cover is sent somewhere that isn't a catalog", async () => {
    const asked = catalog({ [OPEN_LIBRARY]: () => sentOn("https://example.com/a.jpg") });
    expect(await loadCover(OPEN_LIBRARY)).toBeNull();
    expect(asked).toEqual([OPEN_LIBRARY]);
  });

  it("gives up on a cover that keeps being sent on", async () => {
    const asked = catalog({ [OPEN_LIBRARY]: () => sentOn(ARCHIVE), [ARCHIVE]: () => sentOn(ARCHIVE) });
    expect(await loadCover(OPEN_LIBRARY)).toBeNull();
    expect(asked.length).toBe(5);
  });

  it("leaves out Open Library's 1x1 stand-in and anything that isn't a picture", async () => {
    catalog({ [OPEN_LIBRARY]: () => picture(43) });
    expect(await loadCover(OPEN_LIBRARY)).toBeNull();
    catalog({ [OPEN_LIBRARY]: () => picture(4000, "text/html") });
    expect(await loadCover(OPEN_LIBRARY)).toBeNull();
  });

  it("never asks for a cover from outside the catalogs", async () => {
    const asked = catalog({});
    expect(await loadCover("https://example.com/a.jpg")).toBeNull();
    expect(await loadCover(null)).toBeNull();
    expect(asked).toEqual([]);
  });
});
