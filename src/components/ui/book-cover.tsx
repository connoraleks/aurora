import type { CSSProperties, ReactNode, Ref } from "react";
import { storedCoverSrc } from "@/domain/stored-covers";
import { cn } from "@/lib/cn";

// Deep, bookish tones for covers we don't have, picked by title so each book keeps its own.
const PLACEHOLDER_TONES = [
  ["#7a3b2a", "#24130f"],
  ["#2d4a3e", "#0f1a16"],
  ["#5a1f24", "#160809"],
  ["#3b3a6b", "#121226"],
  ["#6b4a1f", "#1d140a"],
  ["#4a5560", "#14181c"],
  ["#6b2f4a", "#1c0c14"],
  ["#2f4f6b", "#0d1620"],
] as const;

/**
 * A smaller copy of an Open Library cover (they're stored as -L, often 500-1000px tall).
 * Thumbnails and blurred backdrops don't need the full size. Other hosts pass through.
 */
export function smallerCover(url: string): string {
  return url.replace(/^(https:\/\/covers\.openlibrary\.org\/b\/[a-z]+\/[^/]+)-L\.jpg$/, "$1-M.jpg");
}

// Width classes small enough that the -M cover (180px wide) is sharp even at 3x.
const SMALL_WIDTH = /^w-(?:6|8|10|12|14)$/;

export function toneFor(title: string) {
  let h = 0;
  for (const ch of title) h = (h * 31 + ch.charCodeAt(0)) >>> 0;
  return PLACEHOLDER_TONES[h % PLACEHOLDER_TONES.length];
}

export type BookCoverProps = {
  title: string;
  authors?: string[];
  src?: string | null;
  className?: string;
  /** The page's main cover: load it straight away instead of lazily. */
  priority?: boolean;
  /** A bigger copy of the same art (src/lib/cover-art.ts), offered to sharp screens. */
  large?: { url: string; width: number } | null;
  /** The drawn width, for choosing between src and large, e.g. "128px". */
  sizes?: string;
};

/**
 * Cover image, or a typographic placeholder when there isn't one.
 * Always has meaningful alt text (the old app used alt="" everywhere).
 */
export function BookCover({
  title,
  authors,
  src,
  className,
  priority = false,
  large,
  sizes,
  frameRef,
}: BookCoverProps & {
  /** The drawn element, for a cover that grows into its book page (cover-morph.tsx). */
  frameRef?: Ref<HTMLElement>;
}) {
  const alt = `Cover of ${title}${authors?.length ? ` by ${authors.join(", ")}` : ""}`;
  // Callers size covers with a width class; only fall back to w-24 when they don't.
  const sized = className?.split(/\s+/).some((c) => /^(?:[a-z]+:)?w-/.test(c));
  // The corners follow the size: a tenth of the width, up to 6px, so a small cover isn't a pill
  // (CoverShape on the iPhone). A percent up and down is of the height, hence the second one.
  const frame = cn("aspect-[2/3] shrink-0 overflow-hidden rounded-[min(6px,10%)_/_min(6px,6.667%)] shadow-md ring-1 ring-white/10", !sized && "w-24", className);
  if (src) {
    const small = className?.split(/\s+/).some((c) => SMALL_WIDTH.test(c));
    return (
      // eslint-disable-next-line @next/next/no-img-element -- covers come from Google Books / Open Library
      <img
        ref={frameRef as Ref<HTMLImageElement>}
        // Open Library covers load from our own copy (src/domain/stored-covers.ts).
        src={storedCoverSrc(small ? smallerCover(src) : src)}
        // Open Library's -L copies are about 330px wide; 3x screens get the large art.
        srcSet={!small && large && sizes ? `${storedCoverSrc(src)} 330w, ${large.url} ${large.width}w` : undefined}
        sizes={!small && large && sizes ? sizes : undefined}
        alt={alt}
        referrerPolicy="no-referrer"
        loading={priority ? "eager" : "lazy"}
        decoding="async"
        fetchPriority={priority ? "high" : undefined}
        className={cn(frame, "object-cover")}
      />
    );
  }
  const [from, to] = toneFor(title);
  return (
    <div
      ref={frameRef as Ref<HTMLDivElement>}
      role="img"
      aria-label={alt}
      className={cn(frame, "relative flex flex-col justify-end gap-1 p-2.5 text-white @container")}
      style={{ background: `linear-gradient(160deg, ${from}, ${to})` }}
    >
      <span aria-hidden className="absolute inset-0 bg-[radial-gradient(circle_at_30%_20%,rgb(255_255_255/0.18),transparent_60%)]" />
      {/* Tiny covers (lists) show just the colour; the alt text carries the title. */}
      <span className="relative hidden font-display text-[13px] leading-tight font-semibold [text-wrap:balance] @[4.5rem]:block @[8rem]:text-base">
        {title}
      </span>
      {authors?.[0] && (
        <span className="relative hidden truncate text-[9px] tracking-[0.12em] uppercase opacity-70 @[4.5rem]:block">{authors[0]}</span>
      )}
    </div>
  );
}

/**
 * A cover drawn as a real book (`.book-lit` in globals.css): a crease along the spine, light
 * across the front, the pages' edge and a shadow. Wrap it around a `BookCover` or `MorphCover`
 * where books stand or lie; a small thumbnail in a list stays flat.
 */
export function LitBook({ className, style, children }: { className?: string; style?: CSSProperties; children: ReactNode }) {
  return (
    <span className={cn("book-lit", className)} style={style}>
      {children}
    </span>
  );
}
