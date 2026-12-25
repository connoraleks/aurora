"use client";

import { useEffect, useMemo, useRef, useState } from "react";
import { favoriteBookAction } from "@/app/(app)/books/actions";
import { Alert } from "@/components/ui/alert";
import { BookCover } from "@/components/ui/book-cover";
import { Button } from "@/components/ui/button";
import { Input } from "@/components/ui/field";
import type { BookCandidate } from "@/domain/book-search";
import { TOP_BOOKS_MAX, type SpaceBook } from "@/domain/profile-space";
import { MAX_GENRES, SUGGESTED_GENRES, parseGenres } from "@/domain/settings";
import { cn } from "@/lib/cn";

export const chip = "rounded-full border px-3 py-1 text-sm transition-colors";
export const chipOn = "border-transparent bg-primary text-primary-ink";
export const chipOff = "border-line text-ink-muted hover:text-ink";

/** Your favorite genres: suggested ones to tap, plus your own. Settings, Customize your page and Make it yours share it. */
export function GenreChips({ genres, onChange }: { genres: string[]; onChange: (next: string[]) => void }) {
  const [draft, setDraft] = useState("");
  const has = (g: string) => genres.some((x) => x.toLowerCase() === g.toLowerCase());
  const toggle = (g: string) => onChange(has(g) ? genres.filter((x) => x.toLowerCase() !== g.toLowerCase()) : parseGenres([...genres, g]));
  const extra = genres.filter((g) => !SUGGESTED_GENRES.some((s) => s.toLowerCase() === g.toLowerCase()));
  const addDraft = () => {
    if (draft.trim()) onChange(parseGenres([...genres, draft]));
    setDraft("");
  };
  return (
    <fieldset className="flex flex-col gap-2">
      <legend className="pb-2 text-sm font-medium text-ink">
        Favorite genres <span className="font-normal text-ink-faint tabular-nums">{genres.length}/{MAX_GENRES}</span>
      </legend>
      <div className="flex flex-wrap gap-2">
        {[...SUGGESTED_GENRES, ...extra].map((g) => (
          <button key={g} type="button" aria-pressed={has(g)} onClick={() => toggle(g)} className={cn(chip, has(g) ? chipOn : chipOff)}>
            {g}
          </button>
        ))}
      </div>
      <div className="flex gap-2">
        <Input
          value={draft}
          maxLength={32}
          onChange={(e) => setDraft(e.target.value)}
          onKeyDown={(e) => {
            if (e.key === "Enter") {
              e.preventDefault();
              addDraft();
            }
          }}
          placeholder="Add your own (cozy fantasy, manga…)"
          aria-label="Add a genre"
        />
        <Button type="button" variant="secondary" onClick={addDraft}>
          Add
        </Button>
      </div>
    </fieldset>
  );
}

const sameBook = (a: { title: string; authors: string[] }, b: { title: string; authors: string[] }) =>
  a.title.toLowerCase() === b.title.toLowerCase() && (a.authors[0] ?? "").toLowerCase() === (b.authors[0] ?? "").toLowerCase();

const LIBRARY_SHOWN = 6;
const CATALOG_SHOWN = 8;

/**
 * Finds a favorite for your Top 8: your Library first, then any other book. One that isn't in your
 * Library doesn't go there, so it never counts toward your stats or goals.
 */
