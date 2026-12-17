import "server-only";

import { readFile } from "node:fs/promises";
import { join } from "node:path";
import { quoteCardCoverAllowed, type QuoteCardTheme } from "@/domain/quote-card";

/**
 * What every share picture draws with: the font, the Night and Paper looks, the brand line and
 * a careful cover fetch. Used by the quote card (src/lib/quote-card.tsx) and the reading
 * moment cards (src/lib/share-card.tsx). A picture, not a page: its colors are fixed here.
 */

// Fraunces (SIL Open Font License, src/assets/fonts/OFL.txt). Read once; the picture needs
// the font's own file, not the web font the pages use.
const fonts = Promise.all([
  readFile(join(process.cwd(), "src/assets/fonts/Fraunces-Regular.ttf")),
  readFile(join(process.cwd(), "src/assets/fonts/Fraunces-SemiBold.ttf")),
]);

const toArrayBuffer = (b: Buffer) => b.buffer.slice(b.byteOffset, b.byteOffset + b.byteLength) as ArrayBuffer;

/** The `fonts` option for ImageResponse. */
export async function cardFonts() {
  const [regular, semibold] = await fonts;
  return [
    { name: "Fraunces", data: toArrayBuffer(regular), weight: 400 as const, style: "normal" as const },
    { name: "Fraunces", data: toArrayBuffer(semibold), weight: 600 as const, style: "normal" as const },
  ];
}

export interface CardLook {
  base: string;
  glow: string;
  ink: string;
  soft: string;
  mark: string;
  edge: string;
  /** A quiet fill: an empty day, a cover slot with no picture. */
  well: string;
}

export const CARD_LOOKS: Record<QuoteCardTheme, CardLook> = {
  night: {
    base: "#0e0c0b",
    glow: "radial-gradient(circle at 18% 8%, rgba(52,120,104,0.85), rgba(52,120,104,0) 58%), radial-gradient(circle at 92% 96%, rgba(123,94,167,0.55), rgba(123,94,167,0) 60%), radial-gradient(circle at 82% 8%, rgba(232,164,74,0.26), rgba(232,164,74,0) 52%)",
    ink: "#F4EFE4",
    soft: "rgba(244,239,228,0.68)",
    mark: "#F0B768",
    edge: "rgba(255,255,255,0.16)",
    well: "rgba(255,255,255,0.09)",
  },
  paper: {
    base: "#f5f0e8",
    glow: "radial-gradient(circle at 18% 8%, rgba(143,208,168,0.5), rgba(143,208,168,0) 58%), radial-gradient(circle at 92% 96%, rgba(201,184,232,0.6), rgba(201,184,232,0) 60%)",
    ink: "#211d18",
    soft: "rgba(33,29,24,0.66)",
    mark: "#a24b26",
    edge: "rgba(33,29,24,0.14)",
    well: "rgba(33,29,24,0.07)",
  },
};

/** The app's mark and address, on every picture, so whoever sees one knows where it came from. */
export function CardBrand({ look, size = 28 }: { look: CardLook; size?: number }) {
  return (
    <div style={{ display: "flex", alignItems: "center", fontSize: size, fontWeight: 600, color: look.soft }}>
      <div
        style={{
          width: size + 2,
          height: size + 2,
          borderRadius: Math.round(size / 3),
          marginRight: Math.round(size / 2),
          backgroundImage: "linear-gradient(100deg, #e8a44a, #d9645a 48%, #7b5ea7)",
        }}
      />
      bookworms.live
    </div>
  );
}

const COVER_TIMEOUT_MS = 2500;
const COVER_MAX_BYTES = 1_500_000;

/**
 * A book's cover as a data URL, or null: a slow or odd cover never holds a card up. Only
 * catalog pictures and readers' own uploaded art are fetched (quoteCardCoverAllowed).
 */
export async function loadCover(url: string | null | undefined): Promise<string | null> {
  const storage = process.env.NEXT_PUBLIC_SUPABASE_URL;
  if (!quoteCardCoverAllowed(url, storage)) return null;
  try {
    const signal = AbortSignal.timeout(COVER_TIMEOUT_MS);
    let at: string = url;
    let res = await fetch(at, { signal, redirect: "manual" });
    // Open Library sends covers on to the Internet Archive. Each hop is checked like the first.
    for (let hop = 0; hop < 3 && res.status >= 300 && res.status < 400; hop++) {
      const next = res.headers.get("location");
      if (!next) return null;
      at = new URL(next, at).toString();
      if (!quoteCardCoverAllowed(at, storage)) return null;
      res = await fetch(at, { signal, redirect: "manual" });
    }
    const type = res.headers.get("content-type")?.split(";")[0].trim() ?? "";
    if (!res.ok || !["image/jpeg", "image/png"].includes(type)) return null;
    const bytes = Buffer.from(await res.arrayBuffer());
    // Open Library answers a missing cover with a 1x1 picture.
    if (bytes.length < 1000 || bytes.length > COVER_MAX_BYTES) return null;
    return `data:${type};base64,${bytes.toString("base64")}`;
  } catch {
    return null;
  }
}

/** Cuts text to a length with an ellipsis. */
export const clip = (text: string, max: number) => (text.length > max ? `${text.slice(0, max - 1).trimEnd()}…` : text);
