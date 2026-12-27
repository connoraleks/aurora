"use client";

import Link from "next/link";
import { useEffect, useMemo, useRef, useState, type CSSProperties, type ReactNode } from "react";
import { addToWantToReadAction, openSuggestionAction } from "@/app/(app)/shelf/discover/actions";
import { AuthorPhoto } from "@/components/author-photo";
import { BookMenu } from "@/components/book-menu";
import { MorphCover } from "@/components/cover-morph";
import { ActionIcon, ProfileActionRow, profileActionClasses } from "@/components/profile-actions";
import { HeaderPicture, ThemedHeader } from "@/components/profile-space";
import { useShareLink } from "@/components/share-link-button";
import { Stars } from "@/components/star-rating";
import { Avatar } from "@/components/ui/avatar";
import { BookCover, LitBook } from "@/components/ui/book-cover";
import { Button } from "@/components/ui/button";
import { Card } from "@/components/ui/card";
import { ErrorText } from "@/components/ui/error-text";
import { menuItem } from "@/components/ui/menu";
import { Popover } from "@/components/ui/popover";
import { SectionCard } from "@/components/ui/section-card";
import type { AuthorBook } from "@/domain/author-catalog";
import {
  AUTHOR_SORTS,
  authorLife,
  authorSpace,
  placeInSeries,
  seriesTileLabel,
  sortTiles,
  tileSpoken,
  upNextLine,
  type AuthorNumbers,
  type AuthorSeries,
  type AuthorShelfEntry,
  type AuthorSort,
  type AuthorTile,
  type UpNext,
} from "@/domain/author-page";
import { authorHref, authorPhotoUrl, type Author } from "@/domain/author-search";
import { LIBRARY_STATUS_LABELS } from "@/domain/search";
import { formatCount } from "@/domain/stats";
import type { AuthorFriends } from "@/lib/authors";
import { cn } from "@/lib/cn";
import { favoriteAuthorAction } from "./actions";

interface Catalog {
  author: Author | null;
  bio: string | null;
  books: AuthorBook[];
  friends: AuthorFriends | null;
}

/** How many of the standalone books show before "Show all". */
const FIRST_BOOKS = 12;
/** How much of the cover before your place shows at the start of a series, past the card's padding. */
const PEEK = 12;

/** The author page's cards. Your books come with the page; the catalog's half is asked for once it's up. */
export function AuthorSpaceView({
  name,
  openLibraryKey,
  mine,
  finished,
  favorite,
}: {
  name: string;
  openLibraryKey: string | null;
  mine: AuthorShelfEntry[];
  finished: Record<string, number>;
  favorite: boolean;
}) {
  const [catalog, setCatalog] = useState<Catalog | null>(null);
  const [failed, setFailed] = useState(false);
  /** Added to Want to read from this page: the tile's key, and the book it became. */
  const [added, setAdded] = useState<ReadonlyMap<string, string>>(new Map());
  const [busy, setBusy] = useState<string | null>(null);

  useEffect(() => {
    const controller = new AbortController();
    const params = new URLSearchParams({ name, all: "1" });
    if (openLibraryKey) params.set("key", openLibraryKey);
    fetch(`/api/v1/authors/books?${params}`, { signal: controller.signal })
      .then(async (res) => {
        if (!res.ok) throw new Error(String(res.status));
        setCatalog((await res.json()) as Catalog);
      })
      .catch((error) => {
        if ((error as Error).name !== "AbortError") setFailed(true);
      });
    return () => controller.abort();
  }, [name, openLibraryKey]);

  const space = useMemo(() => authorSpace(mine, catalog?.books ?? [], finished), [mine, catalog, finished]);
  // A book just added keeps its place, marked as yours.
  const now = (tile: AuthorTile): AuthorTile => {
    const bookId = added.get(tile.key);
    return bookId ? { ...tile, bookId, status: tile.status ?? "want_to_read" } : tile;
  };

  const want = async (tile: AuthorTile) => {
    if (!tile.candidate) return;
    setBusy(tile.key);
    const fd = new FormData();
    fd.set("candidate", JSON.stringify(tile.candidate));
    try {
      const bookId = await addToWantToReadAction(fd);
      if (bookId) setAdded((m) => new Map(m).set(tile.key, bookId));
    } finally {
      setBusy(null);
    }
  };

  const loading = !catalog && !failed;
  const nothing = !space.series.length && !space.standalone.length;

  return (
    // The header is the profile's, edged in your own accent rather than somebody's page's.
    <div className="flex flex-col gap-5" style={{ "--page-accent": "var(--accent)" } as CSSProperties}>
      <Header name={name} openLibraryKey={openLibraryKey} catalog={catalog} numbers={space.numbers} banner={space.banner} favorite={favorite} />
      {space.upNext && <UpNextCard next={{ ...space.upNext, tile: now(space.upNext.tile) }} busy={busy !== null} onWant={want} />}
      {space.series.map((s) => (
        <SeriesCard key={s.key} series={s} now={now} />
      ))}
      {catalog?.friends && <FriendsCard friends={catalog.friends} />}
      {space.standalone.length > 0 && (
        <StandaloneCard title={space.series.length ? "On their own" : "Books"} tiles={space.standalone} now={now} busy={busy} onWant={want} />
      )}
      <div aria-live="polite" className="contents">
        {(loading || failed || nothing) && (
          <p className="px-card text-sm text-ink-muted">
            {loading ? `Loading ${mine.length ? "the rest of their" : "their"} books…` : failed ? `Couldn't load the books by ${name}. Try again in a moment.` : "No books found."}
          </p>
        )}
      </div>
    </div>
  );
}

