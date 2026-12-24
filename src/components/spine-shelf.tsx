import Link from "next/link";
import { SPINE_BANDS, SPINE_TYPE, fallbackPalette, type SpineLayout, type SpinePalette } from "@/domain/spines";
import type { ShelfLook } from "@/domain/shelf-look";
import { cn } from "@/lib/cn";
import { SPINE_FONT_CLASS } from "@/lib/spine-fonts";
import { shelfProps } from "./shelf-look";

/** A size as a share of the shelf's height (--spine-h, set by .spine-shelf in globals.css). */
const h = (share: number) => `calc(var(--spine-h) * ${share})`;

/**
 * One book standing spine-out: its cover's colors, two bands near the top, the title down the
 * spine in its genre's type and the author's surname at the foot. Sizes come from
 * spineLayout (src/domain/spines.ts), the same rules the iPhone app draws with.
 */
export function SpineFace({ title, layout, palette, className }: { title: string; layout: SpineLayout; palette?: SpinePalette | null; className?: string }) {
  const colors = palette ?? fallbackPalette(title);
  const type = SPINE_TYPE[layout.style];
  return (
    <span
      className={cn("spine", className)}
      style={{ width: h(layout.width), height: h(layout.height), backgroundColor: colors.base, color: colors.ink, "--spine-accent": colors.accent } as React.CSSProperties}
    >
      {SPINE_BANDS.map((b) => (
        <span key={b.top} aria-hidden className="spine-band" style={{ top: h(b.top), opacity: b.opacity }} />
      ))}
      <span aria-hidden className={cn("spine-title", SPINE_FONT_CLASS[layout.style], type.upper && "uppercase tracking-[0.04em]")} style={{ fontSize: h(layout.titleSize) }}>
        {layout.lines.map((line, i) => (
          <span key={i}>{line}</span>
        ))}
      </span>
      {layout.author && (
        <span aria-hidden className="spine-author" style={{ fontSize: h(layout.authorSize) }}>
          <span>{layout.author}</span>
        </span>
      )}
    </span>
  );
}

/** A book on a spine shelf, opening its page. */
export function SpineLink({ href, label, title, layout, palette }: { href: string; label: string; title: string; layout: SpineLayout; palette?: SpinePalette | null }) {
  return (
    <Link href={href} title={label} aria-label={label} className="spine-link group">
      <SpineFace title={title} layout={layout} palette={palette} className="transition-transform duration-200 group-hover:-translate-y-1.5 group-focus-visible:-translate-y-1.5" />
    </Link>
  );
}

/** A book of the series you don't have yet: an empty dashed spine that opens it to add. */
export function MissingSpine({ href, title, position, layout }: { href: string; title: string; position: number | null; layout: SpineLayout }) {
  return (
    <Link
      href={href}
      title={`Add ${title}`}
      aria-label={`${position != null ? `#${position} ` : ""}${title}, not in your library. Add it`}
      className="spine-missing shelf-empty"
      style={{ width: h(Math.max(layout.width, 0.16)), height: h(layout.height) }}
    >
      <span aria-hidden className="text-sm font-semibold">+</span>
      <span aria-hidden className="spine-missing-title">{title}</span>
    </Link>
  );
}

/** A row of spines standing on boards: every line of books gets its own board. */
export function SpineShelf({ children, look }: { children: React.ReactNode; look?: ShelfLook }) {
  return (
    <ul className="spine-shelf" data-shelf-tiles {...(look && shelfProps(look))}>
      {children}
    </ul>
  );
}
