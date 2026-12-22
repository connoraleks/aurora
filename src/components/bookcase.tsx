import Link from "next/link";
import { ArrangeMenu, Check } from "@/components/arrange-menu";
import { menuHeading, menuItem } from "@/components/ui/menu";
import { LibraryTools } from "@/components/library-tools";
import { Popover } from "@/components/ui/popover";
import { BookMenu } from "@/components/book-menu";
import {
  LibraryBook,
  LibraryProvider,
  SectionDropTarget,
  SelectToggle,
  ShelfPillTarget,
  StackDropTarget,
  type Arrange,
} from "@/components/library-dnd";
import { SectionFold } from "@/components/section-fold";
import { ShelfItem } from "@/components/shelf-item";
import { Stars } from "@/components/star-rating";
import { BookCover } from "@/components/ui/book-cover";
import { ProgressBar } from "@/components/ui/progress";
import {
  bookcaseHref,
  bookcaseSections,
  countLabel,
  defaultSort,
  SORT_LABELS,
  GENERAL_SORTS,
  KIND_LABELS,
  KINDS,
  SORTS,
  STATUS_FILTERS,
  STATUS_TITLES,
  elsewhereLabel,
  libraryLayout,
  sectionsFold,
  sectionTakesDrops,
  sharedSeries,
  sortEntries,
  stackGroupKey,
  stackOrder,
  stackFanTransform,
  stackYears,
  type BookcaseKind,
  type BookcaseSection,
  type BookcaseSort,
  type BookcaseStatus,
  type BookcaseView,
  FACE_OUT_SECTION,
  type SectionItem,
} from "@/domain/bookcase";
import { ARRANGE_LABELS, arrangedSections, NO_GENRE_KEY, type LibraryArrangement } from "@/domain/arrangement";
import { GenreCatchUp } from "@/components/genre-catch-up";
import { ProfileArrangeMenu } from "@/components/profile-arrange-menu";
import { genreOf, needsGenreLookup } from "@/domain/genres";
import { pinChoices, pinSections, type ProfileBookcase } from "@/domain/profile-bookcase";
import type { TagCount } from "@/domain/book-tags";
import { keepsakeGaps, keepsakeSpots, keepsakeStand, type Keepsake, type ShelfLook } from "@/domain/shelf-look";
import { seriesOf, seriesShelves, type MissingBook } from "@/domain/series-shelf";
import type { FinishEstimate } from "@/domain/stats";
import type { BookRow, ShelfCollection, ShelfEntry } from "@/lib/data";
import { cn } from "@/lib/cn";
import { KeepsakeButton } from "./keepsake-card";
import { KeepsakeDragProvider, KeepsakeSection } from "./keepsake-dnd";
import { ShelfPlank, shelfVars } from "./shelf-look";
import { MissingSpine, SpineFace, SpineLink, SpineShelf } from "./spine-shelf";
import { spineLayout, spinePages, type SpinePalette } from "@/domain/spines";

type Entry = ShelfEntry & { book: BookRow };

/** One tile of a section: a book or stack, an empty series slot, or a keepsake. `rest`: standing after the last book, it and the keepsakes after it. */
type Standing =
  | { kind: "item"; id: string; item: SectionItem<Entry> }
  | { kind: "missing"; id: string; book: MissingBook }
  | { kind: "keepsake"; keepsake: Keepsake; rest: Keepsake[] | null };

const pill =
  "inline-flex h-8 shrink-0 items-center gap-1.5 rounded-full border px-3.5 text-sm font-medium transition-colors whitespace-nowrap";
const pillOff = "glass border-line text-ink-muted hover:text-ink hover:border-line-strong";
const pillOn = "border-transparent bg-primary text-primary-ink";

/**
 * A reader's books as a bookcase: covers standing on shelves (or a list), grouped into
 * reading now, read (by year), want to read and didn't finish, with their custom shelves as
 * filters. Used for your own Shelf page and for a profile, which is what friends see.
 */
