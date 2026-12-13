import type { Metadata } from "next";
import { Suspense } from "react";
import { LibraryTabs } from "@/components/library-tabs";
import { SuggestionRowView } from "@/components/suggestion-card";
import { ButtonLink } from "@/components/ui/button";
import { EmptyState } from "@/components/ui/empty-state";
import { PageHeader } from "@/components/ui/page-header";
import Link from "next/link";
import { LENGTHS, type DiscoverFilters, type LengthFilter } from "@/domain/discovery";
import { genre, GENRES } from "@/domain/genres";
import { cn } from "@/lib/cn";
import { loadDiscover, loadOpenRounds, loadTaste } from "@/lib/discovery";
import { createClient, getViewer } from "@/lib/supabase/server";

export const metadata: Metadata = { title: "Discover" };

// "Picked for you" is made after the response, which needs a little longer.
export const maxDuration = 120;

/** Genres most readers reach for, after the reader's own favourites. */
const POPULAR = [
  "fantasy",
  "science-fiction",
  "mystery",
  "thriller",
  "romance",
  "literary-fiction",
  "historical-fiction",
  "horror",
  "memoir",
  "history",
  "science",
  "young-adult",
];

function chipClass(active: boolean) {
  return cn(
    "shrink-0 rounded-full px-3 py-1 text-sm font-medium whitespace-nowrap transition-colors",
    active ? "bg-primary text-primary-ink" : "glass text-ink-muted hover:text-ink",
  );
}

function href(f: DiscoverFilters) {
  const q = new URLSearchParams();
  if (f.genre) q.set("genre", f.genre);
  if (f.length) q.set("length", f.length);
  const s = q.toString();
  return s ? `/shelf/discover?${s}` : "/shelf/discover";
}

async function Filters({ filters }: { filters: DiscoverFilters }) {
  const [viewer, supabase] = await Promise.all([getViewer(), createClient()]);
  const taste = viewer ? await loadTaste(supabase, viewer.id) : null;
  const slugs = [...new Set([...(taste?.genres ?? []), ...POPULAR])].filter((g) => !taste?.avoidGenres.includes(g));
  if (filters.genre && !slugs.includes(filters.genre)) slugs.unshift(filters.genre);
  return (
    <div className="mb-8 flex flex-col gap-2">
      <nav aria-label="Genre" className="-mx-4 flex gap-2 overflow-x-auto px-4 pb-1 [scrollbar-width:none]">
        <Link
          href={href({ ...filters, genre: null })}
          className={chipClass(!filters.genre)}
          aria-current={!filters.genre ? "true" : undefined}
        >
          All genres
        </Link>
        {slugs.map((g) => (
          <Link
            key={g}
            href={href({ ...filters, genre: filters.genre === g ? null : g })}
            className={chipClass(filters.genre === g)}
            aria-current={filters.genre === g ? "true" : undefined}
          >
            {genre(g)?.label ?? g}
          </Link>
        ))}
      </nav>
      <nav aria-label="Length" className="-mx-4 flex gap-2 overflow-x-auto px-4 pb-1 [scrollbar-width:none]">
        <Link
          href={href({ ...filters, length: null })}
          className={chipClass(!filters.length)}
          aria-current={!filters.length ? "true" : undefined}
        >
          Any length
        </Link>
        {(Object.keys(LENGTHS) as LengthFilter[]).map((l) => (
          <Link
            key={l}
            href={href({ ...filters, length: filters.length === l ? null : l })}
            className={chipClass(filters.length === l)}
            title={LENGTHS[l].note}
            aria-current={filters.length === l ? "true" : undefined}
          >
            {LENGTHS[l].label}
          </Link>
        ))}
      </nav>
    </div>
  );
}

async function Rows({ filters }: { filters: DiscoverFilters }) {
  const [viewer, supabase] = await Promise.all([getViewer(), createClient()]);
  if (!viewer) return null;
  const [rows, rounds] = await Promise.all([loadDiscover(supabase, viewer.id, { filters }), loadOpenRounds(supabase)]);
  if (rows.length === 0 && (filters.genre || filters.length)) {
    return (
      <EmptyState title="Nothing matches yet" action={<ButtonLink href="/shelf/discover">Clear filters</ButtonLink>}>
        Try another genre or length.
      </EmptyState>
    );
  }
  if (rows.length === 0) {
    return (
      <EmptyState title="No suggestions yet" action={<ButtonLink href="/books/add">Find a book</ButtonLink>}>
        Rate a few books you&apos;ve loved, or add friends, and suggestions will start showing up here.
      </EmptyState>
    );
  }
  return (
    <div className="flex flex-col gap-10">
      {rows.map((row) => (
        <SuggestionRowView key={`${row.id}-${row.title}`} row={row} rounds={rounds} />
      ))}
      <p className="text-xs text-ink-faint">
        Ratings and trending books come from{" "}
        <a href="https://openlibrary.org" className="underline hover:text-ink" target="_blank" rel="noreferrer">
          Open Library
        </a>
        . Friends&apos; picks only include people whose library you can already see.
      </p>
    </div>
  );
}

function RowsLoading() {
  return (
    <div className="flex flex-col gap-10" aria-busy="true" aria-label="Loading suggestions">
      {[0, 1].map((i) => (
        <div key={i} className="flex flex-col gap-3">
          <div className="h-6 w-56 animate-pulse rounded bg-surface-sunken" />
          <div className="flex gap-4 overflow-hidden">
            {[0, 1, 2, 3, 4].map((j) => (
              <div
                key={j}
                className="aspect-[2/3] w-40 shrink-0 animate-pulse rounded-[6px] bg-surface-sunken sm:w-44"
              />
            ))}
          </div>
        </div>
      ))}
    </div>
  );
}

export default async function DiscoverPage({ searchParams }: PageProps<"/shelf/discover">) {
  const params = await searchParams;
  const g = typeof params.genre === "string" && GENRES.some((x) => x.slug === params.genre) ? params.genre : null;
  const l = typeof params.length === "string" && params.length in LENGTHS ? (params.length as LengthFilter) : null;
  const filters: DiscoverFilters = { genre: g, length: l };
  return (
    <>
      <LibraryTabs active="discover" />
      <PageHeader
        eyebrow="Library"
        title="Find your next read"
        description="Picks from your friends and clubs, the next book in your series, more of what you loved, and what's trending."
        actions={
          <ButtonLink href="/shelf/discover/tune" variant="secondary" size="sm">
            Tune your picks
          </ButtonLink>
        }
      />
      <Suspense fallback={null}>
        <Filters filters={filters} />
      </Suspense>
      <Suspense key={`${g}-${l}`} fallback={<RowsLoading />}>
        <Rows filters={filters} />
      </Suspense>
    </>
  );
}
