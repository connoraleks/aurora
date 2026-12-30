"use client";

import Link from "next/link";
import type { ReactNode } from "react";
import { BookCover } from "@/components/ui/book-cover";
import { Forward } from "@/components/ui/menu-icons";
import { SERIES_COVERS, type SeriesResult } from "@/domain/series-search";
import { cn } from "@/lib/cn";

/**
 * The rows of Search and of a series' page: a picture in a column of its own, so every row's
 * text starts on one line whatever the picture is, then a title over what it is, then what you
 * can do with it. The iPhone app has the same (Search/SearchRows.swift).
 */

/** The list the rows stand in: one hairline between them, none at its ends. */
export function ResultList({ children, ...props }: { children: ReactNode; "aria-label"?: string }) {
  return (
    <ul className="-my-3 flex flex-col divide-y divide-line" {...props}>
      {children}
    </ul>
  );
}

/** The inside of a row: its picture, title and line. `note` is a word about you: "Added to Want to read". `small` is for a list to pick from, where more rows should fit. */
export function ResultText({ lead, title, line, note, small = false }: { lead: ReactNode; title: string; line?: string; note?: string | null; small?: boolean }) {
  return (
    <>
      <span className={cn("flex shrink-0 justify-center", small ? "w-10" : "w-12")}>{lead}</span>
      <span className="flex min-w-0 flex-col gap-0.5">
        <span className="line-clamp-2 leading-snug font-medium">{title}</span>
        {line && <span className="line-clamp-2 text-sm leading-snug text-ink-muted">{line}</span>}
        {note && (
          <span role="status" className="truncate text-xs font-medium text-ink">
            {note}
          </span>
        )}
      </span>
    </>
  );
}

/** How the part of a row that opens it looks, link or button. */
export const resultOpens = "flex min-w-0 flex-1 items-center gap-3 text-left hover:text-accent";

/** A row that leads somewhere (a series, a comic, an author, a club, a page of the app), with a chevron. */
export function ResultLink({ href, ...text }: { href: string; lead: ReactNode; title: string; line?: string }) {
  return (
    <li>
      <Link href={href} className={cn(resultOpens, "min-h-14 py-3")}>
        <ResultText {...text} />
        <span className="ml-auto grid w-8 shrink-0 place-items-center">
          <Forward className="size-5" />
        </span>
      </Link>
    </li>
  );
}

/** A series as its first books one behind the other, the first in front. As wide as a book's cover in the same list. */
export function SeriesStack({ books, name, large = false }: { books: SeriesResult["books"]; name: string; large?: boolean }) {
  const covers = books.length ? books.slice(0, SERIES_COVERS) : [{ title: name, authors: [], coverUrl: null }];
  return (
    <span aria-hidden className={cn("flex shrink-0", large ? "w-24" : "w-12")}>
      {covers.map((b, i) => (
        <span
          key={`${i}-${b.title}`}
          className={cn("relative shrink-0", i > 0 && (large ? "-ml-12" : "-ml-6"), i === 1 && "scale-95", i === 2 && "scale-90")}
          style={{ zIndex: covers.length - i }}
        >
          <BookCover title={b.title} authors={b.authors} src={b.coverUrl} className={large ? "w-16" : "w-8"} />
        </span>
      ))}
    </span>
  );
}

/** The round + that puts a book on Want to read. It looks 32px and takes a 44px tap. */
export function AddDot({ title, disabled, onClick }: { title: string; disabled?: boolean; onClick: () => void }) {
  return (
    <button
      type="button"
      disabled={disabled}
      onClick={onClick}
      aria-label={`Want to read ${title}`}
      title="Want to read"
      className="tap-target glass grid size-8 shrink-0 place-items-center rounded-full text-ink hover:border-line-strong hover:bg-surface-sunken disabled:opacity-(--faded)"
    >
      <svg aria-hidden viewBox="0 0 24 24" className="size-4" fill="none" stroke="currentColor" strokeWidth="2.2" strokeLinecap="round">
        <path d="M12 5v14M5 12h14" />
      </svg>
    </button>
  );
}
