"use client";

import { useActionState, useEffect, useState } from "react";
import { saveTasteAction, type TasteState } from "@/app/(app)/shelf/discover/actions";
import { Alert } from "@/components/ui/alert";
import { BookCover } from "@/components/ui/book-cover";
import { ButtonLink, buttonClasses } from "@/components/ui/button";
import { Card } from "@/components/ui/card";
import { Input } from "@/components/ui/field";
import { PendingButton } from "@/components/ui/pending-button";
import type { BookCandidate } from "@/domain/book-search";
import { GENRES } from "@/domain/genres";
import type { Taste } from "@/lib/discovery";
import { cn } from "@/lib/cn";

const MAX_LOVED = 12;
const LENGTH_CHOICES = [
  { value: "", label: "Any length" },
  { value: "300", label: "Up to 300 pages" },
  { value: "450", label: "Up to 450 pages" },
  { value: "600", label: "Up to 600 pages" },
];

function GenreChips({
  name,
  picked,
  onToggle,
  tone,
}: {
  name: string;
  picked: string[];
  onToggle: (slug: string) => void;
  tone: "like" | "avoid";
}) {
  return (
    <div className="flex flex-wrap gap-2">
      {GENRES.map((g) => {
        const on = picked.includes(g.slug);
        return (
          <label
            key={g.slug}
            className={cn(
              "tap-target-y cursor-pointer rounded-full px-3 py-1 text-sm font-medium transition-colors has-focus-visible:ring-2 has-focus-visible:ring-accent",
              on
                ? tone === "like"
                  ? "bg-primary text-primary-ink"
                  : "bg-danger text-bg"
                : "glass text-ink-muted hover:text-ink",
            )}
          >
            <input
              type="checkbox"
              name={name}
              value={g.slug}
              checked={on}
              onChange={() => onToggle(g.slug)}
              className="sr-only"
            />
            {g.label}
          </label>
        );
      })}
    </div>
  );
}

function LovedSearch({ onPick }: { onPick: (b: BookCandidate) => void }) {
  const [q, setQ] = useState("");
  const [results, setResults] = useState<BookCandidate[]>([]);
  useEffect(() => {
    if (q.trim().length < 2) return;
    const controller = new AbortController();
    const timer = setTimeout(async () => {
      try {
        const res = await fetch(`/api/v1/books/search?q=${encodeURIComponent(q)}`, { signal: controller.signal });
        if (res.ok) setResults(((await res.json()) as { results: BookCandidate[] }).results.slice(0, 6));
      } catch {
        // Typing again cancels the last search.
      }
    }, 300);
    return () => {
      clearTimeout(timer);
      controller.abort();
    };
  }, [q]);
  const shown = q.trim().length < 2 ? [] : results;
  return (
    <div className="flex flex-col gap-2">
      <Input
        type="search"
        value={q}
        onChange={(e) => setQ(e.target.value)}
        placeholder="Search for a book you loved"
        aria-label="Search for a book you loved"
      />
      {shown.length > 0 && (
        <ul className="flex flex-col gap-1">
          {shown.map((b, i) => (
            <li key={`${b.openLibraryId ?? b.title}-${i}`}>
              <button
                type="button"
                onClick={() => {
                  onPick(b);
                  setQ("");
                  setResults([]);
                }}
                className="flex w-full items-center gap-3 rounded-xl p-2 text-left hover:bg-surface-sunken"
              >
                <BookCover title={b.title} authors={b.authors} src={b.coverUrl} className="w-8" />
                <span className="min-w-0">
                  <span className="block truncate text-sm font-medium text-ink">{b.title}</span>
                  <span className="block truncate text-xs text-ink-muted">{b.authors.join(", ")}</span>
                </span>
              </button>
            </li>
          ))}
        </ul>
      )}
    </div>
  );
}