export function Bookcase({
  entries,
  collections,
  base,
  view,
  sort,
  shelfId,
  estimates,
  today,
  toolbarExtra,
  menus = false,
  missing,
  search,
  stacks,
  stackId = null,
  kind = null,
  offerKinds = false,
  collapsed,
  foldStore,
  arrangement,
  pinned,
  profileSettings,
  seriesKey = null,
  shelfLook,
  palettes,
}: {
  entries: Entry[];
  collections: ShelfCollection[];
  /** The page these filters link back to, e.g. /shelf or /people/ana. */
  base: string;
  view: BookcaseView;
  sort: BookcaseSort;
  /** A custom shelf to show on its own. */
  shelfId: string | null;
  estimates?: Record<string, FinishEstimate>;
  today?: string;
  /** Extra controls at the end of the shelf filters (the owner's "New shelf"). */
  toolbarExtra?: React.ReactNode;
  /** The reader's own Library: each book gets the right-click / ⋯ book menu. */
  menus?: boolean;
  /** Catalog books of the reader's series they don't have yet, shown as "+ Add" slots when sorting by series. */
  missing?: Record<string, MissingBook[]>;
  /**
   * Search and status filter for the owner's Library. `entries` arrive already filtered;
   * `total` is how many books there are before filtering.
   */
  search?: { query: string; status: BookcaseStatus | null; total: number; tag?: string | null; tags?: TagCount[] };
  /** Your stacks' names by id (your own Library only): grouped books show as one tile. */
  stacks?: Record<string, string>;
  /** One stack opened on its own (its books, in your order). */
  stackId?: string | null;
  /** Only books or only comics; `entries` arrive already narrowed to it. */
  kind?: BookcaseKind | null;
  /** Show the All / Books / Comics switch (the bookcase holds both). */
  offerKinds?: boolean;
  /**
   * Section keys folded shut on this device (from the cookie): your Library's, or this
   * profile's. Sections can be folded only when this is set.
   */
  collapsed?: readonly string[];
  /** A profile: where its folds are remembered (the profile cookie and the owner's short id). */
  foldStore?: { cookie: string; prefix: string };
  /**
   * How the whole bookcase is arranged (Arrange by, Stack series, the order inside): your own
   * choice in your Library, the owner's on a profile. `sort` then only applies to a custom
   * shelf opened on its own.
   */
  arrangement?: LibraryArrangement;
  /** A profile: the owner's pinned groups (section keys), shown first. */
  pinned?: readonly string[];
  /** Your own profile: your "How others see your bookcase" choice, to change it from here. */
  profileSettings?: ProfileBookcase;
  /** One series opened on its own from its automatic stack (Stack series), in reading order. */
  seriesKey?: string | null;
  /** The owner's shelf style and keepsakes: the covers stand on boards, with keepsakes among them. */
  shelfLook?: ShelfLook;
  /** Spines view: each cover's spine colors by cover address (src/lib/spine-colors.ts). */
  palettes?: Record<string, SpinePalette>;
}) {
  const selected = shelfId ? (collections.find((c) => c.id === shelfId) ?? null) : null;
  const byId = new Map(entries.map((e) => [e.id, e]));
  const href = (o: { view?: BookcaseView; sort?: BookcaseSort; shelf?: string | null; kind?: BookcaseKind | null }) => {
    const shelf = "shelf" in o ? o.shelf : (selected?.id ?? null);
    // Your whole Library goes by its arrangement, so a shelf's sort doesn't follow you back to it.
    return bookcaseHref(base, { view, sort: (menus || arrangement) && !shelf ? undefined : sort, query: search?.query, status: search?.status, tag: search?.tag, kind, own: menus, ...o, shelf });
  };
  const searching = !!search && (search.query !== "" || search.status != null || !!search.tag);
  // Showing part of each section (a search, a status, or only books or comics): your own
  // order and stacks can't be edited from there.
  const filtering = searching || kind != null;
  const openStack = stackId && stacks?.[stackId] != null ? { id: stackId, name: stacks[stackId] } : null;
  const openSeries =
    seriesKey && !openStack && !selected ? (seriesShelves(entries, missing).series.find((s) => s.key === seriesKey) ?? null) : null;
  // The whole bookcase, arranged your way or the owner's (not one shelf, stack or series).
  const arranged = !selected && !openStack && !openSeries ? (arrangement ?? null) : null;
  // Fold sections on the whole Library; a search shows every match, folded or not.
  const foldable = !!collapsed && sectionsFold({ shelf: !!selected, stack: !!openStack || !!openSeries, searching });
  const folded = new Set(collapsed);

  /** The custom shelf a "My shelves" section shows. */
  const shelfOf = (key: string) => (arranged?.by === "shelves" ? (collections.find((c) => `shelf-${c.id}` === key) ?? null) : null);
  // Custom order: drag a cover onto another in the same section (or shelf) to rearrange. A
  // search shows only part of a section, so its order can't be saved from there.
  const arrangeFor = (section: { key: string; entries: Entry[] }): Arrange | null =>
    openStack && menus
      ? { ids: section.entries.map((e) => e.id), shelfId: null, stackId: openStack.id }
      : !menus || filtering
      ? null
      : selected
        ? sort === "custom"
          ? { ids: selected.entryIds.filter((id) => byId.has(id)), shelfId: selected.id }
          : null
        : (arranged ? arranged.order !== "mine" : sort !== "custom")
          ? null
          : sectionTakesDrops(section.key)
            ? { ids: section.entries.map((e) => e.id), shelfId: null, readShelf: section.key === "finished" }
            : shelfOf(section.key)
              ? { ids: shelfOf(section.key)!.entryIds.filter((id) => byId.has(id)), shelfId: shelfOf(section.key)!.id }
              : null;
  // On a profile the owner's stacks show too (read-only).
  const stacking = !!stacks && !selected && !openStack && !openSeries && !filtering;
  // Stack series also works on only your books or only your comics; a search shows every match.
  const seriesStacking = !!arranged?.stackSeries && !searching;
  const stackHref = (id: string) => `${base}?stack=${id}${view !== "covers" ? `&view=${view}` : ""}`;
  const seriesHref = (key: string) =>
    `${base}?series=${encodeURIComponent(key)}${kind ? `&type=${kind}` : ""}${view !== "covers" ? `&view=${view}` : ""}`;
  const tileHref = (stack: { id: string; series?: string }) => (stack.series ? seriesHref(stack.series) : stackHref(stack.id));

  const withMenu = (entry: Entry, child: React.ReactNode, arrange: Arrange | null, compact = false) =>
    menus ? (
      <LibraryBook
        book={{ entryId: entry.id, bookId: entry.book.id, status: entry.status, finishedOn: entry.finished_on, stackId: entry.stack_id }}
        arrange={arrange}
        vertical={view === "list"}
      >
        <BookMenu
          entryId={entry.id}
          bookId={entry.book.id}
          title={entry.book.title}
          status={entry.status}
          inStack={!!entry.stack_id && !!stacks?.[entry.stack_id]}
          shelves={collections.map((c) => ({ id: c.id, name: c.name, on: c.entryIds.includes(entry.id) }))}
          compact={compact}
        >
          {child}
        </BookMenu>
      </LibraryBook>
    ) : (
      child
    );

  const sections: BookcaseSection<Entry>[] = openStack
    ? [
        {
          key: `stack-${openStack.id}`,
          title: openStack.name,
          entries: stackOrder(entries.filter((e) => e.stack_id === openStack.id)),
        },
      ]
    : openSeries
    ? [
        {
          key: `series-${openSeries.key}`,
          title: openSeries.name,
          entries: openSeries.entries,
          series: { summary: openSeries.summary, missing: openSeries.missing },
        },
      ]
    : selected
    ? [
        {
          key: selected.id,
          title: selected.name,
          entries: sortEntries(
            selected.entryIds.map((id) => byId.get(id)).filter((e): e is Entry => !!e),
            sort,
          ),
        },
      ]
    : arranged
      ? pinSections(arrangedSections(entries, arranged, { missing, shelves: collections }), pinned ?? [])
      : bookcaseSections(entries, sort, missing);

  // Your own Library's status sections with stacks folded in: a stack shows once, in the
  // first section that has one of its books (the latest year), holding all of them.
  // With Stack series, every series with two or more books on a shelf is one stack too.
  const layout = stacking || seriesStacking ? libraryLayout(sections, stacking ? stacks! : {}, { stackSeries: seriesStacking }) : null;
  const itemsOf = (section: { key: string; entries: Entry[] }) =>
    layout?.[section.key]?.items ?? section.entries.map((entry) => ({ kind: "book" as const, entry }));
  // Shelf look: the covers stand on boards wherever they show, and the keepsakes stand among
  // the books of the whole bookcase (where they were put, else one at the end of each section
  // that has books), not in a search or inside one shelf, stack or series.
  const shelved = !!shelfLook && shelfLook.shelf !== "none";
  const plank = shelved ? <ShelfPlank /> : null;
  const standing = shelfLook && arranged && !filtering ? sections.filter((s) => itemsOf(s).length > 0 || !!s.series?.missing.length) : [];
  const keepsakesOf = new Map(
    keepsakeSpots(
      standing.map((s) => s.key),
      shelfLook?.keepsakes ?? [],
      shelfLook?.spots,
    ).map((list, i) => [standing[i].key, list] as const),
  );
  // The shelves a keepsake can be moved to: the sections it could stand in.
  const keepsakeShelves = standing.map((s) => ({ key: s.key, title: s.title }));
  // Your own bookcase: your Library, or your profile (where you set how others see it).
  const ownBookcase = menus || !!profileSettings;
  /** Everything standing in a section, in order: its books, stacks and empty series slots, with the keepsakes among them. */
  const standingIn = (section: BookcaseSection<Entry>): Standing[] => {
    const tiles: { ids: string[]; tile: Standing }[] = [
      ...itemsOf(section).map((item) =>
        item.kind === "stack"
          ? { ids: item.entries.map((e) => e.id), tile: { kind: "item" as const, id: item.entries[0].id, item } }
          : { ids: [item.entry.id], tile: { kind: "item" as const, id: item.entry.id, item } },
      ),
      ...(section.series?.missing ?? []).map((book) => ({ ids: [book.id], tile: { kind: "missing" as const, id: book.id, book } })),
    ];
    const gaps = keepsakeGaps(section.key, tiles.map((t) => t.ids), keepsakesOf.get(section.key) ?? [], shelfLook?.spots);
    const last = tiles.length;
    return gaps.flatMap((list, i): Standing[] => [
      ...list.map((keepsake, n) => ({ kind: "keepsake" as const, keepsake, rest: i === last ? list.slice(n) : null })),
      ...(i < last ? [tiles[i].tile] : []),
    ]);
  };
  const keepsakeButton = (keepsake: Keepsake, section: string, spines = false) => {
    const chosen = shelfLook?.spots[keepsake]?.section;
    return (
      <KeepsakeButton
        keepsake={keepsake}
        shelf={shelfLook?.shelf ?? "none"}
        standsOn={section}
        chosen={chosen && keepsakeShelves.some((s) => s.key === chosen) ? chosen : null}
        shelves={keepsakeShelves}
        owner={ownBookcase}
        spines={spines}
      />
    );
  };
  // Inside an open stack: each book's number in the series, and the year it was read when
  // the stack reaches across years.
  const stackBooks = openStack ? (sections[0]?.entries ?? []) : [];
  const numbered = !!openStack && sharedSeries(stackBooks) != null;
  const dated = !!openStack && stackYears(stackBooks) != null;
  const captionOf = (entry: Entry): string | null => {
    if (!openStack) return null;
    const n = numbered ? seriesNumber(entry) : null;
    const year = dated && entry.status === "finished" && entry.finished_on ? entry.finished_on.slice(0, 4) : null;
    return [n != null ? `#${n}` : null, year].filter(Boolean).join(" · ") || null;
  };

  // Your own keepsakes can be dragged wherever they show.
  const dragging = ownBookcase && keepsakesOf.size > 0 && !!shelfLook?.keepsakes.length;

  const body = (
    <div className="flex flex-col gap-6">
      <nav aria-label="Shelves" className="-mx-1 -mt-1.5 -mb-0.5 flex gap-2 overflow-x-auto px-1 py-1.5">
        <Link
          href={href({ shelf: null })}
          className={cn(pill, !selected ? pillOn : pillOff)}
          aria-current={!selected ? "page" : undefined}
        >
          {kind === "comics" ? "All comics" : "All books"} <span className="opacity-70">{entries.length}</span>
        </Link>
        {collections.map((c) => {
          const on = selected?.id === c.id;
          const link = (
            <Link
              key={c.id}
              href={href({ shelf: c.id })}
              className={cn(pill, on ? pillOn : pillOff)}
              aria-current={on ? "page" : undefined}
            >
              {c.name} <span className="opacity-70">{c.entryIds.filter((id) => byId.has(id)).length}</span>
            </Link>
          );
          return menus ? (
            <ShelfPillTarget key={c.id} shelfId={c.id} name={c.name} shelfIds={collections.map((x) => x.id)}>
              {link}
            </ShelfPillTarget>
          ) : (
            link
          );
        })}
        {toolbarExtra}
      </nav>

      <LibraryTools
        searching={!!search && search.query !== ""}
        lead={
          arranged && menus ? (
            <ArrangeMenu arrangement={arranged} />
          ) : arranged && profileSettings ? (
            <ProfileArrangeMenu bookcase={profileSettings} choices={pinChoices(sections, pinned ?? [])} />
          ) : arranged ? (
            // A profile: the owner chose the arrangement.
            <span className="text-ink-faint">Arranged by {ARRANGE_LABELS[arranged.by].toLowerCase()}</span>
          ) : openStack || openSeries ? (
            <Link href={bookcaseHref(base, { view, kind, own: menus })} className="font-medium text-ink-muted transition-colors hover:text-ink">
              ← {menus ? "Your library" : "The whole bookcase"}
            </Link>
          ) : (
            <div className="flex items-center gap-2">
              <span className="text-ink-faint">Sort</span>
              <SortLinks current={sort} sorts={selected || menus ? SORTS : GENERAL_SORTS} hrefFor={(s) => href({ sort: s })} />
            </div>
          )
        }
        searchBox={
          search && (
            <form action={base} role="search" className="relative">
              {selected && <input type="hidden" name="shelf" value={selected.id} />}
              {search.status && <input type="hidden" name="status" value={search.status} />}
              {search.tag && <input type="hidden" name="tag" value={search.tag} />}
              {kind && <input type="hidden" name="type" value={kind} />}
              {sort !== defaultSort(!!selected || menus) && <input type="hidden" name="sort" value={sort} />}
              {view !== "covers" && <input type="hidden" name="view" value={view} />}
              <input
                type="search"
                name="q"
                defaultValue={search.query}
                key={search.query}
                placeholder="Search by title, author or series"
                aria-label="Search your books"
                enterKeyHint="search"
                className="h-11 w-full min-w-0 rounded-full border border-line bg-surface-sunken pr-4 pl-10 text-base text-ink placeholder:text-ink-faint hover:border-line-strong focus:border-focus sm:h-9 sm:text-sm"
              />
              {/* Return searches; the magnifier says what the box is for and can be pressed too. */}
              <button type="submit" aria-label="Search" className="absolute inset-y-0 left-0 grid w-10 place-items-center text-ink-faint hover:text-ink">
                <svg aria-hidden viewBox="0 0 20 20" className="size-4" fill="none" stroke="currentColor" strokeWidth="2" strokeLinecap="round">
                  <circle cx="9" cy="9" r="5.5" />
                  <path d="m13.5 13.5 3.5 3.5" />
                </svg>
              </button>
            </form>
          )
        }
      >
        {search && (
          // Status and your own tags (only you see them) narrow the Library from one menu.
          <Popover
            ariaLabel={search.status || search.tag ? `Filter: ${[search.status && STATUS_TITLES[search.status], search.tag].filter(Boolean).join(", ")}` : "Filter"}
            buttonClassName={cn(pill, "h-9", search.status || search.tag ? pillOn : pillOff)}
            label={
              <>
                {/* On a phone the button stays short (a dot says a filter is on), so the row stays one line. */}
                <span className="sm:hidden">Filter</span>
                {(search.status || search.tag) && <span aria-hidden className="size-1.5 rounded-full bg-current sm:hidden" />}
                <span className="max-sm:hidden">{[search.status && STATUS_TITLES[search.status], search.tag].filter(Boolean).join(", ") || "Filter"}</span>
                <svg aria-hidden viewBox="0 0 20 20" className="size-3.5 max-sm:hidden" fill="none" stroke="currentColor" strokeWidth="2" strokeLinecap="round" strokeLinejoin="round">
                  <path d="m5 7.5 5 5 5-5" />
                </svg>
              </>
            }
          >
            <div role="group" aria-label="Status">
              <p className={menuHeading}>Status</p>
              {([null, ...STATUS_FILTERS] as const).map((s) => (
                <Link
                  key={s ?? "any"}
                  role="menuitemradio"
                  aria-checked={search.status === s}
                  href={bookcaseHref(base, { view, sort, shelf: selected?.id ?? null, query: search.query, status: s, tag: search.tag, kind, own: menus })}
                  className={menuItem}
                >
                  {s ? STATUS_TITLES[s] : "Any status"}
                  {search.status === s && <Check />}
                </Link>
              ))}
            </div>
            {!!search.tags?.length && (
              <div role="group" aria-label="Your tags" className="mt-1 border-t border-line pt-1">
                <p className={menuHeading}>Your tags</p>
                {[null, ...search.tags].map((t) => (
                  <Link
                    key={t?.tag ?? ""}
                    role="menuitemradio"
                    aria-checked={(search.tag ?? null) === (t?.tag ?? null)}
                    href={bookcaseHref(base, { view, sort, shelf: selected?.id ?? null, query: search.query, status: search.status, tag: t?.tag ?? null, kind, own: menus })}
                    className={menuItem}
                  >
                    <span>
                      {t ? t.tag : "Any tag"} {t && <span className="text-ink-faint">{t.books}</span>}
                    </span>
                    {(search.tag ?? null) === (t?.tag ?? null) && <Check />}
                  </Link>
                ))}
              </div>
            )}
          </Popover>
        )}
        {offerKinds && (
          <div role="group" aria-label="Books or comics" className="glass inline-flex rounded-full border border-line p-0.5">
            {([null, ...KINDS] as const).map((k) => (
              <Link
                key={k ?? "all"}
                href={href({ kind: k })}
                aria-current={kind === k ? "true" : undefined}
                className={cn(
                  "rounded-full px-3 py-1 font-medium transition-colors",
                  kind === k ? "bg-surface-sunken text-ink" : "text-ink-muted hover:text-ink",
                )}
              >
                {k ? KIND_LABELS[k] : "All"}
              </Link>
            ))}
          </div>
        )}
        {menus && <SelectToggle />}
        <div role="group" aria-label="View" className="glass inline-flex rounded-full border border-line p-0.5">
          {(["covers", "spines", "list"] as const).map((v) => (
            <Link
              key={v}
              href={href({ view: v })}
              aria-current={view === v ? "true" : undefined}
              className={cn(
                "inline-flex h-8 items-center rounded-full px-3 font-medium transition-colors",
                view === v ? "bg-surface-sunken text-ink" : "text-ink-muted hover:text-ink",
              )}
            >
              <span className="max-sm:sr-only">{VIEW_LABELS[v]}</span>
              <svg aria-hidden viewBox="0 0 20 20" className="size-4 sm:hidden" fill="none" stroke="currentColor" strokeWidth="1.8" strokeLinecap="round" strokeLinejoin="round">
                {v === "covers" ? (
                  <path d="M4 4h5v5H4zM11 4h5v5h-5zM4 11h5v5H4zM11 11h5v5h-5z" />
                ) : v === "spines" ? (
                  <path d="M4 4.5h2.5v11H4zM8.5 3h2.5v12.5H8.5zM13 5.5l2.4-.6 2.6 10-2.4.6zM2.5 15.5h15" />
                ) : (
                  <path d="M4 5.5h12M4 10h12M4 14.5h12" />
                )}
              </svg>
            </Link>
          ))}
        </div>
      </LibraryTools>
      {search && searching && (
        <p className="-mt-2 text-sm text-ink-muted" role="status">
          {entries.length === 0 ? "No books match." : `${countLabel(entries.length, kind)} of ${search.total} match.`}{" "}
          <Link href={bookcaseHref(base, { view, sort, shelf: selected?.id ?? null, kind, own: menus })} className="font-medium text-ink underline underline-offset-2">
            Clear
          </Link>
          {/* Your own Library has nothing by that name: the rest (books to add, authors, people) is one tap away. */}
          {menus && entries.length === 0 && search.query && (
            <>
              {" · "}
              <Link href={`/search?${new URLSearchParams({ q: search.query })}`} className="font-medium text-ink underline underline-offset-2">
                Search everything for “{search.query}”
              </Link>
            </>
          )}
        </p>
      )}

      {selected?.description && <p className="max-w-prose text-ink-muted">{selected.description}</p>}
      {(menus || profileSettings) && arranged?.by === "genre" && !filtering && (
        <GenreCatchUp
          waiting={entries.filter((e) => needsGenreLookup(e.book)).length}
          unknown={sections.find((s) => s.key === NO_GENRE_KEY)?.entries.length ?? 0}
        />
      )}

      {sections.length === 0 || sections.every((s) => s.entries.length === 0) ? (
        <p className="rounded-2xl border border-dashed border-line px-5 py-10 text-center text-sm text-ink-muted">
          {searching
            ? "Nothing in your library matches. Try fewer words, or another status."
            : selected
              ? `No ${kind === "comics" ? "comics" : "books"} on this shelf yet.${kind ? "" : " Add them from a book's page."}`
              : `No ${kind === "comics" ? "comics" : "books"} here yet.`}
        </p>
      ) : (
        sections.map((section) => (
          <SectionBox key={section.key} drops={!!menus} keepsakes={dragging} sectionKey={section.key} title={section.title} aria-labelledby={`shelf-${section.key}`} className="flex flex-col gap-4">
            <SectionFold
              sectionKey={section.key}
              title={section.title}
              count={section.count ?? (section.series ? section.series.summary : countLabel(section.entries.length, kind))}
              countMuted={!!section.series}
              foldable={foldable}
              initiallyCollapsed={folded.has(section.key)}
              store={foldStore}
            >
              {itemsOf(section).length === 0 && !section.series?.missing.length ? null : view === "spines" && section.key !== FACE_OUT_SECTION ? (
                <SpineShelf shelf={shelved ? shelfLook?.shelf : undefined} style={shelved && shelfLook ? shelfVars(shelfLook.shelf) : undefined}>
                  {standingIn(section).map((tile) => {
                    if (tile.kind === "keepsake")
                      return (
                        <li key={`keepsake-${tile.keepsake}`} data-keepsake={tile.keepsake} className={cn("spine-keepsake", tile.rest && "spine-keepsake-last")}>
                          {keepsakeButton(tile.keepsake, section.key, true)}
                        </li>
                      );
                    if (tile.kind === "missing") {
                      const m = tile.book;
                      return (
                        <li key={m.id} data-tile={tile.id}>
                          <MissingSpine href={`/books/${m.id}`} title={m.title} position={m.position ?? null} layout={spineLayout({ title: m.title, pages: spinePages(null, null) })} />
                        </li>
                      );
                    }
                    const { item } = tile;
                    return item.kind === "stack" ? (
                      <li key={item.id} data-tile={tile.id}>
                        {item.series ? (
                          <SpineStack href={tileHref(item)} name={item.name} entries={item.entries} palettes={palettes} />
                        ) : (
                          <StackDropTarget stackId={item.id} memberId={item.entries[0].id}>
                            <SpineStack href={tileHref(item)} name={item.name} entries={item.entries} palettes={palettes} />
                          </StackDropTarget>
                        )}
                      </li>
                    ) : (
                      <li key={item.entry.id} data-tile={tile.id}>
                        {withMenu(
                          item.entry,
                          <SpineLink
                            href={`/books/${item.entry.book.id}`}
                            label={spineLabel(item.entry, section.series ? seriesNumber(item.entry) : null)}
                            title={item.entry.book.title}
                            layout={layoutOf(item.entry)}
                            palette={item.entry.book.cover_url ? palettes?.[item.entry.book.cover_url] : null}
                          />,
                          arrangeFor(section),
                          true,
                        )}
                      </li>
                    );
                  })}
                </SpineShelf>
              ) : view === "list" ? (
                <ul className="flex flex-col divide-y divide-line">
                  {itemsOf(section).map((item) =>
                    item.kind === "stack" ? (
                      <li key={item.id}>
                        {item.series ? (
                          <StackRow href={tileHref(item)} name={item.name} entries={item.entries} />
                        ) : (
                          <StackDropTarget stackId={item.id} memberId={item.entries[0].id}>
                            <StackRow href={tileHref(item)} name={item.name} entries={item.entries} />
                          </StackDropTarget>
                        )}
                      </li>
                    ) : (
                      <li key={item.entry.id}>
                        {withMenu(
                          item.entry,
                          <ShelfItem entry={item.entry} estimate={estimates?.[item.entry.id]} today={today} caption={captionOf(item.entry)} />,
                          arrangeFor(section),
                        )}
                      </li>
                    ),
                  )}
                  {section.series?.missing.map((m) => (
                    <li key={m.id}>
                      <Link href={`/books/${m.id}`} className="flex items-center justify-between gap-3 py-3 text-sm text-ink-muted hover:text-ink">
                        <span>
                          {m.position != null && <span className="text-ink-faint">#{m.position} </span>}
                          {m.title}
                        </span>
                        <span className="shrink-0 font-medium text-ink">+ Add</span>
                      </Link>
                    </li>
                  ))}
                </ul>
              ) : (
                <ul
                  className={cn("cover-shelf grid grid-cols-3 gap-x-4 gap-y-7 sm:grid-cols-4 md:grid-cols-5 lg:grid-cols-6", shelved && "shelved")}
                  data-shelf-tiles
                  data-shelf={shelved ? shelfLook?.shelf : undefined}
                  style={shelved && shelfLook ? shelfVars(shelfLook.shelf) : undefined}
                >
                  {standingIn(section).map((tile) => {
                    if (tile.kind === "keepsake")
                      return (
                        // The ones after the last book: in a row of keepsakes alone, the row is as tall as
                        // its tallest, so each says how tall it and the ones after it are (the row's first decides).
                        <li
                          key={`keepsake-${tile.keepsake}`}
                          data-keepsake={tile.keepsake}
                          className={tile.rest ? "keepsake-li" : undefined}
                          style={tile.rest ? ({ "--keepsake-shape": `1 / ${keepsakeStand(tile.rest)}` } as React.CSSProperties) : undefined}
                        >
                          {plank}
                          {keepsakeButton(tile.keepsake, section.key)}
                        </li>
                      );
                    if (tile.kind === "missing")
                      return (
                        <li key={tile.id} data-tile={tile.id}>
                          {plank}
                          <MissingTile book={tile.book} />
                        </li>
                      );
                    const { item } = tile;
                    return item.kind === "stack" ? (
                      <li key={item.id} data-tile={tile.id}>
                        {plank}
                        {item.series ? (
                          <StackTile href={tileHref(item)} name={item.name} entries={item.entries} />
                        ) : (
                          <StackDropTarget stackId={item.id} memberId={item.entries[0].id}>
                            <StackTile href={tileHref(item)} name={item.name} entries={item.entries} />
                          </StackDropTarget>
                        )}
                      </li>
                    ) : (
                      <li key={item.entry.id} data-tile={tile.id}>
                        {plank}
                        {withMenu(
                          item.entry,
                          <CoverTile
                            entry={item.entry}
                            caption={section.series ? (seriesNumber(item.entry) != null ? `#${seriesNumber(item.entry)}` : null) : captionOf(item.entry)}
                          />,
                          arrangeFor(section),
                        )}
                      </li>
                    );
                  })}
                </ul>
              )}
              {layout?.[section.key]?.elsewhere.map((stack) => (
                <Link
                  key={stack.id}
                  href={tileHref(stack)}
                  className="mt-1 inline-flex items-start gap-2 self-start text-sm text-ink-muted transition-colors hover:text-ink"
                >
                  <StackGlyph />
                  {elsewhereLabel(stack, itemsOf(section).length === 0, sections.find((s) => s.key === stack.home)?.title ?? null, kind, menus)}
                </Link>
              ))}
            </SectionFold>
          </SectionBox>
        ))
      )}
    </div>
  );

  const bookcase =
    dragging && shelfLook ? (
      <KeepsakeDragProvider keepsakes={shelfLook.keepsakes} spots={shelfLook.spots} sections={keepsakeShelves.map((s) => s.key)}>
        {body}
      </KeepsakeDragProvider>
    ) : (
      body
    );
  return menus ? (
    <LibraryProvider
      // Stacks hold books of one status (Read books of any year), whatever the sort.
      stackGroupOf={stacking || openStack ? Object.fromEntries(entries.map((e) => [e.id, stackGroupKey(e)] as const)) : undefined}
      shelves={collections.map((c) => ({ id: c.id, name: c.name }))}
    >
      {bookcase}
    </LibraryProvider>
  ) : (
    bookcase
  );
}

function SortLinks({
  current,
  sorts,
  hrefFor,
}: {
  current: BookcaseSort;
  sorts: readonly BookcaseSort[];
  hrefFor: (s: BookcaseSort) => string;
}) {
  return (
    <span role="group" aria-label="Sort" className="flex flex-wrap gap-1">
      {sorts.map((s) => (
        <Link
          key={s}
          href={hrefFor(s)}
          aria-current={s === current ? "true" : undefined}
          className={cn(
            "rounded-full px-2.5 py-1 transition-colors",
            s === current ? "bg-accent-soft font-medium text-accent" : "text-ink-muted hover:text-ink",
          )}
        >
          {SORT_LABELS[s]}
        </Link>
      ))}
    </span>
  );
}

const VIEW_LABELS: Record<BookcaseView, string> = { covers: "Covers", spines: "Spines", list: "List" };

/** How a book's spine is drawn: its pages (the copy's, else the catalog's), title, author and genre. */
function layoutOf(entry: Entry) {
  return spineLayout({ title: entry.book.title, author: entry.book.authors[0], pages: spinePages(entry.total_pages, entry.book.page_count), genre: genreOf(entry) });
}

/** What a spine says to a screen reader: the whole title, author, place in the series and rating. */
function spineLabel(entry: Entry, number: number | null): string {
  const { book } = entry;
  return [
    `${number != null ? `#${number} ` : ""}${book.title}${book.authors[0] ? ` by ${book.authors[0]}` : ""}`,
    entry.rating != null ? `rated ${entry.rating / 2} of 5` : null,
  ]
    .filter(Boolean)
    .join(", ");
}

/** A stack on a spine shelf: its books side by side, opening the stack. */
function SpineStack({ href, name, entries, palettes }: { href: string; name: string; entries: Entry[]; palettes?: Record<string, SpinePalette> }) {
  const years = stackYears(entries);
  const label = `${name}: ${countLabel(entries.length)}${years ? `, read ${years}` : ""}`;
  return (
    <Link href={href} title={label} aria-label={label} className="spine-stack">
      {entries.slice(0, 12).map((e) => (
        <SpineFace key={e.id} title={e.book.title} layout={layoutOf(e)} palette={e.book.cover_url ? palettes?.[e.book.cover_url] : null} />
      ))}
    </Link>
  );
}

function seriesNumber(entry: Entry): number | null {
  return seriesOf(entry)?.position ?? null;
}

/** A book of the series you don't have yet: a faint slot that opens the book to add it. */
function MissingTile({ book }: { book: MissingBook }) {
  return (
    <Link href={`/books/${book.id}`} className="group flex flex-col gap-2" title={`Add ${book.title}`}>
      <span className="shelf-stand flex aspect-[2/3] w-full flex-col items-center justify-center gap-1.5 rounded-md border-[1.5px] border-dashed border-line-strong p-2 text-center text-xs text-ink-muted transition-colors group-hover:border-ink-muted group-hover:text-ink">
        {book.position != null && <span className="text-ink-faint">#{book.position}</span>}
        <span className="line-clamp-3">{book.title}</span>
        <span className="font-semibold text-ink">+ Add</span>
      </span>
      <span className="text-xs text-ink-faint">Not in your library</span>
    </Link>
  );
}

/** One book standing on the shelf: cover, a soft shadow below, then progress or rating. */
function CoverTile({ entry, caption = null }: { entry: Entry; caption?: string | null }) {
  const { book } = entry;
  return (
    <Link
      href={`/books/${book.id}`}
      className="group flex flex-col gap-2"
      title={`${book.title}${book.authors[0] ? ` by ${book.authors[0]}` : ""}`}
    >
      <span className="shelf-stand relative block">
        <BookCover
          title={book.title}
          authors={book.authors}
          src={book.cover_url}
          className="w-full transition-transform duration-200 group-hover:-translate-y-1 group-focus-visible:-translate-y-1"
        />
        <span aria-hidden className="shelf-shadow absolute inset-x-[8%] -bottom-1.5 h-3 rounded-full bg-black/35 blur-md" />
      </span>
      {caption && <span className="-mb-1 text-xs text-ink-faint">{caption}</span>}
      {entry.status === "reading" ? (
        <ProgressBar value={entry.progress_percent} label={`${book.title} progress`} className="h-1" />
      ) : entry.rating != null ? (
        <Stars rating={entry.rating} starClassName="size-3" />
      ) : null}
    </Link>
  );
}

/** A stack in the Library: its first covers fanned out, its name and how many books. */
function StackTile({ href, name, entries }: { href: string; name: string; entries: Entry[] }) {
  const shown = entries.slice(0, 3);
  const years = stackYears(entries);
  return (
    <Link
      href={href}
      className="group flex flex-col gap-2"
      title={`${name}: ${countLabel(entries.length)}${years ? `, read ${years}` : ""}`}
    >
      <span className="shelf-stand relative block aspect-[2/3]">
        {shown
          .map((e, i) => (
            <span
              key={e.id}
              className="absolute inset-0 origin-bottom-left transition-transform duration-200 group-hover:-translate-y-1"
              // The first book is the front cover, standing on the shelf; the ones behind it
              // peek out to the right, leaning on their bottom corner (stackFan), so on a
              // board none of them floats above it.
              style={{ transform: stackFanTransform(i) }}
            >
              <BookCover title={e.book.title} authors={e.book.authors} src={e.book.cover_url} className="w-full shadow-lg" />
            </span>
          ))
          .reverse()}
        <span aria-hidden className="shelf-shadow absolute inset-x-[8%] -bottom-1.5 h-3 rounded-full bg-black/35 blur-md" />
      </span>
      <span className="flex items-baseline justify-between gap-2 text-xs">
        <span className="truncate font-medium text-ink">{name}</span>
        <span className="shrink-0 text-ink-faint">{entries.length}</span>
      </span>
      {years && <span className="-mt-1.5 text-xs text-ink-faint">{years}</span>}
    </Link>
  );
}

function StackRow({ href, name, entries }: { href: string; name: string; entries: Entry[] }) {
  return (
    <Link href={href} className="flex items-center gap-3 py-3">
      <span className="relative h-16 w-14 shrink-0">
        {entries
          .slice(0, 3)
          .map((e, i) => (
            <span key={e.id} className="absolute top-0 w-10" style={{ left: `${i * 6}px`, transform: `rotate(${(i - 1) * 4}deg)` }}>
              <BookCover title={e.book.title} authors={e.book.authors} src={e.book.cover_url} className="w-full shadow" />
            </span>
          ))
          .reverse()}
      </span>
      <span className="flex min-w-0 flex-col">
        <span className="truncate font-medium text-ink">{name}</span>
        <span className="text-sm text-ink-faint">
          Stack of {countLabel(entries.length)}
          {stackYears(entries) && `, read ${stackYears(entries)}`}
        </span>
      </span>
    </Link>
  );
}

/** Two offset cards: the mark for a stack. */
function StackGlyph() {
  return (
    <svg aria-hidden viewBox="0 0 16 16" className="mt-0.5 size-4 shrink-0" fill="none" stroke="currentColor" strokeWidth="1.5" strokeLinejoin="round">
      <rect x="2" y="5" width="8" height="9" rx="1.5" />
      <path d="M6 5V3.5A1.5 1.5 0 0 1 7.5 2h5A1.5 1.5 0 0 1 14 3.5v6a1.5 1.5 0 0 1-1.5 1.5H10" />
    </svg>
  );
}

/** A bookcase section; on your own Library a status or year section takes dropped books, and any takes your keepsakes. */
function SectionBox({
  drops,
  keepsakes,
  sectionKey,
  title,
  ...rest
}: { drops: boolean; keepsakes: boolean; sectionKey: string; title: string } & React.HTMLAttributes<HTMLElement>) {
  return drops && sectionTakesDrops(sectionKey) ? (
    <SectionDropTarget sectionKey={sectionKey} title={title} {...rest} />
  ) : keepsakes ? (
    <KeepsakeSection sectionKey={sectionKey} title={title} {...rest} />
  ) : (
    <section {...rest} />
  );
}
