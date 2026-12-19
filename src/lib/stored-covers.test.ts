import { afterEach, beforeEach, describe, expect, it, vi } from "vitest";

vi.mock("server-only", () => ({}));
vi.mock("@/lib/env", () => ({ publicEnv: () => ({ NEXT_PUBLIC_SUPABASE_URL: "https://db.example" }) }));

const rpc = vi.fn();
const upload = vi.fn();
let admin: unknown = { rpc, storage: { from: () => ({ upload }) } };
vi.mock("@/lib/supabase/admin", () => ({ createAdminClient: () => admin }));

const { serveCatalogCover } = await import("./stored-covers");

const JPEG = new Uint8Array([0xff, 0xd8, 0xff, 0xe0, 1, 2, 3]);
const COPY = "https://db.example/storage/v1/object/public/catalog-covers/ol/42-L.jpg";
const ORIGINAL = "https://covers.openlibrary.org/b/id/42-L.jpg?default=false";

function answer(map: Record<string, () => Response>) {
  const calls: string[] = [];
  vi.stubGlobal(
    "fetch",
    vi.fn(async (url: string) => {
      calls.push(url);
      return (map[url] ?? (() => new Response("nope", { status: 404 })))();
    }),
  );
  return calls;
}

beforeEach(() => {
  admin = { rpc, storage: { from: () => ({ upload }) } };
  rpc.mockResolvedValue({ data: true, error: null });
  upload.mockResolvedValue({ error: null });
});
afterEach(() => {
  vi.unstubAllGlobals();
  vi.clearAllMocks();
});

describe("serveCatalogCover", () => {
  it("serves our copy when there is one, without asking Open Library", async () => {
    const calls = answer({ [COPY]: () => new Response(JPEG) });
    const res = await serveCatalogCover(42, "L");
    expect(res.status).toBe(200);
    expect(res.headers.get("Content-Type")).toBe("image/jpeg");
    expect(res.headers.get("Cache-Control")).toContain("immutable");
    expect(new Uint8Array(await res.arrayBuffer())).toEqual(JPEG);
    expect(calls).toEqual([COPY]);
    expect(upload).not.toHaveBeenCalled();
  });

  it("copies a catalog cover from Open Library the first time", async () => {
    const calls = answer({ [ORIGINAL]: () => new Response(JPEG) });
    const res = await serveCatalogCover(42, "L");
    expect(res.status).toBe(200);
    expect(res.headers.get("X-Cover-Source")).toBe("copied");
    expect(calls).toEqual([COPY, ORIGINAL]);
    expect(rpc).toHaveBeenCalledWith("is_catalog_cover", { p_cover_id: 42 });
    expect(upload).toHaveBeenCalledWith("ol/42-L.jpg", JPEG, expect.objectContaining({ contentType: "image/jpeg", upsert: false }));
  });

  it("still serves the picture when another request copied it first", async () => {
    answer({ [ORIGINAL]: () => new Response(JPEG) });
    upload.mockResolvedValue({ error: { message: "The resource already exists" } });
    const res = await serveCatalogCover(42, "L");
    expect(res.status).toBe(200);
  });

  it("sends covers nobody uses to Open Library without copying them", async () => {
    rpc.mockResolvedValue({ data: false, error: null });
    const calls = answer({});
    const res = await serveCatalogCover(42, "M");
    expect(res.status).toBe(302);
    expect(res.headers.get("Location")).toBe("https://covers.openlibrary.org/b/id/42-M.jpg");
    expect(calls).toEqual(["https://db.example/storage/v1/object/public/catalog-covers/ol/42-M.jpg"]);
    expect(upload).not.toHaveBeenCalled();
  });

  it("falls back to Open Library, briefly cached, when it can't make a copy", async () => {
    answer({ [ORIGINAL]: () => new Response(new TextEncoder().encode("GIF89a")) });
    const res = await serveCatalogCover(42, "L");
    expect(res.status).toBe(302);
    expect(res.headers.get("Cache-Control")).toContain("max-age=300");
    expect(upload).not.toHaveBeenCalled();
  });

  it("falls back to Open Library when the server key isn't set", async () => {
    admin = null;
    answer({});
    const res = await serveCatalogCover(42, "L");
    expect(res.status).toBe(302);
  });
});