function Header({
  name,
  openLibraryKey,
  catalog,
  numbers,
  banner,
  favorite,
}: {
  name: string;
  openLibraryKey: string | null;
  catalog: Catalog | null;
  numbers: AuthorNumbers;
  banner: AuthorTile[];
  favorite: boolean;
}) {
  const key = catalog?.author?.openLibraryKey ?? openLibraryKey;
  const life = authorLife(catalog?.author?.years);
  return (
    <ThemedHeader banner={banner.map((t) => ({ id: t.key, title: t.title, authors: t.authors, cover_url: t.coverUrl }))}>
      <div className="flex flex-col gap-4">
        <div className="flex flex-col gap-4 sm:flex-row sm:items-start sm:justify-between">
          <div className="flex min-w-0 items-end gap-4">
            <HeaderPicture>
              <AuthorPhoto name={name} src={catalog?.author?.photoUrl ?? (key ? authorPhotoUrl(key) : null)} size="lg" />
            </HeaderPicture>
            <div className="flex min-w-0 flex-col gap-0.5">
              <h1 className="font-display text-3xl font-semibold tracking-tight text-balance text-ink">{name}</h1>
              {life && <p className="text-sm text-ink-muted">{life}</p>}
            </div>
          </div>
          <div className="hidden sm:block">
            <Actions name={name} openLibraryKey={key} favorite={favorite} />
          </div>
        </div>
        {catalog?.bio && <Bio text={catalog.bio} openLibraryKey={key} />}
        <Numbers numbers={numbers} />
        <div className="sm:hidden">
          <Actions name={name} openLibraryKey={key} favorite={favorite} />
        </div>
      </div>
    </ThemedHeader>
  );
}

/** Two lines of the bio until More, and where it's from. */
function Bio({ text, openLibraryKey }: { text: string; openLibraryKey: string | null }) {
  const long = text.length > 140;
  const [open, setOpen] = useState(!long);
  return (
    <div className="flex max-w-prose animate-settle-in flex-col items-start gap-1 text-sm text-ink">
      <p className={cn("whitespace-pre-line", !open && "line-clamp-2")}>{text}</p>
      {open && openLibraryKey && (
        <p className="text-xs text-ink-muted">
          From{" "}
          <a href={`https://openlibrary.org/authors/${openLibraryKey}`} target="_blank" rel="noreferrer" className="tap-target underline underline-offset-2 hover:text-ink">
            Open Library
          </a>
        </p>
      )}
      {long && (
        <button type="button" aria-expanded={open} onClick={() => setOpen(!open)} className="tap-target font-semibold text-accent hover:underline">
          {open ? "Less" : "More"}
        </button>
      )}
    </div>
  );
}

