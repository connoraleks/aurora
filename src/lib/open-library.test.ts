import { afterEach, expect, it, vi } from "vitest";

vi.mock("server-only", () => ({}));

afterEach(() => vi.unstubAllGlobals());

it("sends a few requests at a time, background ones singly with a pause, and backs off when told", async () => {
  let live = 0;
  let peak = 0;
  const starts: number[] = [];
  vi.stubGlobal("fetch", async (url: string) => {
    live += 1;
    peak = Math.max(peak, live);
    starts.push(Date.now());
    await new Promise((resolve) => setTimeout(resolve, 50));
    live -= 1;
    if (String(url).includes("busy")) return new Response("{}", { status: 429 });
    return new Response(JSON.stringify({ ok: true }), { status: 200 });
  });
  const { openLibraryJson, inBackground } = await import("./open-library");

  // Readers' requests: all answered, never more than four in flight.
  const all = await Promise.all(Array.from({ length: 10 }, (_, i) => openLibraryJson(`https://openlibrary.org/a${i}`)));
  expect(all).toHaveLength(10);
  expect(peak).toBe(4);

  // Background work: one at a time, spaced out.
  peak = 0;
  starts.length = 0;
  await inBackground(() => Promise.all([1, 2, 3].map((i) => openLibraryJson(`https://openlibrary.org/b${i}`))));
  expect(peak).toBe(1);
  expect(starts[1] - starts[0]).toBeGreaterThanOrEqual(400);

  // "Slow down" pauses background work; a reader's own request still goes out.
  await expect(openLibraryJson("https://openlibrary.org/busy")).rejects.toThrow("429");
  await expect(inBackground(() => openLibraryJson("https://openlibrary.org/c"))).rejects.toThrow("slow down");
  await expect(openLibraryJson("https://openlibrary.org/d")).resolves.toBeTruthy();
});
