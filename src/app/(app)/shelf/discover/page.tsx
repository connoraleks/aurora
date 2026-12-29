import type { Metadata } from "next";
import { Suspense } from "react";
import { AddBookButton, LibraryTabs } from "@/components/library-tabs";
import { CurrentReadsBackdrop } from "@/components/your-books-backdrop";
import { PickVoteCallout } from "@/components/pick-vote-callout";
import { FeaturedRow, SuggestionRowView } from "@/components/suggestion-card";
import { Popover } from "@/components/ui/popover";
import { ButtonLink } from "@/components/ui/button";
import { EmptyState } from "@/components/ui/empty-state";
import { PageHeader } from "@/components/ui/page-header";
import Link from "next/link";
import { LENGTHS, type DiscoverFilters, type LengthFilter, type SuggestionRow } from "@/domain/discovery";
import { genre, GENRES } from "@/domain/genres";
import { cn } from "@/lib/cn";
import { getMySettings } from "@/lib/data";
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
    "rounded-full px-3 py-1 text-sm font-medium whitespace-nowrap transition-colors",
    active ? "bg-primary text-primary-ink" : "bg-surface-sunken text-ink-muted hover:text-ink",
  );
}

const pillClass =
  "glass inline-flex h-9 shrink-0 items-center gap-1.5 rounded-full px-3.5 text-sm font-medium text-ink transition-colors hover:bg-surface-raised";

function href(f: DiscoverFilters) {
  const q = new URLSearchParams();
  if (f.genre) q.set("genre", f.genre);
  if (f.length) q.set("length", f.length);
  const s = q.toString();
  return s ? `/shelf/discover?${s}` : "/shelf/discover";
}

/**
 * One Filter button and the filters in use, in place of two sideways rows of chips (which
 * ran under the iPhone Duo's side status column). The chips wrap inside the panel.
 */
async function Toolbar({ filters }: { filters: DiscoverFilters }) {
  // The layout has already loaded the settings for this request, so this costs nothing.
  const [viewer, supabase, settings] = await Promise.all([getViewer(), createClient(), getMySettings()]);
  const taste = viewer ? await loadTaste(supabase, viewer.id) : null;
  const slugs = [...new Set([...(taste?.genres ?? []), ...POPULAR])].filter((g) => !taste?.avoidGenres.includes(g));
  if (filters.genre && !slugs.includes(filters.genre)) slugs.unshift(filters.genre);
  const active = [
    filters.genre && { label: genre(filters.genre)?.label ?? filters.genre, clear: href({ ...filters, genre: null }) },
    filters.length && { label: LENGTHS[filters.length].label, clear: href({ ...filters, length: null }) },
  ].filter((x): x is { label: string; clear: string } => !!x);
  return (
    <div className="mb-8 flex flex-wrap items-center gap-2">
      <Popover
        label={
          <>
            <FilterIcon />
            Filter
            {active.length > 0 && (
              <span className="grid size-5 place-items-center rounded-full bg-primary text-[11px] text-primary-ink">
                {active.length}
              </span>
            )}
          </>
        }
        buttonClassName={pillClass}
        align="left"
        panelClassName="w-[min(22rem,calc(100vw-2rem))] gap-4 p-4"
      >
        <div className="flex flex-col gap-2">
          <p className="text-xs font-semibold tracking-wider text-ink-faint uppercase">Genre</p>
          <nav aria-label="Genre" className="flex flex-wrap gap-2">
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
        </div>
        <div className="flex flex-col gap-2">
          <p className="text-xs font-semibold tracking-wider text-ink-faint uppercase">Length</p>
          <nav aria-label="Length" className="flex flex-wrap gap-2">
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
      </Popover>
      {active.map((a) => (
        <Link
          key={a.label}
          href={a.clear}
          className="inline-flex h-9 items-center gap-1.5 rounded-full bg-primary px-3.5 text-sm font-medium text-primary-ink"
          aria-label={`Remove filter: ${a.label}`}
        >
          {a.label}
          <span aria-hidden="true">×</span>
        </Link>
      ))}
      <Link href="/shelf/discover/tune" className={pillClass}>
        Tune your picks
      </Link>
      <Link href="/shelf/discover/awards" className={pillClass}>
        Awards
      </Link>
      {/* A Popover, not a <details>: it closes on Escape or a tap anywhere else, like every other menu. */}
      <div className="ml-auto">
        <Popover
          label={<InfoIcon />}
          ariaLabel="Where suggestions come from"
          // -mr: the blank ring around the drawing, so the circle itself ends on the page edge.
          buttonClassName="-mr-2.5 grid size-9 place-items-center rounded-full text-ink-faint hover:text-ink"
          panelClassName="w-72"
        >
          <p className="p-2.5 text-xs leading-relaxed text-ink-muted">
            Ratings and popular books come from{" "}
            <a href="https://openlibrary.org" className="underline hover:text-ink" target="_blank" rel="noreferrer">
              Open Library
            </a>
            . Friends&apos; picks only include people whose library you can already see.{" "}
            {settings.weekly_picks
              ? "Picked for you is chosen by Claude from your library each week. You can switch it off in "
              : "Picked for you is off. Turn it on in "}
            <Link href="/settings#privacy" className="underline hover:text-ink">
              Settings
            </Link>
            .
          </p>
        </Popover>
      </div>
    </div>
  );
}

