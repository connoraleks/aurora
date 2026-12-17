import "server-only";

import { ImageResponse } from "next/og";
import type { Bookplate } from "@/domain/bookplate";
import { QUOTE_CARD_SIZES, quoteCardFit, type QuoteCardShape, type QuoteCardTheme } from "@/domain/quote-card";
import { CARD_LOOKS, CardBrand, cardFonts, clip, loadCover } from "@/lib/card-art";

/**
 * Draws the share card for a quote (see src/domain/quote-card.ts for sizes and fitting).
 * The font, looks and cover fetch are shared with the other share pictures (src/lib/card-art.tsx).
 * The card names the book and its author, and of who shared it shows only their bookplate, if they made one.
 */

export interface QuoteCardInput {
  /** The passage, already tidied (cleanQuote). */
  body: string;
  title: string;
  author: string | null;
  coverUrl: string | null;
  shape: QuoteCardShape;
  theme: QuoteCardTheme;
  /** The sharer's bookplate, stamped beside the address. */
  plate?: Bookplate | null;
}

/** The card as a PNG response, or null when the passage is too long for the shape. */
export async function renderQuoteCard(input: QuoteCardInput): Promise<ImageResponse | null> {
  const fit = quoteCardFit(input.body, input.shape);
  if (!fit) return null;
  const size = QUOTE_CARD_SIZES[input.shape];
  const look = CARD_LOOKS[input.theme];
  const tall = input.shape === "tall";
  const [fonts, cover] = await Promise.all([cardFonts(), loadCover(input.coverUrl)]);
  const title = clip(input.title.trim(), tall ? 70 : 52);
  const author = input.author ? clip(input.author.trim(), 48) : null;

  const brand = <CardBrand look={look} plate={input.plate} />;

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
        <div style={{ display: "flex", flexDirection: "column", ...(tall ? { flex: 1, justifyContent: "center", paddingBottom: 40 } : {}) }}>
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
      fonts,
      headers: { "Cache-Control": "private, no-store" },
    },
  );
}
