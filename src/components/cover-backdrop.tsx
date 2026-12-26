import type { CSSProperties } from "react";
import { smallerCover, toneFor } from "@/components/ui/book-cover";
import { storedCoverSrc } from "@/domain/stored-covers";
import { cn } from "@/lib/cn";
import { SOFT_GLOW } from "@/components/soft-glow";

type BackdropBook = { title: string; cover_url: string | null };

/** A cover (or its placeholder tone) used purely as colour: callers blur it. */
function CoverWash({ book, className, style }: { book: BackdropBook; className?: string; style?: CSSProperties }) {
  if (book.cover_url) {
    // eslint-disable-next-line @next/next/no-img-element -- decorative, blurred to colour only
    return <img src={storedCoverSrc(smallerCover(book.cover_url))} alt="" decoding="async" className={cn("object-cover", className)} style={style} />;
  }
  const [from, to] = toneFor(book.title);
  return <div className={className} style={{ background: `linear-gradient(160deg, ${from}, ${to})`, ...style }} />;
}

// Fixed specks (no randomness, so server and client agree). x/y in %, size in px, delay in s.
const DUST = [
  [22, 12, 9, 0],
  [31, 34, 4, 3],
  [38, 8, 14, 6],
  [46, 26, 5, 1.5],
  [54, 16, 3, 4.5],
  [61, 40, 11, 2],
  [67, 10, 4, 7],
  [72, 30, 7, 5],
  [27, 52, 3, 8],
  [43, 46, 6, 2.5],
  [58, 58, 4, 9],
  [76, 50, 12, 3.5],
  [18, 30, 5, 6.5],
  [50, 4, 6, 8.5],
] as const;

const fadeDown = "linear-gradient(to bottom, #000 30%, transparent)";
const fadeUp = "linear-gradient(to top, #000, transparent)";

/** How strongly the brand glow shows behind a page in the app's own look. */
const WASH = "var(--theme-wash)";
/** 1 when your theme's backdrop color reaches the whole app (set in src/app/(app)/layout.tsx), else 0. */
const APP_WASH = "var(--app-wash, 0)";

/**
 * The brand's glow washing down from the top and faintly up from the bottom, behind a profile
 * that keeps the app's own look. Reads --page-backdrop from the nearest theme.
 */
export function GlowLayers() {
  return (
    <>
      <div
        className="bg-page-backdrop absolute inset-x-0 top-0 h-[max(46rem,85vh)]"
        style={{ opacity: `calc(${WASH})`, maskImage: fadeDown, WebkitMaskImage: fadeDown }}
      />
      <div
        className="bg-page-backdrop absolute inset-x-0 bottom-0 h-[55vh]"
        style={{ opacity: `calc(${WASH} * 0.45)`, maskImage: fadeUp, WebkitMaskImage: fadeUp }}
      />
    </>
  );
}

/**
 * Lore-style backdrop: the book you're reading, blown up and blurred behind the page, with
 * the rest of your shelf glowing in along the bottom, a few drifting dust specks and fine grain.
 * Sized to the viewport so a phone, a tablet and a big monitor all get the same wash of colour.
 * The reader's cover glow setting (Customize your page > Theme) scales it through --backdrop-scale and
 * in "calm" softens the cover and hides the shelf glow and dust (see [data-backdrop] in globals.css).
 * When your theme has a backdrop color (`wash="app"`), it fills the page as on every other screen
 * and the cover tints it from the top, at the brightness your color already has. The cover glow
 * setting never touches the color itself: "Off" or a glow of 0 looks like a page with no cover.
 * In "Cover glow" the shelf still glows along the bottom, over your color, so it never looks
 * the same as "Calm". With no other books, the shelf glow is the cover itself.
 * A profile's own page brings its own color ("page"), or with "Book cover" none at all, so your
 * color stays out of a friend's page.
 */
