"use client";

import Link from "next/link";
import type { ReactNode } from "react";
import { AuthorPhoto } from "@/components/author-photo";
import { candidateLine, CandidateRow, LibraryRow, useCandidates } from "@/components/candidate-list";
import { ResultLink, ResultList, ResultText, SeriesStack, resultOpens } from "@/components/result-row";
import { Avatar } from "@/components/ui/avatar";
import { BookCover } from "@/components/ui/book-cover";
import { Card } from "@/components/ui/card";
import { answeredFor, useCatalogSearch } from "@/components/use-catalog-search";
import { candidateKey } from "@/domain/book-search";
import { authorHref, authorKey, authorLine, mergeAuthors, type AuthorResult } from "@/domain/author-search";
import { comicSeriesLine } from "@/domain/comics";
import { bookKey, byHandHref, matchScore, withoutShown } from "@/domain/search";
import { mergeSeries, seriesHref, seriesLine, type SeriesMatch } from "@/domain/series-search";
import { authorOfTop, authorScore, foundScore, personScore, topResults, withAuthorOfTop, type TopGroup } from "@/domain/top-results";
import { counted } from "@/domain/words";
import type { PersonSummary } from "@/lib/data";
import { useNoResultsSignal } from "@/lib/usage-client";
import { FriendButton, standingNote, type FriendStanding } from "../friends/friend-button";
import { BelowBooks } from "./by-hand";

/** What matched without asking a catalog: it comes with the page. */
export interface TopMine {
  library: { bookId: string; title: string; authors: string[]; coverUrl: string | null; series: string | null; comic: boolean }[];
  series: SeriesMatch[];
  authors: AuthorResult[];
  /** How many of their books you have, by authorKey, for the authors of what matched. */
  authorCounts: Record<string, number>;
  clubs: { id: string; name: string; description: string | null; members: number }[];
  people: { person: PersonSummary; standing: FriendStanding }[];
  places: { id: string; title: string; href: string; words: string }[];
}

/** Three letters before the slower catalogs are asked: shorter words match half of them. */
const LETTERS = 3;

/**
 * Top Results: the best of every kind in one list, so nobody says first what they're looking
 * for (src/domain/top-results.ts has the order). Yours is there with the page; the catalogs' own
 * slot in as each answers. Every row does something where it stands: + adds a book, ⋯ or
 * holding it has the rest, Add asks a friend, and the others open.
 */
