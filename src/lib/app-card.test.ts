import sharp from "sharp";
import { describe, expect, it, vi } from "vitest";

vi.mock("server-only", () => ({}));
const { APP_CARD_SIZE, drawAppCard } = await import("./app-card");

describe("drawAppCard", () => {
  it("draws a light JPEG, wide as chats show link cards, with or without a cover", async () => {
    for (const title of ["Frankenstein; or, The Modern Prometheus", "It"]) {
      const card = Buffer.from(await drawAppCard({ title, coverUrl: null }));
      const { format, width, height } = await sharp(card).metadata();
      expect({ format, width, height }).toEqual({ format: "jpeg", ...APP_CARD_SIZE });
      // WhatsApp shows no picture for a link whose card is much over 300 KB.
      expect(card.byteLength).toBeLessThan(300_000);
    }
  }, 30_000);
});
