/**
 * How the rows of a pop-up menu look (View, Filter, the three-dot menus). Plain strings
 * in a file of their own, so pages drawn on the server can use them too.
 */
export const menuHeading = "px-3 pt-2 pb-1 text-xs font-medium uppercase tracking-wide text-ink-faint";
export const menuItem =
  "flex min-h-11 w-full items-center justify-between gap-3 rounded-xl px-3 py-2 text-left text-sm text-ink hover:bg-surface-sunken focus-visible:bg-surface-sunken focus-visible:-outline-offset-2 sm:min-h-9";
/** A row that removes or reports something: set apart by color, under a divider. */
export const menuItemDanger =
  "flex min-h-11 w-full items-center justify-between gap-3 rounded-xl px-3 py-2 text-left text-sm text-danger hover:bg-surface-sunken focus-visible:bg-surface-sunken focus-visible:-outline-offset-2 sm:min-h-9";

/** A choice drawn as a chip, for panels with several short choices side by side (View, Filter). */
export const menuChip = (on: boolean) =>
  `inline-flex min-h-10 items-center gap-1.5 rounded-full border px-3.5 text-sm font-medium transition-colors focus-visible:-outline-offset-2 sm:min-h-8 ${
    on ? "border-transparent bg-primary text-primary-ink" : "border-line text-ink-muted hover:border-line-strong hover:text-ink"
  }`;

/** The Library's Filter and View buttons. */
export const toolButton =
  "glass inline-flex h-9 shrink-0 items-center gap-1.5 whitespace-nowrap rounded-full border border-line px-3.5 text-sm font-medium text-ink transition-colors hover:border-line-strong";
/** Filter while it's narrowing the Library: cream, so it's never forgotten. */
export const toolButtonOn =
  "inline-flex h-9 shrink-0 items-center gap-1.5 whitespace-nowrap rounded-full border border-transparent bg-primary px-3.5 text-sm font-medium text-primary-ink transition-colors";
