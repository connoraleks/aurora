import "server-only";

import { readFile } from "node:fs/promises";
import { join } from "node:path";
import { ImageResponse } from "next/og";
import { QUOTE_CARD_SIZES, quoteCardCoverAllowed, quoteCardFit, type QuoteCardShape, type QuoteCardTheme } from "@/domain/quote-card";

/**
 * Draws the share card for a quote (see src/domain/quote-card.ts for sizes and fitting).
 * A picture, not a page: its colours are fixed here, the Night and Paper looks of the app.
 * The card names the book and its author and nothing about who shared it.
 */

// Fraunces (SIL Open Font License, src/assets/fonts/OFL.txt). Read once; the picture needs
// the font's own file, not the web font the pages use.
const fonts = Promise.all([
  readFile(join(process.cwd(), "src/assets/fonts/Fraunces-Regular.ttf")),
  readFile(join(process.cwd(), "src/assets/fonts/Fraunces-SemiBold.ttf")),
]);

const LOOKS: Record<QuoteCardTheme, { base: string; glow: string; ink: string; soft: string; mark: string; edge: string }> = {
  night: {
    base: "#0e0c0b",
    glow: "radial-gradient(circle at 18% 8%, rgba(52,120,104,0.85), rgba(52,120,104,0) 58%), radial-gradient(circle at 92% 96%, rgba(123,94,167,0.55), rgba(123,94,167,0) 60%), radial-gradient(circle at 82% 8%, rgba(232,164,74,0.26), rgba(232,164,74,0) 52%)",
    ink: "#F4EFE4",
    soft: "rgba(244,239,228,0.68)",
    mark: "#F0B768",
    edge: "rgba(255,255,255,0.16)",
  },
  paper: {
    base: "#f5f0e8",
    glow: "radial-gradient(circle at 18% 8%, rgba(143,208,168,0.5), rgba(143,208,168,0) 58%), radial-gradient(circle at 92% 96%, rgba(201,184,232,0.6), rgba(201,184,232,0) 60%)",
    ink: "#211d18",
    soft: "rgba(33,29,24,0.66)",
    mark: "#b4532a",
    edge: "rgba(33,29,24,0.14)",
  },
};

const COVER_TIMEOUT_MS = 2500;
const COVER_MAX_BYTES = 1_500_000;

/** The book's cover as a data URL, or null: a slow or odd cover never holds the card up. */
async function loadCover(url: string | null | undefined): Promise<string | null> {
  if (!quoteCardCoverAllowed(url)) return null;
  try {
    const signal = AbortSignal.timeout(COVER_TIMEOUT_MS);
    let at: string = url;
    let res = await fetch(at, { signal, redirect: "manual" });
    // Open Library sends covers on to the Internet Archive. Each hop is checked like the first.
    for (let hop = 0; hop < 3 && res.status >= 300 && res.status < 400; hop++) {
      const next = res.headers.get("location");
      if (!next) return null;
      at = new URL(next, at).toString();
      if (!quoteCardCoverAllowed(at)) return null;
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

const clip = (text: string, max: number) => (text.length > max ? `${text.slice(0, max - 1).trimEnd()}…` : text);

export interface QuoteCardInput {
  /** The passage, already tidied (cleanQuote). */
  body: string;
  title: string;
  author: string | null;
  coverUrl: string | null;
  shape: QuoteCardShape;
  theme: QuoteCardTheme;
}

/** The card as a PNG response, or null when the passage is too long for the shape. */
export async function renderQuoteCard(input: QuoteCardInput): Promise<ImageResponse | null> {
  const fit = quoteCardFit(input.body, input.shape);
  if (!fit) return null;
  const size = QUOTE_CARD_SIZES[input.shape];
  const look = LOOKS[input.theme];
  const tall = input.shape === "tall";
  const [[regular, semibold], cover] = await Promise.all([fonts, loadCover(input.coverUrl)]);
  const title = clip(input.title.trim(), tall ? 70 : 52);
  const author = input.author ? clip(input.author.trim(), 48) : null;

  const brand = (
    <div style={{ display: "flex", alignItems: "center", fontSize: 28, fontWeight: 600, color: look.soft }}>
      <div style={{ width: 30, height: 30, borderRadius: 9, marginRight: 14, backgroundImage: "linear-gradient(100deg, #e8a44a, #d9645a 48%, #7b5ea7)" }} />
      bookworms.live
    </div>
  );

  return new ImageResponse(
    (
      <div
        style={{
          width: "100%",
          height: "100%",
          display: "flex",
          flexDirection: "column",
          justifyContent: "space-between",
          padding: size.padding,
          paddingTop: tall ? size.padding + 200 : size.padding,
          paddingBottom: tall ? size.padding + 130 : size.padding - 16,
          backgroundColor: look.base,
          backgroundImage: look.glow,
          color: look.ink,
          fontFamily: "Fraunces",
        }}
      >
        {/* A story has room to spare: the passage sits in the middle of it. */}
        <div style={{ display: "flex", flexDirection: "column", flex: tall ? 1 : undefined, justifyContent: tall ? "center" : "flex-start", paddingBottom: tall ? 40 : 0 }}>
          <div style={{ display: "flex", height: 96, fontSize: 220, lineHeight: 1, color: look.mark }}>“</div>
          <div style={{ display: "flex", marginTop: 20, fontSize: fit.fontSize, lineHeight: fit.lineHeight, letterSpacing: "-0.005em", whiteSpace: "pre-wrap" }}>
            {input.body}
          </div>
        </div>
        <div style={{ display: "flex", flexDirection: "column" }}>
          <div style={{ display: "flex", alignItems: "center" }}>
            {cover && (
              // eslint-disable-next-line @next/next/no-img-element -- drawn into a picture, not a page
              <img
                src={cover}
                alt=""
                width={96}
                height={144}
                style={{ objectFit: "cover", borderRadius: 10, marginRight: 28, border: `1px solid ${look.edge}` }}
              />
            )}
            <div style={{ display: "flex", flexDirection: "column", flex: 1 }}>
              <div style={{ display: "flex", fontSize: 40, fontWeight: 600, lineHeight: 1.15 }}>{title}</div>
              {author && <div style={{ display: "flex", marginTop: 8, fontSize: 30, color: look.soft }}>{author}</div>}
            </div>
            {!tall && <div style={{ display: "flex", marginLeft: 24, alignSelf: "flex-end" }}>{brand}</div>}
          </div>
          {tall && <div style={{ display: "flex", justifyContent: "center", marginTop: 56 }}>{brand}</div>}
        </div>
      </div>
    ),
    {
      width: size.width,
      height: size.height,
      fonts: [
        { name: "Fraunces", data: regular.buffer.slice(regular.byteOffset, regular.byteOffset + regular.byteLength) as ArrayBuffer, weight: 400, style: "normal" },
        { name: "Fraunces", data: semibold.buffer.slice(semibold.byteOffset, semibold.byteOffset + semibold.byteLength) as ArrayBuffer, weight: 600, style: "normal" },
      ],
      headers: { "Cache-Control": "private, no-store" },
    },
  );
}