function Numbers({ numbers }: { numbers: AuthorNumbers }) {
  const shown: { value: ReactNode; label: string }[] = [
    ...(numbers.read > 0 ? [{ value: formatCount(numbers.read), label: numbers.read === 1 ? "book read" : "books read" }] : []),
    ...(numbers.pages > 0 ? [{ value: formatCount(numbers.pages), label: "pages" }] : []),
    ...(numbers.average != null
      ? [
          {
            value: (
              <>
                {numbers.average.toFixed(1)}
                <span className="sr-only"> stars</span>
                <span aria-hidden className="pl-1 text-lg text-accent">
                  ★
                </span>
              </>
            ),
            label: "your average",
          },
        ]
      : []),
  ];
  if (!shown.length) return null;
  return (
    <dl className="flex flex-wrap gap-x-8 gap-y-3">
      {shown.map((n) => (
        <div key={n.label} className="flex flex-col">
          <dd className="font-display text-2xl leading-tight font-semibold tracking-tight text-ink tabular-nums">{n.value}</dd>
          <dt className="text-xs text-ink-muted">{n.label}</dt>
        </div>
      ))}
    </dl>
  );
}

function Actions({ name, openLibraryKey, favorite }: { name: string; openLibraryKey: string | null; favorite: boolean }) {
  const [on, setOn] = useState(favorite);
  const [saving, setSaving] = useState(false);
  const [error, setError] = useState<string | null>(null);
  const { copied, share } = useShareLink(authorHref(name, openLibraryKey), name);

  const toggle = async () => {
    setSaving(true);
    setError(null);
    setOn(!on);
    const result = await favoriteAuthorAction(name, !on).catch(() => ({ error: "Couldn't save that. Try again." }));
    if ("error" in result) {
      setOn(on);
      setError(result.error);
    }
    setSaving(false);
  };

  return (
    <>
      {error && (
        <ErrorText className="pb-3 sm:max-w-64">{error}</ErrorText>
      )}
      <ProfileActionRow>
        <button type="button" aria-pressed={on} disabled={saving} onClick={toggle} className={profileActionClasses()}>
          <ActionIcon>
            <path
              className={on ? "fill-accent stroke-accent" : undefined}
              d="M12 20.3C5.4 15.6 3 12 3 8.7A4.7 4.7 0 0 1 7.7 4c1.8 0 3.4 1 4.3 2.5C12.9 5 14.5 4 16.3 4A4.7 4.7 0 0 1 21 8.7c0 3.3-2.4 6.9-9 11.6z"
            />
          </ActionIcon>
          Favorite
        </button>
        <button type="button" onClick={share} className={profileActionClasses()}>
          <ActionIcon>
            <path d="M12 15V3.5M8 7l4-4 4 4M7 11H6a2 2 0 0 0-2 2v6a2 2 0 0 0 2 2h12a2 2 0 0 0 2-2v-6a2 2 0 0 0-2-2h-1" />
          </ActionIcon>
          {copied ? "Link copied" : "Share"}
        </button>
      </ProfileActionRow>
    </>
  );
}

function UpNextCard({ next, busy, onWant }: { next: UpNext; busy: boolean; onWant: (tile: AuthorTile) => void }) {
  const { tile } = next;
  return (
    <Card className="flex items-center gap-4 border-accent/40 p-card">
      <div className="w-20 shrink-0">
        <TileLink tile={tile}>
          <TileCover tile={tile} />
        </TileLink>
      </div>
      <div className="flex min-w-0 flex-col items-start gap-1">
        <h2 className="text-xs font-semibold tracking-[0.14em] text-accent uppercase">Up next</h2>
        <p className="font-display text-xl leading-tight font-semibold text-balance text-ink">{tile.title}</p>
        <p className="text-sm text-ink-muted">{upNextLine(next)}</p>
        <div className="pt-2">
          {tile.status ? (
            <p role="status" className="text-sm font-medium text-ink">
              In Want to read
            </p>
          ) : (
            <Button type="button" size="sm" disabled={busy} onClick={() => onWant(tile)} aria-label={`Want to read ${tile.title}`}>
              Want to read
            </Button>
          )}
        </div>
      </div>
    </Card>
  );
}

