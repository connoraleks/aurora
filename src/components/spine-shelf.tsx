import Link from "next/link";
import { type SpineMark, type SpineRect } from "@/domain/spine-bindings";
import { SPINE_TYPE, fallbackPalette, spinePaint, type SpineLayout, type SpinePalette } from "@/domain/spines";
import type { ShelfLook } from "@/domain/shelf-look";
import { cn } from "@/lib/cn";
import { SPINE_FONT_CLASS } from "@/lib/spine-fonts";
import { shelfProps } from "./shelf-look";

/** A size as a share of the shelf's height (--spine-h, set by .spine-shelf in globals.css). */
const h = (share: number) => `calc(var(--spine-h) * ${share})`;

const place = (box: SpineRect) => ({ left: h(box.x), top: h(box.y), width: h(box.w), height: h(box.h) });

/** The class that paints each thing printed on a spine (globals.css). */
const MARK_CLASS: Record<SpineMark["kind"], string> = {
  rule: "spine-rule",
  hairline: "spine-hairline",
  block: "spine-block",
  stripe: "spine-block",
  band: "spine-raised",
  label: "spine-label",
  diamond: "spine-diamond",
  lozenge: "spine-lozenge",
  dot: "spine-dot",
};

/** The bindings printed on a smooth jacket or paperback; the rest are woven cloth or leather. */
const SMOOTH = new Set<SpineLayout["binding"]>(["jacket", "block", "stripe"]);

/**
 * One book standing spine-out, bound to suit its genre: its cover's colors as they'd look
 * printed, the rules or blocks of its binding, the title down the spine in its genre's type and
 * the author's surname. Everything's size and place comes from spineLayout (src/domain/spines.ts),
 * the same rules the iPhone app draws with.
 */
export function SpineFace({ title, layout, palette, className }: { title: string; layout: SpineLayout; palette?: SpinePalette | null; className?: string }) {
  const paint = spinePaint(palette ?? fallbackPalette(title));
  const { binding, author } = layout;
  const type = SPINE_TYPE[layout.style];
  const face = cn(SPINE_FONT_CLASS[layout.style], type.upper && "uppercase tracking-[0.04em]");
  return (
    <span
      aria-hidden
      className={cn("spine", SMOOTH.has(binding) && "spine-smooth", binding === "stripe" && "spine-paperback", className)}
      style={
        {
          width: h(layout.width),
          height: h(layout.height),
          "--spine-base": paint.base,
          "--spine-accent": binding === "jacket" || binding === "block" ? paint.plate : paint.accent,
          "--spine-ink": paint.ink,
          "--spine-paper": paint.paper,
          "--spine-paper-ink": paint.paperInk,
        } as React.CSSProperties
      }
    >
      {layout.marks.map((mark, i) => (
        <span key={i} className={cn("spine-mark", MARK_CLASS[mark.kind])} style={place(mark)} />
      ))}
      <span className={cn("spine-text", face)} style={{ ...place(layout.title), fontSize: h(layout.title.size), color: binding === "label" ? paint.paperInk : paint.ink }}>
        {layout.title.lines.map((line, i) => (
          <span key={i}>{line}</span>
        ))}
      </span>
      {author && (
        <span
          className={cn("spine-text", author.across ? cn("spine-across", face) : "spine-author")}
          style={{ ...place(author), fontSize: h(author.size), color: binding === "jacket" ? paint.plateInk : paint.ink }}
        >
          <span>{author.text}</span>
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
