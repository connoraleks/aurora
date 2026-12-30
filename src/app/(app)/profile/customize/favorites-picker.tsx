"use client";

import { useMemo, useRef, useState } from "react";
import { favoriteBookAction } from "@/app/(app)/books/actions";
import { BookBox, catalogPick, GoogleBooksCredit, PickList, PickRow, SearchSays, useBookSearch } from "@/components/find-book";
import { Alert } from "@/components/ui/alert";
import { BookCover } from "@/components/ui/book-cover";
import { Button } from "@/components/ui/button";
import { Input } from "@/components/ui/field";
import { Cross } from "@/components/ui/menu-icons";
import { candidateKey, type BookCandidate } from "@/domain/book-search";
import { TOP_BOOKS_MAX, type SpaceBook } from "@/domain/profile-space";
import { bookKey } from "@/domain/search";
import { MAX_GENRES, SUGGESTED_GENRES, parseGenres } from "@/domain/settings";
import { cn } from "@/lib/cn";
import { libraryPick, pickFrom } from "./editor-parts";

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

const LIBRARY_SHOWN = 6;
const CATALOG_SHOWN = 8;
const keyOf = (b: { title: string; authors: string[] }) => bookKey(b.title, b.authors[0]);

/**
 * Finds a favorite for your Top 8: your Library first, then any other book. One that isn't in your
 * Library doesn't go there, so it never counts toward your stats or goals.
 */
export function FavoriteBookPicker({ library, picked, onPick }: { library: SpaceBook[]; picked: SpaceBook[]; onPick: (book: SpaceBook) => void }) {
  const [query, setQuery] = useState("");
  const [adding, setAdding] = useState<BookCandidate | null>(null);
  const [error, setError] = useState<string | null>(null);
  const input = useRef<HTMLInputElement>(null);
  const search = useBookSearch(query);

  const mine = useMemo(() => pickFrom(query, library.filter((b) => !picked.some((p) => p.id === b.id)), LIBRARY_SHOWN), [library, picked, query]);
  const listed = new Set([...mine, ...picked].map(keyOf));
  const others = search.books.filter((c) => !listed.has(keyOf(c))).slice(0, CATALOG_SHOWN);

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
      <BookBox ref={input} value={query} onChange={(e) => setQuery(e.target.value)} placeholder="Search for a book you love" aria-label="Search for a book you love" />
      {error && <Alert tone="danger">{error}</Alert>}
      {mine.length > 0 && (
        <PickList title="In your library">
          {mine.map((b) => (
            <PickRow key={b.id} book={libraryPick(b)} onPick={() => done(b)} />
          ))}
        </PickList>
      )}
      {others.length > 0 && (
        <PickList title={mine.length > 0 ? "More books" : undefined}>
          {others.map((c) => (
            <PickRow key={candidateKey(c)} {...catalogPick(c)} busy={adding === c} onPick={() => void add(c)} />
          ))}
        </PickList>
      )}
      <SearchSays search={search} found={others.length} listed={mine.length + others.length} />
      <GoogleBooksCredit books={others} />
    </div>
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
              <Cross className="size-3" />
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
