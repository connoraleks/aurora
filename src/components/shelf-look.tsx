import { KEEPSAKE_ART, KEEPSAKE_BOX } from "@/domain/keepsake-art";
import { SHELF_BACK_WOOD, SHELF_MATERIALS, type Keepsake, type ShelfBack, type ShelfStyle } from "@/domain/shelf-look";
import { cn } from "@/lib/cn";

/**
 * What the shelf rules in globals.css read from the element the boards belong to: the shelf
 * style and its back, and their colors as custom properties. Nothing without a shelf style,
 * which has no back either.
 */
export function shelfProps({ shelf, back }: { shelf: ShelfStyle; back: ShelfBack }): { "data-shelf"?: ShelfStyle; "data-back"?: ShelfBack; style?: React.CSSProperties } {
  if (shelf === "none") return {};
  const m = SHELF_MATERIALS[shelf];
  const wood = SHELF_BACK_WOOD[shelf];
  return {
    "data-shelf": shelf,
    "data-back": back === "none" ? undefined : back,
    style: {
      "--shelf-top": m.top,
      "--shelf-from": m.faceFrom,
      "--shelf-to": m.faceTo,
      "--shelf-edge": m.edge,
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

/** A short run of shelf for the editor: a board with whatever stands on it. */
export function ShelfSample({ shelf, back = "none", children, className }: { shelf: ShelfStyle; back?: ShelfBack; children?: React.ReactNode; className?: string }) {
  return (
    <span className={cn("shelf-sample relative flex items-end justify-center gap-1", className)} {...shelfProps({ shelf, back })}>
      {children}
      {shelf !== "none" && <span aria-hidden className="shelf-sample-board" />}
    </span>
  );
}