export function TasteForm({ initial }: { initial: Taste }) {
  const [state, action] = useActionState<TasteState, FormData>(saveTasteAction, {});
  const [genres, setGenres] = useState(initial.genres);
  const [avoid, setAvoid] = useState(initial.avoidGenres);
  const [loved, setLoved] = useState<BookCandidate[]>(initial.loved);
  const toggle =
    (list: string[], set: (v: string[]) => void, other: string[], setOther: (v: string[]) => void) =>
    (slug: string) => {
      if (list.includes(slug)) set(list.filter((g) => g !== slug));
      else if (list.length < 12) {
        set([...list, slug]);
        setOther(other.filter((g) => g !== slug));
      }
    };
  return (
    <form action={action} className="flex flex-col gap-6">
      {state.error && <Alert tone="danger">{state.error}</Alert>}
      <Card className="flex flex-col gap-3">
        <h2 className="font-display text-lg font-semibold text-ink">Genres you love</h2>
        <GenreChips name="genres" picked={genres} onToggle={toggle(genres, setGenres, avoid, setAvoid)} tone="like" />
      </Card>
      <Card className="flex flex-col gap-3">
        <h2 className="font-display text-lg font-semibold text-ink">Not for you</h2>
        <p className="text-sm text-ink-muted">We&apos;ll skip these genres everywhere in Discover.</p>
        <GenreChips
          name="avoidGenres"
          picked={avoid}
          onToggle={toggle(avoid, setAvoid, genres, setGenres)}
          tone="avoid"
        />
      </Card>
      <Card className="flex flex-col gap-3">
        <h2 className="font-display text-lg font-semibold text-ink">How long?</h2>
        <select
          name="maxPages"
          defaultValue={initial.maxPages ? String(initial.maxPages) : ""}
          aria-label="Longest book to suggest"
          className="h-10 w-56 rounded-xl border border-line bg-surface-sunken px-3 text-[15px] text-ink"
        >
          {LENGTH_CHOICES.map((c) => (
            <option key={c.value} value={c.value}>
              {c.label}
            </option>
          ))}
          {initial.maxPages && !LENGTH_CHOICES.some((c) => c.value === String(initial.maxPages)) && (
            <option value={String(initial.maxPages)}>Up to {initial.maxPages} pages</option>
          )}
        </select>
      </Card>
      <Card className="flex flex-col gap-3">
        <h2 className="font-display text-lg font-semibold text-ink">A few books you loved</h2>
        <p className="text-sm text-ink-muted">
          Used for &ldquo;Because you loved&rdquo;. They aren&apos;t added to your library, so they don&apos;t count
          toward stats or goals.
        </p>
        {loved.length > 0 && (
          <ul className="flex flex-wrap gap-2">
            {loved.map((b, i) => (
              <li
                key={`${b.title}-${i}`}
                className="glass flex items-center gap-2 rounded-full py-1 pr-1 pl-3 text-sm text-ink"
              >
                <span className="max-w-48 truncate">{b.title}</span>
                <button
                  type="button"
                  onClick={() => setLoved(loved.filter((_, j) => j !== i))}
                  className="rounded-full px-2 text-ink-muted hover:bg-surface-sunken hover:text-ink"
                  aria-label={`Remove ${b.title}`}
                >
                  ×
                </button>
              </li>
            ))}
          </ul>
        )}
        {loved.length < MAX_LOVED && (
          <LovedSearch
            onPick={(b) => {
              if (!loved.some((x) => x.title === b.title && x.authors[0] === b.authors[0])) setLoved([...loved, b]);
            }}
          />
        )}
        <input type="hidden" name="loved" value={JSON.stringify(loved)} />
      </Card>
      <div className="flex gap-3">
        <PendingButton type="submit" className={buttonClasses()}>
          Save
        </PendingButton>
        <ButtonLink href="/shelf/discover" variant="ghost">
          Cancel
        </ButtonLink>
      </div>
    </form>
  );
}
