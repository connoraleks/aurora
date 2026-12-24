/**
 * The four shortcuts on the app's icon: hold the icon of the installed website (Android,
 * Chrome, Edge) and they're there, as they are on the iPhone app's icon (QuickActions.swift).
 * Three of them are about the book you're reading now, so each opens /go/<id>, which finds
 * that book and sends you on (`shortcutTarget`).
 */
export const SHORTCUTS = [
  { id: "log", name: "Log progress" },
  { id: "continue", name: "Continue reading" },
  { id: "search", name: "Search" },
  { id: "timer", name: "Start timer" },
] as const;

export type ShortcutId = (typeof SHORTCUTS)[number]["id"];

export function isShortcut(value: string): value is ShortcutId {
  return SHORTCUTS.some((s) => s.id === value);
}

/**
 * Where a shortcut lands. `currentBookId` is the book you're reading now (Home's main book);
 * with nothing being read, the three about it open Home, whose "Add a book" is the next step.
 */
export function shortcutTarget(id: ShortcutId, currentBookId: string | null): string {
  if (id === "search") return "/search";
  if (!currentBookId) return "/home";
  const book = `/books/${currentBookId}`;
  switch (id) {
    case "log":
      return `${book}#log`;
    case "continue":
      return book;
    case "timer":
      // The book's page starts the timer as it opens (books/[bookId]/page.tsx).
      return `${book}?timer=start#log`;
  }
}
