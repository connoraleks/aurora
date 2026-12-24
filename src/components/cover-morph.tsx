"use client";

import { ViewTransition, useEffect, useRef, useState, type ReactNode } from "react";
import { flushSync } from "react-dom";
import { useParams } from "next/navigation";
import { BookCover, type BookCoverProps } from "@/components/ui/book-cover";
import { bookPageId, coverMorphName, pickCover } from "@/domain/cover-morph";
import { opensElsewhere } from "@/lib/scroll-to-top";

/**
 * A tapped cover grows into its book's page (src/domain/cover-morph.ts has the rules).
 *
 * - `MorphCover` is a `BookCover` that can do it: use it wherever a cover stands for a book
 *   and a link nearby opens that book's page.
 * - `BookPageCover` wraps the cover at the top of the book page, where it lands.
 * - `BookPageLoadingHeader` is the top of the book page while it loads: the same cover (and
 *   the title, when the tapped cover told us), so the cover has somewhere to land at once.
 *
 * Browser Back and Forward don't animate (React skips them to keep scroll positions), and a
 * browser without view transitions just opens the page.
 */

type Art = Pick<BookCoverProps, "title" | "authors">;

type Mounted = {
  /** The book and what its cover says, as last drawn. */
  book: () => Art & { bookId: string };
  element: () => HTMLElement | null;
  setNamed: (on: boolean) => void;
};

/** Every `MorphCover` on the page. */
const mounted = new Set<Mounted>();
/** The one that carries the shared name now: never more than one (see the domain file). */
let named: Mounted | null = null;
/** The cover that was last tapped, for the loading page and the book page to start from. */
let tapped: (Art & { bookId: string; shown: string | null }) | null = null;
let listening = false;

function onScreen(el: HTMLElement): boolean {
  const box = el.getBoundingClientRect();
  return box.width > 0 && box.bottom > 0 && box.right > 0 && box.top < window.innerHeight && box.left < window.innerWidth;
}

/** Before the link is followed: give the tapped cover the name the book page's cover has. */
function onClick(event: MouseEvent) {
  if (opensElsewhere(event)) return;
  const link = event.target instanceof Element ? event.target.closest("a[href]") : null;
  if (!(link instanceof HTMLAnchorElement) || (link.target && link.target !== "_self")) return;
  const bookId = bookPageId(link.href, window.location.href);
  if (!bookId) return;

  const covers = [...mounted].filter((cover) => cover.book().bookId === bookId && cover.element());
  const card = link.parentElement;
  const index = pickCover(
    covers.map((cover) => {
      const el = cover.element()!;
      return { inLink: link.contains(el), besideLink: !!card?.contains(el), onScreen: onScreen(el) };
    }),
  );
  const pick = index == null ? null : covers[index];

  const before = named;
  named = pick;
  const el = pick?.element();
  tapped = pick ? { ...pick.book(), shown: el instanceof HTMLImageElement ? el.currentSrc || el.src : null } : null;
  if (before === pick) return;
  // At once, not on React's next turn: the name has to be on the page before the link's
  // navigation is drawn.
  flushSync(() => {
    before?.setNamed(false);
    pick?.setNamed(true);
  });
}

/** What the tapped cover showed, when it was this book's. */
function tappedFor(bookId: string | undefined) {
  return tapped && bookId && tapped.bookId === bookId.toLowerCase() ? tapped : null;
}

/** A book's cover that grows into the book's page when a link to that page is followed. */
export function MorphCover({ bookId, ...cover }: BookCoverProps & { bookId: string }) {
  const [isNamed, setNamed] = useState(false);
  const frame = useRef<HTMLElement>(null);
  const { title, authors } = cover;
  const book = useRef({ bookId: bookId.toLowerCase(), title, authors });
  useEffect(() => {
    book.current = { bookId: bookId.toLowerCase(), title, authors };
  }, [bookId, title, authors]);

  // Once for the cover's whole time on the page: it keeps its name, if it has one, through redraws.
  useEffect(() => {
    const me: Mounted = { book: () => book.current, element: () => frame.current, setNamed };
    mounted.add(me);
    if (!listening) {
      // In the capture phase, so it runs before the link starts the navigation.
      document.addEventListener("click", onClick, true);
      listening = true;
    }
    return () => {
      mounted.delete(me);
      if (named === me) named = null;
    };
  }, []);

  return (
    <ViewTransition name={isNamed ? coverMorphName(bookId.toLowerCase()) : undefined} share="cover-morph" default="none">
      <BookCover {...cover} frameRef={frame} />
    </ViewTransition>
  );
}

/**
 * The cover at the top of the book page, where a tapped cover lands. Until the page's own art
 * has loaded, the tapped cover's picture shows behind it, so the cover never goes blank on
 * the way.
 */
export function BookPageCover({ bookId, children }: { bookId: string; children: ReactNode }) {
  const shown = tappedFor(bookId)?.shown;
  return (
    <ViewTransition name={coverMorphName(bookId.toLowerCase())} share="cover-morph" default="none">
      <span
        className="block shrink-0 rounded-[6px] bg-cover bg-center"
        style={shown ? { backgroundImage: `url(${JSON.stringify(shown)})` } : undefined}
      >
        {children}
      </span>
    </ViewTransition>
  );
}

/** The top of the book page while it loads, laid out as the page lays it out. */
export function BookPageLoadingHeader() {
  const { bookId } = useParams<{ bookId: string }>();
  const art = tappedFor(bookId);
  const name = bookId ? coverMorphName(bookId.toLowerCase()) : undefined;
  return (
    <header className="flex items-start gap-4">
      <ViewTransition name={name} share="cover-morph" default="none">
        {art ? (
          <BookCover title={art.title} authors={art.authors} src={art.shown} className="w-28 sm:w-32" priority />
        ) : (
          <div className="aspect-[2/3] w-28 shrink-0 animate-pulse rounded-[6px] bg-surface-sunken motion-reduce:animate-none sm:w-32" />
        )}
      </ViewTransition>
      {art ? (
        <div className="flex min-w-0 flex-1 flex-col gap-1.5">
          <div className="h-7" />
          <p className="font-display text-2xl leading-tight font-semibold tracking-tight [text-wrap:balance] sm:text-3xl">{art.title}</p>
          {art.authors && art.authors.length > 0 && <p className="text-[15px] text-ink-muted">{art.authors.join(", ")}</p>}
        </div>
      ) : (
        <div className="flex min-w-0 flex-1 animate-pulse flex-col gap-2.5 pt-1 motion-reduce:animate-none">
          <div className="h-5 w-24 rounded-full bg-surface-sunken" />
          <div className="h-8 w-4/5 rounded-xl bg-surface-sunken" />
          <div className="h-4 w-2/5 rounded-full bg-surface-sunken" />
        </div>
      )}
    </header>
  );
}