function FilterIcon() {
  return (
    <svg viewBox="0 0 20 20" className="size-4" fill="none" stroke="currentColor" strokeWidth="1.8" aria-hidden="true">
      <path d="M3 5h14M6 10h8M8.5 15h3" strokeLinecap="round" />
    </svg>
  );
}

function InfoIcon() {
  return (
    <svg viewBox="0 0 20 20" className="size-5" fill="none" stroke="currentColor" strokeWidth="1.6" aria-hidden="true">
      <circle cx="10" cy="10" r="7.5" />
      <path d="M10 9v5M10 6.2v.1" strokeLinecap="round" />
    </svg>
  );
}

/** The row shown large at the top: Claude's picks, or until there are some, friends' favourites. */
function featuredOf(rows: SuggestionRow[]) {
  return rows.find((r) => r.id === "picked") ?? rows.find((r) => r.id === "friends") ?? null;
}

async function Rows({ filters }: { filters: DiscoverFilters }) {
  const [viewer, supabase] = await Promise.all([getViewer(), createClient()]);
  if (!viewer) return null;
  const [rows, rounds] = await Promise.all([loadDiscover(supabase, viewer.id, { filters }), loadOpenRounds(supabase)]);
  if (rows.length === 0 && (filters.genre || filters.length)) {
    return (
      <EmptyState
        title="Nothing matches yet"
        action={
          <span className="flex flex-wrap justify-center gap-2">
            <ButtonLink href="/shelf/discover">Clear filters</ButtonLink>
            <ButtonLink href="/search?type=books" variant="secondary">
              Find a book
            </ButtonLink>
          </span>
        }
      >
        Try another genre or length.
      </EmptyState>
    );
  }
  if (rows.length === 0) {
    return (
      <EmptyState title="No suggestions yet" action={<ButtonLink href="/search?type=books">Find a book</ButtonLink>}>
        Rate a few books you&apos;ve loved, or add friends, and suggestions will start showing up here.
      </EmptyState>
    );
  }
  const featured = featuredOf(rows);
  const rest = rows.filter((r) => r !== featured);
  // On a wide screen the big card sits beside the first two rows.
  const beside = featured ? rest.slice(0, 2) : [];
  const below = rest.slice(beside.length);
  const row = (r: SuggestionRow) => <SuggestionRowView key={`${r.id}-${r.title}`} row={r} rounds={rounds} />;
  return (
    <div className="flex flex-col gap-10">
      {featured && (
        <div className="grid grid-cols-[minmax(0,1fr)] gap-10 lg:grid-cols-[minmax(0,24rem)_minmax(0,1fr)] lg:items-start lg:gap-8">
          <FeaturedRow row={featured} rounds={rounds} />
          {beside.length > 0 && <div className="flex min-w-0 flex-col gap-10">{beside.map(row)}</div>}
        </div>
      )}
      {below.map(row)}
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
      <CurrentReadsBackdrop />
      <div className="mb-6 flex items-center justify-between gap-3">
        <LibraryTabs active="discover" flush />
        <AddBookButton />
      </div>
      <PageHeader eyebrow="Library" title="Find your next read" />
      <Suspense fallback={<div className="mb-8 h-9" />}>
        <Toolbar filters={filters} />
      </Suspense>
      {/* While looking around, not while narrowing down by genre or length. */}
      {!g && !l && (
        <Suspense fallback={null}>
          <PickVoteCallout />
        </Suspense>
      )}
      <Suspense key={`${g}-${l}`} fallback={<RowsLoading />}>
        <Rows filters={filters} />
      </Suspense>
    </>
  );
}
