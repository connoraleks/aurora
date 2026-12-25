import "server-only";

import { readFile } from "node:fs/promises";
import { join } from "node:path";
import { BOOKPLATE_SMALL, bookplateFrame, bookplateLayout, contentTone, motifPath, toneColor, type Bookplate } from "@/domain/bookplate";
import { quoteCardCoverAllowed, quoteCardCoverNext, type QuoteCardTheme } from "@/domain/quote-card";
import { storedCoverCopyUrl } from "@/domain/stored-covers";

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

export const toArrayBuffer = (b: Buffer) => b.buffer.slice(b.byteOffset, b.byteOffset + b.byteLength) as ArrayBuffer;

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
  /** Your theme's accent, on the title and the app's mark in place of the brand's colors (the library card). */
  accent?: string;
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

/**
 * A reader's bookplate, as the pages draw it (src/components/bookplate.tsx). The frame and
 * drawing are one small SVG; the initials are lettered over it in the card's own font. `small`
 * draws it as it looks a thumbnail across, at any size (a profile picture).
 */
export function CardBookplate({ plate, size, small = false }: { plate: Bookplate; size: number; small?: boolean }) {
  const layout = bookplateLayout(plate, small ? BOOKPLATE_SMALL - 1 : size);
  const content = toneColor(contentTone(plate.frame), plate.ink);
  const unit = size / 100;
  const paint = (tone: "paper" | "ink" | undefined) => (tone ? toneColor(tone, plate.ink) : "none");
  return (
    <div style={{ display: "flex", position: "relative", width: size, height: size }}>
      <svg width={size} height={size} viewBox="0 0 100 100" style={{ position: "absolute", left: 0, top: 0 }}>
        {bookplateFrame(plate.frame, small).map((shape, i) =>
          shape.kind === "circle" ? (
            <circle key={i} cx={shape.cx} cy={shape.cy} r={shape.r} fill={paint(shape.fill)} stroke={paint(shape.stroke)} strokeWidth={shape.width ?? 0} />
          ) : (
            <rect key={i} x={shape.x} y={shape.y} width={shape.w} height={shape.h} rx={shape.rx} fill={paint(shape.fill)} stroke={paint(shape.stroke)} strokeWidth={shape.width ?? 0} />
          ),
        )}
        {layout.motif && plate.motif && (
          <path
            d={motifPath(plate.motif)}
            transform={`translate(${layout.motif.x} ${layout.motif.y}) scale(${layout.motif.size / 24})`}
            fill="none"
            stroke={content}
            strokeWidth={layout.motif.stroke}
            strokeLinecap="round"
            strokeLinejoin="round"
          />
        )}
      </svg>
      {layout.initials && (
        <div
          style={{
            display: "flex",
            position: "absolute",
            left: 0,
            top: Math.round((layout.initials.y - layout.initials.size) * unit),
            width: size,
            height: Math.round(layout.initials.size * 2 * unit),
            alignItems: "center",
            justifyContent: "center",
            // Letter spacing also trails the last letter; the same again in front keeps the word centered.
            paddingLeft: layout.initials.spacing * unit,
            fontSize: layout.initials.size * unit,
            letterSpacing: layout.initials.spacing * unit,
            lineHeight: 1,
            fontWeight: 600,
            color: content,
          }}
        >
          {plate.initials}
        </div>
      )}
    </div>
  );
}

export const STAR_PATH = "M12 2.4l2.9 6.1 6.7.8-4.9 4.6 1.3 6.6L12 17.2l-6 3.3 1.3-6.6-4.9-4.6 6.7-.8z";

/** A star, filled to a share (1, 0.5 or 0). Drawn, since the card's font has no star. */
export function Star({ size, fill, look }: { size: number; fill: number; look: CardLook }) {
  return (
    <div style={{ display: "flex", position: "relative", width: size, height: size, marginRight: Math.round(size * 0.18) }}>
      <svg width={size} height={size} viewBox="0 0 24 24" style={{ position: "absolute", left: 0, top: 0 }}>
        <path d={STAR_PATH} fill={look.well} stroke={look.edge} strokeWidth={1} />
      </svg>
      {fill > 0 && (
        <div style={{ display: "flex", position: "absolute", left: 0, top: 0, width: size * fill, height: size, overflow: "hidden" }}>
          <svg width={size} height={size} viewBox="0 0 24 24">
            <path d={STAR_PATH} fill={look.mark} />
          </svg>
        </div>
      )}
    </div>
  );
}

