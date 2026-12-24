/**
 * A tapped cover grows into its book's page. On the website the cover you clicked glides to
 * the cover at the top of the book page (components/cover-morph.tsx, with the browser's view
 * transitions); the iPhone zooms the page out of the cover (CoverZoom.swift).
 *
 * Only the cover that was clicked carries the shared name, and only from the click on: two
 * elements with one name on a page make the browser drop the whole animation, and the same
 * book is often on a page twice (a shelf and "Up next", two genres of a bookcase).
 */

/** The name the clicked cover and the book page's cover share. */
export function coverMorphName(bookId: string): string {
  return `book-cover-${bookId}`;
}

/**
 * The book whose page `href` opens from `current` (both absolute), or null when the link goes
 * anywhere else: another site, a page under the book (cover art, details, share) or a spot on
 * a page.
 */
export function bookPageId(href: string, current: string): string | null {
  let to: URL;
  let from: URL;
  try {
    to = new URL(href, current);
    from = new URL(current);
  } catch {
    return null;
  }
  if (to.origin !== from.origin) return null;
  const match = /^\/books\/([0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12})\/?$/i.exec(to.pathname);
  return match ? match[1].toLowerCase() : null;
}

/** Where one cover of the book sits, seen from the link that was clicked. */
export type CoverSpot = {
  /** Inside the link itself (a cover that is the link, or part of a row that is). */
  inLink: boolean;
  /** Beside the link, in the same card (a card whose link lies over it). */
  besideLink: boolean;
  /** At least partly on screen. */
  onScreen: boolean;
};

/**
 * Which of the book's covers on the page grows into the book page: the one in the link, else
 * the one in the link's card, else the book's only cover on screen. None when it would be a
 * guess, or when the cover is scrolled out of sight: the page then just opens.
 */
export function pickCover(spots: CoverSpot[]): number | null {
  const seen = spots.map((spot, index) => ({ spot, index })).filter(({ spot }) => spot.onScreen);
  const inLink = seen.find(({ spot }) => spot.inLink);
  if (inLink) return inLink.index;
  const beside = seen.filter(({ spot }) => spot.besideLink);
  if (beside.length === 1) return beside[0].index;
  return seen.length === 1 ? seen[0].index : null;
}
