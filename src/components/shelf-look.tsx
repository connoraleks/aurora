import { KEEPSAKE_ART, KEEPSAKE_BOX } from "@/domain/keepsake-art";
import type { ShelfLabel } from "@/domain/shelf-label";
import { SHELF_BACK_WOOD, SHELF_LABEL_COLORS, SHELF_MATERIALS, type Keepsake, type ShelfBack, type ShelfEdge, type ShelfStyle } from "@/domain/shelf-look";
import { percentText } from "@/domain/progress";
import { storedCoverSrc } from "@/domain/stored-covers";
import { cn } from "@/lib/cn";
import { Stars } from "./star-rating";
import { Avatar } from "./ui/avatar";
import { toneFor } from "./ui/book-cover";
import { ProgressBar } from "./ui/progress";

/**
 * What the shelf rules in globals.css read from the element the boards belong to: the shelf
 * style, its back and its edge, and their colors as custom properties. Nothing without a shelf style,
 * which has no back either.
 */
export function shelfProps({ shelf, back, edge }: { shelf: ShelfStyle; back: ShelfBack; edge: ShelfEdge }): {
  "data-shelf"?: ShelfStyle;
  "data-back"?: ShelfBack;
  "data-edge"?: ShelfEdge;
  style?: React.CSSProperties;
} {
  if (shelf === "none") return {};
  const m = SHELF_MATERIALS[shelf];
  const wood = SHELF_BACK_WOOD[shelf];
  const label = SHELF_LABEL_COLORS[shelf];
  return {
    "data-shelf": shelf,
    "data-back": back === "none" ? undefined : back,
    "data-edge": edge === "labels" ? "labels" : "thin",
    style: {
      "--shelf-top": m.top,
      "--shelf-from": m.faceFrom,
      "--shelf-to": m.faceTo,
      "--shelf-edge": m.edge,
      "--label-fill": label.fill,
      "--label-ink": label.ink,
      "--label-quiet": label.quiet,
      "--label-star": label.star,
      ...(back === "wood" && { "--back-from": wood.from, "--back-to": wood.to }),
    } as React.CSSProperties,
  };
}

/**
 * The board under one row of a cover grid. Every tile of a `.shelved` grid carries one; the
 * rules in globals.css show only the first of each row and stretch it across the row.
 */
export function ShelfPlank() {
  return (
    <span aria-hidden className="shelf-plank">
      <span />
    </span>
  );
}

/** What stands under a tile on a thin edge with names: its name on the page, and a small count for a stack. */
export function ThinName({ number, title, count }: { number?: number | null; title: string; count?: number }) {
  return (
    <span className="flex items-baseline justify-between gap-2 text-xs">
      <span className="truncate font-medium text-ink">
        {number != null && <span className="font-normal text-ink-faint">#{number} </span>}
        {title}
      </span>
      {count !== undefined && <span className="shrink-0 text-ink-faint">{count}</span>}
    </span>
  );
}

/**
 * A label on the shelf's edge, under what stands there. It takes the board's whole height, so
 * every tile of a row ends where its board does and the next shelf can start right there.
 * `named` is off where something beside it already says the title to a screen reader.
 */
export function ShelfEdgeLabel({ label, named = false }: { label: ShelfLabel; named?: boolean }) {
  const { second } = label;
  return (
    <span className="shelf-label">
      <span aria-hidden={named || undefined} className="shelf-label-title">
        {label.number && <span className="shelf-label-quiet font-normal">{label.number} </span>}
        {label.title}
      </span>
      <span className="shelf-label-second">
        {label.who && (
          <span aria-hidden className="shrink-0 leading-none">
            <Avatar name={label.who.display_name} src={label.who.avatar_url} size="xs" />
          </span>
        )}
        {second.kind === "stars" ? (
          <Stars rating={second.rating} className="h-full" starClassName="size-[0.6875rem]" />
        ) : second.kind === "progress" ? (
          <>
            {label.who && <span className="sr-only">With {label.who.display_name}</span>}
            <ProgressBar value={second.percent} label={`${label.title} progress`} className="h-1 min-w-0 flex-1" />
            <span aria-hidden>{percentText(second.percent)}</span>
          </>
        ) : (
          <span className="truncate">{second.text}</span>
        )}
        {label.end && <span className="ml-auto shrink-0">{label.end}</span>}
      </span>
    </span>
  );
}

/** A cover's art as decoration: the picture again (already loaded), or the tone of a book without one. */
function CoverArt({ title, src }: { title: string; src: string | null }) {
  return src ? (
    // eslint-disable-next-line @next/next/no-img-element -- the same picture as the cover beside it
    <img src={storedCoverSrc(src)} alt="" loading="lazy" decoding="async" referrerPolicy="no-referrer" />
  ) : (
    <span style={{ background: toneFor(title)[0] }} />
  );
}

/** A book standing on glass, mirrored in the board under it. Only a glass shelf shows it (globals.css). */
export function CoverReflection({ title, src }: { title: string; src: string | null }) {
  return (
    <span aria-hidden className="shelf-reflection">
      <CoverArt title={title} src={src} />
    </span>
  );
}

/** The light around a book being read, in its cover's own colors. Follows the Cover glow setting. */
export function BookGlow({ title, src }: { title: string; src: string | null }) {
  return (
    <span aria-hidden className="book-glow">
      <CoverArt title={title} src={src} />
    </span>
  );
}

/** One keepsake, drawn standing on the bottom edge of its box. Size it with a width class. */
export function KeepsakeMark({ keepsake, className, title }: { keepsake: Keepsake; className?: string; title?: string }) {
  return (
    <svg
      viewBox={`0 0 ${KEEPSAKE_BOX.width} ${KEEPSAKE_BOX.height}`}
      className={cn("block h-auto", className)}
      role={title ? "img" : undefined}
      aria-label={title}
      aria-hidden={title ? undefined : true}
    >
      {KEEPSAKE_ART[keepsake].map((layer, i) =>
        layer.stroke ? (
          <path key={i} d={layer.d} fill="none" stroke={layer.stroke} strokeWidth={layer.width} strokeLinecap="round" strokeLinejoin="round" />
        ) : (
          <path key={i} d={layer.d} fill={layer.fill} fillOpacity={layer.opacity} />
        ),
      )}
    </svg>
  );
}

/** A short run of shelf for the editor: a board with whatever stands on it, and a label set into it when given one. */
export function ShelfSample({
  shelf,
  back = "none",
  label,
  children,
  className,
}: {
  shelf: ShelfStyle;
  back?: ShelfBack;
  label?: ShelfLabel;
  children?: React.ReactNode;
  className?: string;
}) {
  return (
    <span className={cn("shelf-sample relative flex items-end justify-center gap-1", className)} {...shelfProps({ shelf, back, edge: label ? "labels" : "thin" })}>
      <span className="shelf-sample-things flex min-w-0 items-end justify-center gap-1">{children}</span>
      {shelf !== "none" && (
        <span aria-hidden className="shelf-sample-board">
          {label && <ShelfEdgeLabel label={label} />}
        </span>
      )}
    </span>
  );
}
