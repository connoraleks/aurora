import Link from "next/link";
import type { ReactNode } from "react";
import { Avatar } from "@/components/ui/avatar";
import { BookCover } from "@/components/ui/book-cover";

export interface HeroBook {
  id: string;
  title: string;
  authors: string[];
  cover_url: string | null;
}

export interface HeroPerson {
  id: string;
  username: string;
  display_name: string;
  avatar_url: string | null;
}

/** Up to three covers fanned out, the front one where a book's page has its cover. */
function CoverFan({ books }: { books: HeroBook[] }) {
  const [front, ...back] = books.slice(0, 3);
  return (
    <div className="relative shrink-0 pr-7 sm:pr-8" aria-hidden>
      {/* Each back cover sits in its own positioned box: a cover without art is itself position: relative. */}
      {back
        .map((b, i) => (
          <div
            key={b.id}
            className={i === 0 ? "absolute top-1.5 left-3.5 rotate-[5deg] opacity-90 sm:left-4" : "absolute top-3 left-7 rotate-[10deg] opacity-75 sm:left-8"}
          >
            <BookCover title={b.title} authors={b.authors} src={b.cover_url} className="w-[5.25rem] sm:w-24" />
          </div>
        ))
        .reverse()}
      <BookCover title={front.title} authors={front.authors} src={front.cover_url} priority className="relative w-[5.25rem] -rotate-2 sm:w-24" />
    </div>
  );
}

/**
 * The top of a Social page, in the shape of a book page's header: covers on the left (what
 * friends or your clubs are reading), a serif title, a line of numbers, a sentence, and the
 * people. Same as SocialHero in the iPhone app.
 */
export function SocialHero({
  title,
  meta,
  description,
  books,
  people = [],
  children,
}: {
  title: string;
  meta?: string | null;
  description?: ReactNode;
  books: HeroBook[];
  people?: HeroPerson[];
  children?: ReactNode;
}) {
  return (
    <header className="flex items-center gap-4 sm:gap-5">
      {books.length > 0 && <CoverFan books={books} />}
      <div className="flex min-w-0 flex-1 flex-col gap-1.5">
        <h1 className="font-display text-3xl leading-tight font-semibold tracking-tight [text-wrap:balance] text-ink">{title}</h1>
        {meta && <p className="text-sm text-ink-faint">{meta}</p>}
        {description && <p className="text-[15px] text-ink-muted">{description}</p>}
        {people.length > 0 && (
          <ul className="flex -space-x-1.5 pt-1" aria-label="Your friends">
            {people.slice(0, 6).map((p) => (
              <li key={p.id}>
                <Link href={`/people/${p.username}`} className="block rounded-full hover:z-10 focus-visible:z-10">
                  <Avatar name={p.display_name} src={p.avatar_url} size="sm" className="size-8 ring-2 ring-bg" />
                </Link>
              </li>
            ))}
            {people.length > 6 && (
              <li className="grid size-8 place-items-center rounded-full bg-bg bg-linear-to-b from-surface-sunken to-surface-sunken text-xs font-semibold text-ink-muted ring-2 ring-bg">
                +{people.length - 6}
              </li>
            )}
          </ul>
        )}
        {children}
      </div>
    </header>
  );
}

/** Distinct books, in order, for the hero and the backdrop. */
export function distinctBooks(books: (HeroBook | null | undefined)[], limit = 6): HeroBook[] {
  const seen = new Set<string>();
  const out: HeroBook[] = [];
  for (const b of books) {
    if (!b || seen.has(b.id)) continue;
    seen.add(b.id);
    out.push(b);
    if (out.length === limit) break;
  }
  return out;
}
