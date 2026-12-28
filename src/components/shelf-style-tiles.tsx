"use client";

import { SHELF_LABELS, SHELF_STYLES, type ShelfStyle } from "@/domain/shelf-look";
import { cn } from "@/lib/cn";
import { ShelfSample } from "./shelf-look";

/** Three book spines, to show a board with something on it. */
export function Spines() {
  return (
    <>
      <span aria-hidden className="h-9 w-2.5 rounded-[2px] bg-ink-muted" />
      <span aria-hidden className="h-11 w-3 rounded-[2px] bg-accent" />
      <span aria-hidden className="h-8 w-2.5 rounded-[2px] bg-ink-faint" />
    </>
  );
}

/**
 * The boards your books can stand on, each drawn with a few books on it: in Bookcase look and
 * Make it yours, and in the Library's options, where they sit five across (`compact`) among its
 * other rows of menu choices.
 */
export function ShelfStyleTiles<S extends ShelfStyle>({
  value,
  onPick,
  compact = false,
  styles = SHELF_STYLES as readonly ShelfStyle[] as readonly S[],
}: {
  value: S;
  onPick: (shelf: S) => void;
  compact?: boolean;
  /** Fewer boards to pick from: a club's room always has one. */
  styles?: readonly S[];
}) {
  return (
    <div className={cn("grid", compact ? "w-full grid-cols-5 gap-1.5 @xl/options:max-w-sm" : cn("gap-2", styles.length === 4 ? "grid-cols-4" : "grid-cols-3 sm:grid-cols-5"))}>
      {styles.map((shelf) => (
        <button
          key={shelf}
          type="button"
          {...(compact ? { role: "menuitemradio", "aria-checked": value === shelf } : { "aria-pressed": value === shelf })}
          onClick={() => onPick(shelf)}
          className={cn(
            "flex min-h-11 min-w-0 flex-col items-center rounded-xl border text-xs transition-colors",
            compact ? "gap-1.5 px-1 pb-1.5 pt-2 focus-visible:-outline-offset-2" : "gap-2 px-2 pb-2 pt-3",
            value === shelf ? "border-ink bg-surface text-ink" : "border-line text-ink-muted hover:border-line-strong",
          )}
        >
          <ShelfSample shelf={shelf} className={cn("w-full", compact ? "px-1" : "px-2")}>
            <Spines />
          </ShelfSample>
          {SHELF_LABELS[shelf]}
        </button>
      ))}
    </div>
  );
}