/** A cover on a card. One that is missing or wouldn't load is the book's title on a plain tile. */
export function CoverTile({ look, src, title, width, marginLeft = 0, shadow }: { look: CardLook; src: string | null; title: string; width: number; marginLeft?: number; shadow?: string }) {
  const height = Math.round(width * 1.5);
  const radius = Math.round(width / 16);
  return src ? (
    // eslint-disable-next-line @next/next/no-img-element -- drawn into a picture, not a page
    <img src={src} alt="" width={width} height={height} style={{ objectFit: "cover", marginLeft, borderRadius: radius, border: `1px solid ${look.edge}`, ...(shadow ? { boxShadow: shadow } : {}) }} />
  ) : (
    <div
      style={{
        display: "flex",
        alignItems: "center",
        justifyContent: "center",
        width,
        height,
        marginLeft,
        padding: Math.round(width / 12),
        borderRadius: radius,
        border: `1px solid ${look.edge}`,
        ...(shadow ? { boxShadow: shadow } : {}),
        backgroundColor: look.well,
        color: look.ink,
        fontSize: Math.max(13, Math.round(width / 8.5)),
        lineHeight: 1.2,
        textAlign: "center",
      }}
    >
      {clip(title, width < 120 ? 28 : 44)}
    </div>
  );
}

/**
 * The app's mark and address, on every picture, so whoever sees one knows where it came
 * from. A reader who made a bookplate has it stamped in front: their mark, never their name.
 */
export function CardBrand({ look, size = 28, plate, address = "bookworms.live" }: { look: CardLook; size?: number; plate?: Bookplate | null; address?: string }) {
  return (
    <div style={{ display: "flex", alignItems: "center", fontSize: size, fontWeight: 600, color: look.soft }}>
      {plate && (
        <div style={{ display: "flex", marginRight: Math.round(size * 0.8) }}>
          <CardBookplate plate={plate} size={Math.round(size * 3)} />
        </div>
      )}
      <div
        style={{
          width: size + 2,
          height: size + 2,
          borderRadius: Math.round(size / 3),
          marginRight: Math.round(size / 2),
          ...(look.accent ? { backgroundColor: look.accent } : { backgroundImage: "linear-gradient(100deg, #e8a44a, #d9645a 48%, #7b5ea7)" }),
        }}
      />
      {address}
    </div>
  );
}

// The Internet Archive, where Open Library keeps most covers, can take a couple of seconds.
const COVER_TIMEOUT_MS = 4000;
const COVER_HOPS = 4;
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
    // Our own copy first (src/lib/stored-covers.ts): one quick read from storage instead of
    // Open Library's hops. No copy yet: on to Open Library as before.
    const copy = storedCoverCopyUrl(url, storage);
    if (copy) {
      const own = await asDataUrl(await fetch(copy, { signal, redirect: "manual" }));
      if (own) return own;
    }
    let at: string = url;
    let res = await fetch(at, { signal, redirect: "manual" });
    // Open Library sends covers on to the Internet Archive, which sends them on to one of its
    // servers. Each hop is checked like the first.
    for (let hop = 0; hop < COVER_HOPS && res.status >= 300 && res.status < 400; hop++) {
      const next = quoteCardCoverNext(at, res.headers.get("location"), storage);
      if (!next) return null;
      at = next;
      res = await fetch(at, { signal, redirect: "manual" });
    }
    return await asDataUrl(res);
  } catch {
    return null;
  }
}

/** A fetched picture as a data URL, or null when it isn't a usable JPEG or PNG. */
async function asDataUrl(res: Response): Promise<string | null> {
  const type = res.headers.get("content-type")?.split(";")[0].trim() ?? "";
  if (!res.ok || !["image/jpeg", "image/png"].includes(type)) return null;
  const bytes = Buffer.from(await res.arrayBuffer());
  // Open Library answers a missing cover with a 1x1 picture.
  if (bytes.length < 1000 || bytes.length > COVER_MAX_BYTES) return null;
  return `data:${type};base64,${bytes.toString("base64")}`;
}

/** Cuts text to a length with an ellipsis. */
export const clip = (text: string, max: number) => (text.length > max ? `${text.slice(0, max - 1).trimEnd()}…` : text);