export function FavoriteBookPicker({ library, picked, onPick }: { library: SpaceBook[]; picked: SpaceBook[]; onPick: (book: SpaceBook) => void }) {
  const [query, setQuery] = useState("");
  const [found, setFound] = useState<{ q: string; books: BookCandidate[]; failed: boolean }>({ q: "", books: [], failed: false });
  const [adding, setAdding] = useState<BookCandidate | null>(null);
  const [error, setError] = useState<string | null>(null);
  const input = useRef<HTMLInputElement>(null);
  const q = query.trim();

  useEffect(() => {
    if (q.length < 2) return;
    const controller = new AbortController();
    const timer = setTimeout(async () => {
      try {
        const res = await fetch(`/api/v1/books/search?q=${encodeURIComponent(q)}`, { signal: controller.signal });
        if (!res.ok) throw new Error(String(res.status));
        setFound({ q, books: ((await res.json()) as { results: BookCandidate[] }).results, failed: false });
      } catch (e) {
        // Typing on cancels the last search; that isn't a failure.
        if ((e as Error).name !== "AbortError") setFound({ q, books: [], failed: true });
      }
    }, 250);
    return () => {
      clearTimeout(timer);
      controller.abort();
    };
  }, [q]);

  const mine = useMemo(() => {
    const needle = q.toLowerCase();
    return library
      .filter((b) => !picked.some((p) => p.id === b.id))
      .filter((b) => !needle || b.title.toLowerCase().includes(needle) || b.authors.some((a) => a.toLowerCase().includes(needle)))
      .slice(0, LIBRARY_SHOWN);
  }, [library, picked, q]);
  const searching = q.length >= 2 && found.q !== q;
  const others =
    q.length < 2 ? [] : found.books.filter((c) => !mine.some((b) => sameBook(b, c)) && !picked.some((b) => sameBook(b, c))).slice(0, CATALOG_SHOWN);

  const done = (book: SpaceBook) => {
    setQuery("");
    setError(null);
    onPick(book);
    input.current?.focus({ preventScroll: true });
  };
  const add = async (candidate: BookCandidate) => {
    if (adding) return;
    setAdding(candidate);
    setError(null);
    const result = await favoriteBookAction(candidate).catch(() => ({ error: "Couldn't add that book. Check your connection and try again." }));
    setAdding(null);
    if ("book" in result) done(result.book);
    else setError(result.error);
  };

  return (
    <div className="flex flex-col gap-2">
      <Input ref={input} type="search" value={query} onChange={(e) => setQuery(e.target.value)} placeholder="Search for a book you love" aria-label="Search for a book you love" />
      {error && <Alert tone="danger">{error}</Alert>}
      {!q && mine.length > 0 && <p className="pt-2 text-sm font-medium text-ink">From your Library</p>}
      <ul className="flex flex-col gap-1">
        {mine.map((b) => (
          <BookRow key={b.id} title={b.title} authors={b.authors} cover={b.cover_url} onClick={() => done(b)} />
        ))}
        {others.map((c, i) => (
          <BookRow key={`${c.openLibraryId ?? c.googleBooksId ?? c.title}-${i}`} title={c.title} authors={c.authors} cover={c.coverUrl} busy={adding === c} onClick={() => void add(c)} />
        ))}
      </ul>
      <p role="status" className="text-sm text-ink-muted empty:hidden">
        {q.length < 2
          ? ""
          : searching && others.length === 0
            ? "Searching…"
            : found.failed && !searching
              ? "Search isn’t responding. Try again in a moment."
              : !searching && mine.length + others.length === 0
                ? "No matches. Try fewer words."
                : ""}
      </p>
      {others.some((c) => c.googleBooksId) && (
        <p className="text-xs text-ink-faint">
          Some results powered by{" "}
          <a href="https://books.google.com" target="_blank" rel="noreferrer" className="underline underline-offset-2 hover:text-ink-muted">
            Google
          </a>
          .
        </p>
      )}
    </div>
  );
}

function BookRow({ title, authors, cover, busy = false, onClick }: { title: string; authors: string[]; cover: string | null; busy?: boolean; onClick: () => void }) {
  return (
    <li>
      <button type="button" onClick={onClick} disabled={busy} className="flex min-h-11 w-full items-center gap-3 rounded-xl px-2 py-1.5 text-left hover:bg-surface-sunken">
        <BookCover title={title} authors={authors} src={cover} className="w-8" />
        <span className="min-w-0 flex-1">
          <span className="block truncate text-sm font-medium text-ink">{title}</span>
          {authors.length > 0 && <span className="block truncate text-xs text-ink-muted">{authors.join(", ")}</span>}
        </span>
        <span className="text-sm font-medium text-ink">{busy ? "Adding…" : "Add"}</span>
      </button>
    </li>
  );
}

/** Your favorites as covers, with the places still free. A tap on a cover takes it off again. */
export function FavoriteCovers({ books, onRemove }: { books: SpaceBook[]; onRemove: (book: SpaceBook) => void }) {
  return (
    <ul className="grid grid-cols-4 gap-3 sm:grid-cols-8" aria-label="Your favorite books">
      {books.map((b) => (
        <li key={b.id} className="animate-settle-in">
          <button type="button" onClick={() => onRemove(b)} aria-label={`Remove ${b.title}`} className="relative block w-full rounded-lg">
            <BookCover title={b.title} authors={b.authors} src={b.cover_url} className="w-full" />
            <span aria-hidden className="absolute -top-1.5 -right-1.5 flex size-6 items-center justify-center rounded-full border border-line bg-surface-raised text-ink shadow-md">
              <svg viewBox="0 0 20 20" className="size-3" fill="none" stroke="currentColor" strokeWidth="2.4" strokeLinecap="round">
                <path d="M5 5l10 10M15 5 5 15" />
              </svg>
            </span>
          </button>
        </li>
      ))}
      {Array.from({ length: Math.max(0, TOP_BOOKS_MAX - books.length) }, (_, i) => (
        <li key={`free-${i}`} aria-hidden className="aspect-[2/3] w-full rounded-lg border border-dashed border-line-strong" />
      ))}
    </ul>
  );
}
