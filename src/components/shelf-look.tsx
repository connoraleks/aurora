import { KEEPSAKE_ART, KEEPSAKE_BOX } from "@/domain/keepsake-art";
import { KEEPSAKE_INFO, SHELF_MATERIALS, keepsakeStampName, type Keepsake, type ShelfStyle } from "@/domain/shelf-look";
import { cn } from "@/lib/cn";

/** A board's colors as the custom properties the shelf rules in globals.css read. */
export function shelfVars(shelf: ShelfStyle): React.CSSProperties | undefined {
  if (shelf === "none") return undefined;
  const m = SHELF_MATERIALS[shelf];
  return { "--shelf-top": m.top, "--shelf-from": m.faceFrom, "--shelf-to": m.faceTo, "--shelf-edge": m.edge } as React.CSSProperties;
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

/** A keepsake standing among the books of a cover grid, the size of a small book. */
export function KeepsakeTile({ keepsake }: { keepsake: Keepsake }) {
  const label = `${KEEPSAKE_INFO[keepsake].name}, a keepsake from the ${keepsakeStampName(keepsake)} stamp`;
  return (
    <span className="shelf-stand relative block aspect-[2/3] overflow-visible" title={label}>
      <KeepsakeMark keepsake={keepsake} title={label} className="absolute inset-x-[9%] bottom-0 w-[82%]" />
      <span aria-hidden className="shelf-shadow absolute inset-x-[16%] -bottom-1.5 h-3 rounded-full bg-black/35 blur-md" />
    </span>
  );
}

/** A short run of shelf for the editor: a board with whatever stands on it. */
export function ShelfSample({ shelf, children, className }: { shelf: ShelfStyle; children?: React.ReactNode; className?: string }) {
  return (
    <span className={cn("shelf-sample relative flex items-end justify-center gap-1", className)} style={shelfVars(shelf)} data-shelf={shelf}>
      {children}
      {shelf !== "none" && <span aria-hidden className="shelf-sample-board" />}
    </span>
  );
}
