import { describe, expect, it, vi } from "vitest";
import { QUOTE_CARD_SHAPES, QUOTE_CARD_SIZES, QUOTE_CARD_THEMES } from "@/domain/quote-card";

vi.mock("server-only", () => ({}));
const { renderQuoteCard } = await import("./quote-card");

const PNG = [0x89, 0x50, 0x4e, 0x47];

describe("renderQuoteCard", () => {
  it("draws a PNG of the right size for every shape and look", async () => {
    for (const shape of QUOTE_CARD_SHAPES) {
      for (const theme of QUOTE_CARD_THEMES) {
        const res = await renderQuoteCard({
          body: "Beware; for I am fearless, and therefore powerful.",
          title: "Frankenstein; or, The Modern Prometheus",
          author: "Mary Shelley",
          coverUrl: null,
          shape,
          theme,
        });
        const bytes = new Uint8Array(await res!.arrayBuffer());
        expect([...bytes.slice(0, 4)], `${shape} ${theme}`).toEqual(PNG);
        // Width and height sit in the PNG header (IHDR), big-endian.
        const view = new DataView(bytes.buffer);
        expect([view.getUint32(16), view.getUint32(20)]).toEqual([QUOTE_CARD_SIZES[shape].width, QUOTE_CARD_SIZES[shape].height]);
      }
    }
  }, 30_000);

  it("draws nothing when the passage is too long for the shape", async () => {
    const res = await renderQuoteCard({ body: "word ".repeat(400).trim(), title: "Long", author: null, coverUrl: null, shape: "square", theme: "night" });
    expect(res).toBeNull();
  });

  it("never fetches a cover from outside the catalogs", async () => {
    const fetched = vi.spyOn(globalThis, "fetch");
    const res = await renderQuoteCard({ body: "Beware.", title: "Frankenstein", author: null, coverUrl: "https://example.com/cover.jpg", shape: "square", theme: "paper" });
    await res!.arrayBuffer();
    expect(fetched.mock.calls.filter(([url]) => String(url).includes("example.com"))).toEqual([]);
    fetched.mockRestore();
  });
});
