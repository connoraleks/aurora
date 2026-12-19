/**
 * How the rows of a pop-up menu look (Arrange, Filter, the three-dot menus). Plain strings
 * in a file of their own, so pages drawn on the server can use them too.
 */
export const menuHeading = "px-3 pt-2 pb-1 text-xs font-medium uppercase tracking-wide text-ink-faint";
export const menuItem =
  "flex min-h-11 w-full items-center justify-between gap-3 rounded-xl px-3 py-2 text-left text-sm text-ink hover:bg-surface-sunken focus-visible:bg-surface-sunken focus-visible:-outline-offset-2 sm:min-h-9";
/** A row that removes or reports something: set apart by color, under a divider. */
export const menuItemDanger =
  "flex min-h-11 w-full items-center justify-between gap-3 rounded-xl px-3 py-2 text-left text-sm text-danger hover:bg-surface-sunken focus-visible:bg-surface-sunken focus-visible:-outline-offset-2 sm:min-h-9";