function SeriesCard({ series, now }: { series: AuthorSeries; now: (tile: AuthorTile) => AuthorTile }) {
  const strip = useRef<HTMLUListElement>(null);
  const at = placeInSeries(series);
  // A long series opens where you are in it: the last one you read in view, and the edge of the one before it, so it's plain there's more that way.
  useEffect(() => {
    const row = strip.current;
    const tile = row?.children[at] as HTMLElement | undefined;
    if (row && tile) row.scrollLeft = at === 0 ? 0 : tile.offsetLeft - 2 * parseFloat(getComputedStyle(row).paddingLeft) - PEEK;
  }, [at, series.tiles.length]);
  return (
    <SectionCard title={series.name} aside={<span className="text-sm text-ink-muted tabular-nums">{`${series.read} of ${series.total} read`}</span>} className="overflow-hidden">
      <ul ref={strip} className="relative -mx-card flex scroll-px-(--spacing-card) gap-4 overflow-x-auto px-card pt-1 pb-1 [scrollbar-width:none]">
        {series.tiles.map((raw) => {
          const tile = now(raw);
          return (
            <li key={tile.key} className="flex w-[4.75rem] shrink-0 flex-col gap-2.5 sm:w-24">
              <TileLink tile={tile}>
                <TileCover tile={tile} dimmed={tile.status == null} />
              </TileLink>
              <span className="truncate text-xs text-ink-muted tabular-nums">{seriesTileLabel(tile) || "\u00a0"}</span>
            </li>
          );
        })}
      </ul>
    </SectionCard>
  );
}

function StandaloneCard({
  title,
  tiles,
  now,
  busy,
  onWant,
}: {
  title: string;
  tiles: AuthorTile[];
  now: (tile: AuthorTile) => AuthorTile;
  busy: string | null;
  onWant: (tile: AuthorTile) => void;
}) {
  const [sort, setSort] = useState<AuthorSort>("read");
  const [all, setAll] = useState(false);
  const sorted = sortTiles(tiles, sort);
  // One or two more than fit are simply shown.
  const shown = all || sorted.length <= FIRST_BOOKS + 3 ? sorted : sorted.slice(0, FIRST_BOOKS);
  const label = AUTHOR_SORTS.find((s) => s.key === sort)!.label;
  return (
    <SectionCard
      title={title}
      aside={
        tiles.length > 3 && (
          <Popover
            floating
            menu
            ariaLabel={`${label}, change the order`}
            buttonClassName="tap-target inline-flex items-center gap-1 text-sm font-semibold text-accent"
            panelClassName="w-44"
            label={
              <>
                {label}
                <svg aria-hidden viewBox="0 0 24 24" className="size-4" fill="none" stroke="currentColor" strokeWidth="2" strokeLinecap="round" strokeLinejoin="round">
                  <path d="m8 10 4-4 4 4M8 14l4 4 4-4" />
                </svg>
              </>
            }
          >
            {AUTHOR_SORTS.map((s) => (
              <button key={s.key} type="button" role="menuitemradio" aria-checked={s.key === sort} data-menu-close onClick={() => setSort(s.key)} className={menuItem}>
                {s.label}
                {s.key === sort && <Tick className="size-4" />}
              </button>
            ))}
          </Popover>
        )
      }
    >
      <ul className="grid grid-cols-3 gap-x-5 gap-y-5 pt-1 sm:grid-cols-5 md:grid-cols-6">
        {shown.map((raw) => {
          const tile = now(raw);
          return (
            <li key={tile.key} className="flex min-w-0 flex-col gap-2.5">
              <div className="relative">
                <TileLink tile={tile}>
                  <TileCover tile={tile} />
                </TileLink>
                {tile.status == null && tile.candidate && (
                  <button
                    type="button"
                    disabled={busy !== null}
                    onClick={() => onWant(tile)}
                    aria-label={`Want to read ${tile.title}`}
                    className="tap-target absolute -right-1.5 -bottom-1.5 flex size-7 items-center justify-center rounded-full bg-primary text-primary-ink shadow-md hover:bg-primary-hover disabled:opacity-(--faded)"
                  >
                    <svg aria-hidden viewBox="0 0 24 24" className="size-4" fill="none" stroke="currentColor" strokeWidth="2.6" strokeLinecap="round">
                      <path d="M12 5v14M5 12h14" />
                    </svg>
                  </button>
                )}
              </div>
              <span className="flex min-w-0 flex-col gap-0.5 text-xs text-ink-muted">
                <span className="truncate font-medium text-ink">{tile.title}</span>
                {tile.rating ? (
                  <Stars rating={tile.rating} starClassName="size-3" />
                ) : (
                  <span className="truncate">{tile.status && tile.status !== "finished" ? LIBRARY_STATUS_LABELS[tile.status] : (tile.year ?? "\u00a0")}</span>
                )}
              </span>
            </li>
          );
        })}
      </ul>
      {shown.length < sorted.length && (
        <Button type="button" variant="secondary" size="sm" className="self-center" onClick={() => setAll(true)}>
          Show all {sorted.length}
        </Button>
      )}
    </SectionCard>
  );
}