export function TopResults({ q, mine }: { q: string; mine: TopMine }) {
  const books = useCatalogSearch("books", q, { waitMs: 150, instant: true });
  const authors = useCatalogSearch("authors", q, { waitMs: 300, minLetters: LETTERS });
  const series = useCatalogSearch("series", q, { waitMs: 500, minLetters: LETTERS });
  const comics = useCatalogSearch("comics", q, { waitMs: 700, minLetters: LETTERS });
  const candidates = useCandidates();

  const booksAnswered = books.settled === q;
  // Until these words are answered, what's left of the last answer shows only where it still fits.
  const found = (books.found?.results ?? []).filter((b) => booksAnswered || matchScore(q, b.title, b.authors) > 0);
  // A book added here stays where it was: the page that comes back lists it as yours too, and so
  // does a catalog that answers after it.
  const kept = new Set(found.flatMap((b) => candidates.added.get(candidateKey(b))?.bookId ?? []));
  const library = mine.library.filter((b) => !kept.has(b.bookId));
  const fresh = withoutShown(
    found,
    library.map((b) => bookKey(b.title, b.authors[0])),
  );
  const allSeries = mergeSeries(mine.series, answeredFor(series, q)?.results ?? [], 8);
  const allAuthors = mergeAuthors(mine.authors, answeredFor(authors, q)?.results ?? [], 8);

  const libraryScore = (b: TopMine["library"][number]) => foundScore(q, b.title, [...b.authors, b.series]);
  const bookScore = (b: (typeof found)[number]) => foundScore(q, b.title, b.authors);
  const seriesScore = (s: SeriesMatch) => foundScore(q, s.name, [s.author]);
  const rankedAuthors = allAuthors.map((a) => ({ item: a, score: authorScore(q, a), own: a.libraryCount > 0 }));
  const theAuthor = authorOfTop(rankedAuthors, [
    ...library.map((b) => ({ score: libraryScore(b), author: b.authors[0] })),
    ...allSeries.map((s) => ({ score: seriesScore(s), author: s.author })),
    ...fresh.map((b) => ({ score: bookScore(b), author: b.authors[0] })),
  ]);
  const topAuthors = withAuthorOfTop(rankedAuthors, theAuthor, (name) => ({
    name,
    openLibraryKey: null,
    years: null,
    topWork: null,
    photoUrl: null,
    libraryCount: mine.authorCounts[authorKey(name)] ?? 0,
  }));

  const groups: TopGroup<ReactNode>[] = [
    {
      kind: "library",
      entries: library.map((b) => ({
        score: libraryScore(b),
        own: true,
        item: <LibraryRow key={`library ${b.bookId}`} {...b} line={says(b.comic ? "Comic" : "Book", b.authors.join(", "), "In your library")} />,
      })),
    },
    {
      kind: "series",
      entries: allSeries.map((s) => ({
        score: seriesScore(s),
        own: s.libraryCount > 0,
        item: <ResultLink key={`series ${s.key} ${s.author}`} href={seriesHref(s.name, s.author)} lead={<SeriesStack books={s.books} name={s.name} />} title={s.name} line={says("Series", seriesLine(s))} />,
      })),
    },
    {
      kind: "book",
      entries: fresh.map((b) => ({
        score: bookScore(b),
        item: <CandidateRow key={`book ${candidateKey(b)}`} book={b} line={candidateLine(b, "Book")} candidates={candidates} />,
      })),
    },
    {
      kind: "author",
      entries: topAuthors.map((a) => ({
        ...a,
        item: (
          <ResultLink
            key={`author ${a.item.openLibraryKey ?? a.item.name}`}
            href={authorHref(a.item.name, a.item.openLibraryKey)}
            lead={<AuthorPhoto name={a.item.name} src={a.item.photoUrl} />}
            title={a.item.name}
            line={says("Author", authorLine(a.item))}
          />
        ),
      })),
    },
    {
      kind: "comic",
      entries: (answeredFor(comics, q)?.series ?? []).map((s) => ({
        score: foundScore(q, s.name),
        item: (
          <ResultLink
            key={`comic ${s.metronSeriesId}`}
            href={`/search?${new URLSearchParams({ q, type: "comics", series: s.metronSeriesId })}`}
            lead={<BookCover title={s.name} className="w-12" />}
            title={s.name}
            line={says("Comic", comicSeriesLine(s))}
          />
        ),
      })),
    },
    {
      kind: "club",
      entries: mine.clubs.map((c) => ({
        score: foundScore(q, c.name, [c.description]),
        own: true,
        item: <ResultLink key={`club ${c.id}`} href={`/clubs/${c.id}`} lead={<Avatar name={c.name} />} title={c.name} line={says("Club", counted(c.members, "member"))} />,
      })),
    },
    {
      kind: "person",
      entries: mine.people.map(({ person, standing }) => ({
        score: personScore(q, person),
        own: standing.is === "friend",
        item: (
          <li key={`person ${person.id}`} className="flex items-center gap-3 py-3">
            <Link href={`/people/${person.username}`} className={resultOpens}>
              <ResultText lead={<Avatar name={person.display_name} src={person.avatar_url} />} title={person.display_name} line={says("Person", standingNote(standing) ?? `@${person.username}`)} />
            </Link>
            <span className="shrink-0">
              <FriendButton userId={person.id} standing={standing} />
            </span>
          </li>
        ),
      })),
    },
    {
      kind: "place",
      entries: mine.places.map((p) => ({
        score: foundScore(q, p.title, [p.words]),
        item: <ResultLink key={`place ${p.id}`} href={p.href} lead={<PageMark />} title={p.title} line="In Book Worms" />,
      })),
    },
  ];
  const rows = topResults(groups);

  const asked = [books, ...(q.length >= LETTERS ? [authors, series, comics] : [])];
  const loading = asked.some((s) => s.settled !== q);
  const booksFailed = booksAnswered && books.status === "error";
  useNoResultsSignal("book", booksAnswered && books.status === "done" && found.length === 0);

  if (rows.length === 0) {
    return (
      <p className="text-sm text-ink-muted" aria-live="polite">
        {loading ? (
          "Searching…"
        ) : booksFailed ? (
          "Book search isn't responding. Try again in a moment."
        ) : (
          <>
            Nothing matches <span className="font-medium text-ink">“{q}”</span>. Try fewer words, or{" "}
            <Link href={byHandHref(q)} className="underline underline-offset-2 hover:text-ink">
              add a book by hand
            </Link>
            .
          </>
        )}
      </p>
    );
  }
  return (
    // The pill above says what the list is; its name is here for who can't see that.
    <Card className="flex flex-col gap-4 p-card">
      <h2 className="sr-only">Top Results</h2>
      <ResultList>{rows}</ResultList>
      {booksFailed && <p className="text-sm text-ink-muted">Book search isn&apos;t responding. Try again in a moment.</p>}
      {booksAnswered && <BelowBooks q={q} google={fresh.some((b) => b.googleBooksId)} />}
    </Card>
  );
}

const says = (...parts: string[]) => parts.filter(Boolean).join(" · ");

/** A page of the app: a sheet with lines on it. */
function PageMark() {
  return (
    <span aria-hidden className="grid size-10 place-items-center rounded-full bg-surface-sunken text-accent">
      <svg viewBox="0 0 24 24" className="size-5" fill="none" stroke="currentColor" strokeWidth="1.8" strokeLinecap="round" strokeLinejoin="round">
        <path d="M7 3.5h7l4 4V19a1.5 1.5 0 0 1-1.5 1.5h-9A1.5 1.5 0 0 1 6 19V5a1.5 1.5 0 0 1 1-1.5zM9.5 12h5M9.5 15.5h5" />
      </svg>
    </span>
  );
}