export function CoverBackdrop({
  book,
  shelf = [],
  className,
  wash = "app",
  layer = "page",
}: {
  book: BackdropBook;
  shelf?: BackdropBook[];
  className?: string;
  wash?: "app" | "page" | "none";
  /** "app" behind every screen (your theme's books); a page's own backdrop covers it. */
  layer?: "app" | "page";
}) {
  // No other books: the cover glows along the bottom too, so "Cover glow" still differs from "Calm".
  // Over your color a cover lends its hue, not its brightness, so text reads on any cover.
  const mixBlendMode = (wash !== "none" ? "var(--cover-blend, normal)" : "normal") as CSSProperties["mixBlendMode"];
  const washShare = wash === "page" ? "1" : APP_WASH;
  const glow = (shelf.length > 0 ? shelf : [book]).slice(0, 6);
  return (
    <div aria-hidden data-backdrop-layer={layer} className={cn("pointer-events-none fixed inset-0 -z-10 transform-gpu overflow-hidden bg-bg [contain:strict]", className)}>
      <div className="relative h-full">
        {wash !== "none" && <div className="bg-page-wash absolute inset-0" style={{ opacity: washShare }} />}
        <div
          className="absolute -top-[max(12rem,12vw)] left-1/2 h-[max(52rem,62vw)] w-[max(84rem,100vw)] -translate-x-[58%]"
          style={{
            mixBlendMode,
            // --calm-cover: "Calm" keeps the cover softer than "Cover glow" (globals.css).
            opacity: `calc(var(--backdrop-opacity) * var(--backdrop-scale, 1) * ${wash !== "none" ? "var(--calm-cover-on-color, var(--calm-cover, 1)) * var(--cover-strength, 1)" : "var(--calm-cover, 1)"})`,
            maskImage: "radial-gradient(closest-side, #000 35%, transparent)",
            WebkitMaskImage: "radial-gradient(closest-side, #000 35%, transparent)",
          }}
        >
          <CoverWash book={book} className="size-full scale-110 blur-[max(90px,7vw)] saturate-150" />
        </div>

        <div
          className="absolute top-[15vh] -right-[10vw] size-[max(34rem,45vw)] scale-[1.8]"
          // The app's own second glow steps aside when your backdrop color shares the page.
          style={{
            background: SOFT_GLOW("var(--glow-2)"),
            opacity: `calc(var(--glow-opacity) * var(--backdrop-scale, 1)${wash !== "none" ? ` * (1 - ${washShare})` : ""})`,
          }}
        />

        {/* Phones show the first three (see .backdrop-shelf in globals.css), spread across the width. */}
        <div className="backdrop-extra backdrop-shelves absolute inset-0" style={{ mixBlendMode, "--glow-count": glow.length, "--glow-count-sm": Math.min(glow.length, 3) } as CSSProperties}>
          {glow.map((b, i) => (
            <div
              key={`${b.title}-${i}`}
              className="backdrop-shelf absolute -bottom-[18vh] size-[max(28rem,30vw)] overflow-hidden rounded-full blur-[max(100px,6vw)] saturate-150"
              style={{
                left: `calc(-6% + ${i} * 100% / var(--glow-n))`,
                opacity: "calc(var(--shelf-glow-opacity) * var(--backdrop-scale, 1))",
              }}
            >
              <CoverWash book={b} className="size-full" />
            </div>
          ))}
        </div>

        {DUST.map(([x, y, size, delay]) => (
          <span
            key={`${x}-${y}`}
            className="backdrop-extra backdrop-dust absolute animate-dust rounded-full bg-[var(--dust)] motion-reduce:animate-none"
            style={{
              left: `${x}%`,
              top: `${y}%`,
              width: size,
              height: size,
              filter: size > 9 ? "blur(3px)" : "blur(1px)",
              animationDelay: `-${delay}s`,
            }}
          />
        ))}
      </div>
      <div className="absolute inset-0 bg-grain" />
      <div className="absolute inset-0 bg-[radial-gradient(140%_120%_at_50%_35%,transparent_60%,var(--bg))]" />
    </div>
  );
}

/** Same idea inside a card: the cover bleeding in from the left behind the text. */
export function CoverTint({ book }: { book: BackdropBook }) {
  return (
    <div
      aria-hidden
      className="absolute inset-0"
      style={{
        opacity: "calc(var(--card-tint-opacity) * var(--backdrop-scale, 1))",
        maskImage: "linear-gradient(90deg, #000, transparent 75%)",
        WebkitMaskImage: "linear-gradient(90deg, #000, transparent 75%)",
        // On your theme's color a bright cover would wash out the card's small text.
        filter: "brightness(var(--card-tint-brightness, 1))",
      }}
    >
      <CoverWash book={book} className="size-full scale-125 blur-2xl saturate-150" />
    </div>
  );
}