function FriendsCard({ friends }: { friends: AuthorFriends }) {
  return (
    <Card className="flex animate-settle-in items-center gap-4 p-card">
      <span aria-hidden className="flex shrink-0 -space-x-1.5">
        {friends.people.map((p) => (
          <Avatar key={p.id} name={p.display_name} src={p.avatar_url} size="sm" className="ring-2 ring-surface-raised" />
        ))}
      </span>
      <p className="text-sm text-ink">{friends.line}</p>
    </Card>
  );
}

/** Opens the book: its page when Book Worms has one, else it's looked up and made first. */
function TileLink({ tile, children }: { tile: AuthorTile; children: ReactNode }) {
  const spoken = tileSpoken(tile, LIBRARY_STATUS_LABELS);
  if (tile.bookId) {
    return (
      <BookMenu bookId={tile.bookId} title={tile.title} compact>
        <Link href={`/books/${tile.bookId}`} aria-label={spoken} title={tile.title} className="block rounded-[5px]">
          {children}
        </Link>
      </BookMenu>
    );
  }
  return (
    <form action={openSuggestionAction}>
      <input type="hidden" name="candidate" value={JSON.stringify(tile.candidate)} />
      <button type="submit" aria-label={spoken} title={tile.title} className="block w-full rounded-[5px]">
        {children}
      </button>
    </form>
  );
}

/** The cover as a book, ticked once it's read, with a bookmark while it waits in Want to read. */
function TileCover({ tile, dimmed = false }: { tile: AuthorTile; dimmed?: boolean }) {
  return (
    <span className="relative block">
      <LitBook className={cn("transition-[opacity,filter]", dimmed && "opacity-45 grayscale-[0.35]")}>
        {tile.bookId ? (
          <MorphCover bookId={tile.bookId} title={tile.title} authors={tile.authors} src={tile.coverUrl} className="w-full" />
        ) : (
          <BookCover title={tile.title} authors={tile.authors} src={tile.coverUrl} className="w-full" />
        )}
      </LitBook>
      {(tile.status === "finished" || tile.status === "want_to_read") && (
        <span aria-hidden className="absolute -right-1.5 -bottom-1.5 flex size-6 items-center justify-center rounded-full bg-accent text-accent-ink shadow-md ring-2 ring-surface-raised">
          {tile.status === "finished" ? (
            <Tick className="size-3.5" />
          ) : (
            <svg viewBox="0 0 24 24" className="size-3.5" fill="currentColor">
              <path d="M7 3h10a1 1 0 0 1 1 1v17l-6-4.5L6 21V4a1 1 0 0 1 1-1z" />
            </svg>
          )}
        </span>
      )}
    </span>
  );
}

function Tick({ className }: { className?: string }) {
  return (
    <svg aria-hidden viewBox="0 0 24 24" className={className} fill="none" stroke="currentColor" strokeWidth="3" strokeLinecap="round" strokeLinejoin="round">
      <path d="m5 12.5 4.5 4.5L19 7.5" />
    </svg>
  );
}
