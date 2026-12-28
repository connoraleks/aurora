import Link from "next/link";
import { LibraryBar } from "@/components/library-bar";
import { filterNames, LibraryFilterPanel, type LibraryFilter } from "@/components/library-filter-panel";
import { LibraryOptions } from "@/components/library-options";
import { LibraryViewPanel } from "@/components/library-view-panel";
import { ShelfMenu } from "@/components/shelf-menu";
import { BookMenu, type GiftFriend } from "@/components/book-menu";
import { StackMenu } from "@/components/stack-menu";
import {
  LibraryBook,
  LibraryProvider,
  PickStack,
  SectionDropTarget,
  StackDropTarget,
  type Arrange,
} from "@/components/library-dnd";
import { SortNote } from "@/components/my-order";
import { QuickAdd } from "@/components/quick-add";
import { SectionFold } from "@/components/section-fold";
import { ShelfItem } from "@/components/shelf-item";
import { Stars } from "@/components/star-rating";
import { BookCover, LitBook } from "@/components/ui/book-cover";
import { ProgressBar } from "@/components/ui/progress";
import {
  bookcaseHref,
  bookcaseSections,
  countLabel,
  defaultSort,
  SORT_LABELS,
  GENERAL_SORTS,
  elsewhereLabel,
  libraryLayout,
  sectionsFold,
  sectionTakesDrops,
  sharedSeries,
  SORT_NOTES,
  sortEntries,
  stackGroupKey,
  stackOrder,
  stackFanTransform,
  stackYears,
  USE_MY_ORDER,
  type BookcaseKind,
  type BookcaseSection,
  type BookcaseSort,
  type BookcaseStatus,
  type BookcaseView,
  FACE_OUT_SECTION,
  type SectionItem,
} from "@/domain/bookcase";
import { ARRANGE_LABELS, arrangedSections, NO_GENRE_KEY, orderOffer, type LibraryArrangement } from "@/domain/arrangement";
import { GenreCatchUp } from "@/components/genre-catch-up";
import { ProfileArrangeMenu } from "@/components/profile-arrange-menu";
import { genreOf, needsGenreLookup } from "@/domain/genres";
import { pinChoices, pinSections, type ProfileBookcase } from "@/domain/profile-bookcase";
import type { TagCount } from "@/domain/book-tags";
import { DEFAULT_SHELF_LOOK, keepsakeGaps, keepsakeSpots, keepsakeStand, type Keepsake, type ShelfEdge, type ShelfLook } from "@/domain/shelf-look";
import { seriesGenres, seriesOf, seriesShelves, type MissingBook } from "@/domain/series-shelf";
import type { FinishEstimate } from "@/domain/stats";
import { lendMenu, type Borrowing, type LoanShelf, type MyCopy } from "@/domain/lending";
import type { BookRow, ShelfCollection, ShelfEntry } from "@/lib/data";
import { cn } from "@/lib/cn";
import { KeepsakeButton } from "./keepsake-card";
import { KeepsakeDragProvider, KeepsakeSection } from "./keepsake-dnd";
import { bookShelfLabel, keepsakeShelfLabel, labelWords, missingShelfLabel, stackRating, stackShelfLabel, type ShelfLabel } from "@/domain/shelf-label";
import { CoverReflection, ShelfEdgeLabel, ShelfPlank, ThinName } from "./shelf-look";
import { CoverShelf, ShelfTile } from "./shelf-tile";
import { MissingSpine, SpineFace, SpineLink, SpineShelf } from "./spine-shelf";
import { canGive } from "@/domain/give-a-book";
import { spineLayout, spinePages, type SpineLayout, type SpinePalette } from "@/domain/spines";

type Entry = ShelfEntry & { book: BookRow };

/** One tile of a section: a book or stack, an empty series slot, or a keepsake. `rest`: standing after the last book, it and the keepsakes after it. */
type Standing =
  | { kind: "item"; id: string; item: SectionItem<Entry> }
  | { kind: "missing"; id: string; book: MissingBook }
  | { kind: "keepsake"; keepsake: Keepsake; rest: Keepsake[] | null };

/**
 * A reader's books as a bookcase: covers standing on shelves (or a list), grouped into
 * reading now, read (by year), want to read and didn't finish, with their custom shelves as
 * filters. Used for your own Shelf page and for a profile, which is what friends see.
 */
/** Nothing lent and nothing borrowed. */
const NOT_LENDING: { lending: MyCopy[]; borrowing: Borrowing[] } = { lending: [], borrowing: [] };

export function Bookcase({
  entries,
  collections,
  base,
  view,
  sort,
  shelfId,
  estimates,
  today,
  lead,
  action,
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
  ownDates,
  giveTo,
  loans = [],
  lends = NOT_LENDING,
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
  /** Your Library's top row: My books / Discover at one end, Add a book at the other. Wide windows put the shelf's name, search and options between them. */
  lead?: React.ReactNode;
  action?: React.ReactNode;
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
   * How the whole bookcase is arranged (Group by, Stack series, Sort by): your own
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
  /**
   * Your own profile: the day you finished each book (by entry id), which `entries` may not
   * say (a profile can hide reading dates). A book dragged to another section goes by it.
   */
  ownDates?: Record<string, string | null>;
  /** A friend's profile: the books they want to read can be given to them, from the book menu. */
  giveTo?: GiftFriend;
  /** Your own Library: the Lending and Borrowed shelves, which fill themselves. `shelfId` opens one like any shelf. */
  loans?: LoanShelf[];
  /** Your own bookcase: what you lend and borrow, for "Lend this copy" in each book's menu. */
  lends?: { lending: MyCopy[]; borrowing: Borrowing[] };
}) {
  const selected = shelfId ? (collections.find((c) => c.id === shelfId) ?? null) : null;
  const loan = shelfId && !selected ? (loans.find((l) => l.id === shelfId) ?? null) : null;
  // The one shelf that's open, yours or one that fills itself, as the address names it.
  const openId = selected?.id ?? loan?.id ?? null;
  const byId = new Map(entries.map((e) => [e.id, e]));
  // The Spines view: how each book's spine is drawn. A series' books match, so they share a genre.
  const spineGenres = view === "spines" ? seriesGenres(entries, genreOf) : new Map<string, string>();
  const layoutOf = (entry: Entry) => spineOf(entry, spineGenres);
  // Your whole Library goes by its arrangement, so a shelf's sort doesn't follow you back to it.
  // Lending and Borrowed have an order of their own.
  const hrefSort = (shelf: string | null | undefined) => ((menus || arrangement) && (!shelf || loans.some((l) => l.id === shelf)) ? undefined : sort);
  const href = (o: { view?: BookcaseView; sort?: BookcaseSort; shelf?: string | null; kind?: BookcaseKind | null }) => {
    const shelf = "shelf" in o ? o.shelf : openId;
    return bookcaseHref(base, { view, sort: hrefSort(shelf), query: search?.query, status: search?.status, tag: search?.tag, kind, own: menus, ...o, shelf });
  };
  const searching = !!search && (search.query !== "" || search.status != null || !!search.tag);
  // Showing part of each section (a search, a status, or only books or comics): your own
  // order and stacks can't be edited from there.
  const filtering = searching || kind != null;
  const filter: LibraryFilter = { status: search?.status ?? null, kind, tag: search?.tag ?? null };
  const openStack = stackId && stacks?.[stackId] != null ? { id: stackId, name: stacks[stackId] } : null;
  const openSeries =
    seriesKey && !openStack && !openId ? (seriesShelves(entries, missing).series.find((s) => s.keys.includes(seriesKey)) ?? null) : null;
  // The whole bookcase, arranged your way or the owner's (not one shelf, stack or series).
  const arranged = !openId && !openStack && !openSeries ? (arrangement ?? null) : null;
  // Fold sections on the whole Library; a search shows every match, folded or not.
  const foldable = !!collapsed && sectionsFold({ shelf: !!openId, stack: !!openStack || !!openSeries, searching });
  const folded = new Set(collapsed);

  /** The custom shelf a "My shelves" section shows. */
  const shelfOf = (key: string) => (arranged?.by === "shelves" ? (collections.find((c) => `shelf-${c.id}` === key) ?? null) : null);
  // Custom order: drag a cover onto another in the same section (or shelf) to rearrange. A
  // search shows only part of a section, so its order can't be saved from there. In any other
  // order a dropped book goes back, and `off` says why and what would let it stay.
  const off = ((): Arrange["off"] => {
    if (!menus || filtering || loan || openStack) return undefined;
    if (selected) return sort === "custom" ? undefined : { why: SORT_NOTES[sort], button: USE_MY_ORDER, order: { href: href({ sort: "custom" }) }, places: true };
    const offer = arranged && orderOffer(arranged);
    return offer ? { why: offer.why, button: offer.button, order: { arrangement: offer.arrangement }, places: offer.places } : undefined;
  })();
  // The same sections as they'd be in My order: a book is put where it was dropped in there.
  const inMyOrder = off?.places && arranged ? arrangedSections(entries, { ...arranged, order: "mine" }, { shelves: collections }) : null;
  const arrangeIn = (section: { key: string; entries: Entry[] }): Arrange | null => {
    const ids = (inMyOrder?.find((s) => s.key === section.key) ?? section).entries.map((e) => e.id);
    if (openStack) return menus ? { ids, shelfId: null, stackId: openStack.id } : null;
    if (!menus || filtering || loan || openSeries) return null;
    const shelf = selected ?? shelfOf(section.key);
    if (shelf) return { ids: shelf.entryIds.filter((id) => byId.has(id)), shelfId: shelf.id, off };
    if (sectionTakesDrops(section.key)) return { ids, shelfId: null, readShelf: section.key === "finished", off };
    return off && !off.places ? { ids, shelfId: null, off } : null;
  };
  // Once a section: every book of it carries the same one, and the page is sent it once.
  const arranges = new Map<string, Arrange | null>();
  const arrangeFor = (section: { key: string; entries: Entry[] }) => {
    if (!arranges.has(section.key)) arranges.set(section.key, arrangeIn(section));
    return arranges.get(section.key)!;
  };
  // On a profile the owner's stacks show too (read-only).
  const stacking = !!stacks && !openId && !openStack && !openSeries && !filtering;
  // Stack series also works on only your books or only your comics; a search shows every match.
  const seriesStacking = !!arranged?.stackSeries && !searching;
  const stackHref = (id: string) => `${base}?stack=${id}${view !== "covers" ? `&view=${view}` : ""}`;
  const seriesHref = (key: string) =>
    `${base}?series=${encodeURIComponent(key)}${kind ? `&type=${kind}` : ""}${view !== "covers" ? `&view=${view}` : ""}`;
  const tileHref = (stack: { id: string; series?: string }) => (stack.series ? seriesHref(stack.series) : stackHref(stack.id));

  // Your own bookcase: your Library, or your profile (where you set how others see it).
  const ownBookcase = menus || !!profileSettings;
  // Every book has the menu. Your own (Library and profile) opens at once with what the page
  // knows and can be dragged; someone else's asks whether the book is in your library.
  const withMenu = (entry: Entry, child: React.ReactNode, arrange: Arrange | null, compact = false) =>
    ownBookcase ? (
      <LibraryBook
        book={{
          entryId: entry.id,
          bookId: entry.book.id,
          status: entry.status,
          // A profile can hide when you read each book: the drag goes by the real date.
          finishedOn: ownDates ? (ownDates[entry.id] ?? null) : entry.finished_on,
          stackId: entry.stack_id,
        }}
        arrange={arrange}
        vertical={view === "list"}
      >
        <BookMenu
          bookId={entry.book.id}
          title={entry.book.title}
          known={{
            entry: { id: entry.id, status: entry.status, inStack: !!entry.stack_id && !!stacks?.[entry.stack_id], lend: lendMenu({ id: entry.id, bookId: entry.book.id, status: entry.status, format: entry.format }, lends.lending, lends.borrowing) },
            shelves: collections.map((c) => ({ id: c.id, name: c.name, on: c.entryIds.includes(entry.id) })),
          }}
          compact={compact}
          row={view === "list"}
        >
          {child}
        </BookMenu>
      </LibraryBook>
    ) : (
      <BookMenu
        bookId={entry.book.id}
        title={entry.book.title}
        giveTo={giveTo && canGive(entry) ? giveTo : undefined}
        compact={compact}
        row={view === "list"}
      >
        {child}
      </BookMenu>
    );
  /** A book of a series that isn't in the owner's library: the menu adds it to yours. */
  const missingMenu = (book: MissingBook, child: React.ReactNode, compact = false) => (
    // Your own series: it's known not to be in your library, so the menu opens at once.
    <BookMenu bookId={book.id} title={book.title} known={ownBookcase ? { entry: null, shelves: [] } : undefined} compact={compact}>
      {child}
    </BookMenu>
  );
  /** A stack tile: one you made has a menu to rename it or take its books out, like the stack's own page. */
  const stackTile = (item: Extract<SectionItem<Entry>, { kind: "stack" }>, child: React.ReactNode, compact = false) =>
    !menus ? (
      child
    ) : (
      <PickStack entryIds={item.entries.map((e) => e.id)}>
        {item.series ? (
          child
        ) : (
          <StackDropTarget stackId={item.id} memberId={item.entries[0].id}>
            <StackMenu id={item.id} name={item.name} count={item.entries.length} href={tileHref(item)} compact={compact}>
              {child}
            </StackMenu>
          </StackDropTarget>
        )}
      </PickStack>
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
          series: { key: openSeries.key, summary: openSeries.summary, missing: openSeries.missing },
        },
      ]
    : loan
    ? loan.groups.map((g) => ({ key: g.key, title: g.title, entries: g.entryIds.map((id) => byId.get(id)).filter((e): e is Entry => !!e) })).filter((g) => g.entries.length > 0)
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
  const edge = shelved ? shelfLook.edge : null;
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
        look={shelfLook ?? DEFAULT_SHELF_LOOK}
        standsOn={section}
        chosen={chosen && keepsakeShelves.some((s) => s.key === chosen) ? chosen : null}
        shelves={keepsakeShelves}
        spines={spines}
      />
    );
  };
  // Inside an open stack: each book's number in the series, and the year it was read when
  // the stack reaches across years.
  const stackBooks = openStack ? (sections[0]?.entries ?? []) : [];
  const numbered = !!openStack && sharedSeries(stackBooks) != null;
  const dated = !!openStack && stackYears(stackBooks) != null;
  const noteOf = (entry: Entry): BookNote => ({
    number: numbered ? seriesNumber(entry) : null,
    year: dated && entry.status === "finished" && entry.finished_on ? entry.finished_on.slice(0, 4) : null,
  });
  const captionOf = (entry: Entry): string | null => (loan?.labels[entry.id] ? labelWords(loan.labels[entry.id]) : noteText(noteOf(entry)));

  // Your own keepsakes can be dragged wherever they show.
  const dragging = ownBookcase && keepsakesOf.size > 0 && !!shelfLook?.keepsakes.length;

  // The shelf's name at the top names it, so an open shelf has no heading of its own. Your
  // own counts are whole shelves, filtered or not; the line under the bar says what's showing.
  const countOn = (c: { entryIds: string[] }) => (search ? c.entryIds.length : c.entryIds.filter((id) => byId.has(id)).length);
  const idsOf = (l: LoanShelf) => l.groups.flatMap((g) => g.entryIds);
  const openIds = selected?.entryIds ?? (loan ? idsOf(loan) : null);
  const total = openIds ? countOn({ entryIds: openIds }) : (search?.total ?? entries.length);
  const showing = openIds ? openIds.filter((id) => byId.has(id)).length : entries.length;
  const names = filterNames(filter);
  const clearHref = bookcaseHref(base, { view, sort: hrefSort(openId), shelf: openId, own: menus });

  const body = (
    <div className="flex flex-col gap-5">
      {/* Two rows on a phone: the tabs and Add a book, then the open shelf's name (tap it for
          the others), search and one options button. Wide windows make it one row; the reading
          flow follows what's on screen. */}
      <div className="flex flex-wrap items-center gap-x-3 gap-y-2.5 [reading-flow:flex-visual] lg:gap-x-5">
        {lead}
        {action && <div className="ml-auto lg:order-2 lg:ml-0">{action}</div>}
        <div className={cn("flex w-full min-w-0 items-center gap-2", lead && "lg:order-1 lg:w-auto lg:flex-1")}>
          <LibraryBar
            key={search?.query}
            name={
              openStack || openSeries ? (
                <Link href={bookcaseHref(base, { view, kind, own: menus })} className="tap-target text-sm font-medium text-ink-muted transition-colors hover:text-ink">
                  ← {menus ? "Your library" : "The whole bookcase"}
                </Link>
              ) : (
                <ShelfMenu
                  all={{ name: kind === "comics" && !search ? "All comics" : "All books", count: search?.total ?? entries.length, href: href({ shelf: null }) }}
                  shelves={collections.map((c) => ({ id: c.id, name: c.name, description: c.description, count: countOn(c), href: href({ shelf: c.id }) }))}
                  loans={loans.map((l) => ({ id: l.id, name: l.name, count: countOn({ entryIds: idsOf(l) }), href: href({ shelf: l.id }) }))}
                  openId={openId}
                  own={menus}
                />
              )
            }
            search={
              search && !openStack && !openSeries
                ? {
                    query: search.query,
                    action: base,
                    placeholder: openId ? `Search ${(selected ?? loan)!.name}` : "Search your books",
                    // What the page keeps while searching.
                    keep: {
                      shelf: openId,
                      status: search.status,
                      tag: search.tag,
                      type: kind,
                      sort: !loan && sort !== defaultSort(!!selected || menus) ? sort : null,
                      view: view !== "covers" ? view : null,
                    },
                    closeHref: bookcaseHref(base, { view, sort: hrefSort(openId), shelf: openId, own: menus, ...filter }),
                  }
                : undefined
            }
          >
            {arranged && profileSettings && <ProfileArrangeMenu bookcase={profileSettings} choices={pinChoices(sections, pinned ?? [])} />}
            <LibraryOptions
              on={names}
              filter={
                (search || offerKinds) && (
                  <LibraryFilterPanel
                    filter={filter}
                    statuses={!!search}
                    kinds={offerKinds}
                    tags={search?.tags}
                    hrefFor={(f) => bookcaseHref(base, { view, sort: hrefSort(openId), shelf: openId, query: search?.query, own: menus, ...f })}
                  />
                )
              }
              view={
                <LibraryViewPanel
                  view={view}
                  viewHrefs={{ covers: href({ view: "covers" }), spines: href({ view: "spines" }), list: href({ view: "list" }) }}
                  arrangement={arranged && menus ? arranged : undefined}
                  sorts={
                    selected || (!arranged && !openStack && !openSeries && !loan)
                      ? (selected || menus ? (["custom", ...GENERAL_SORTS] as const) : GENERAL_SORTS).map((s) => ({ label: SORT_LABELS[s], href: href({ sort: s }), on: s === sort }))
                      : undefined
                  }
                  look={menus ? shelfLook : undefined}
                  select={menus}
                  // A profile: the owner chose the arrangement.
                  note={arranged && !menus && !profileSettings ? `Grouped by ${ARRANGE_LABELS[arranged.by].toLowerCase()}` : undefined}
                />
              }
            />
          </LibraryBar>
        </div>
      </div>
      {filtering && (
        <p className="-mt-2 text-sm text-ink-muted" role="status">
          {[search?.query && `“${search.query}”`, ...names].filter(Boolean).join(", ")}: {search ? `${showing} of ${countLabel(total)}` : countLabel(showing)}{" "}
          <Link href={clearHref} className="tap-target ml-1 font-medium text-ink underline underline-offset-2">
            Clear
          </Link>
          {/* Your own Library has nothing by that name: the rest (books to add, authors, people) is one tap away. */}
          {menus && showing === 0 && search?.query && (
            <>
              {" · "}
              <Link href={`/search?${new URLSearchParams({ q: search.query })}`} className="font-medium text-ink underline underline-offset-2">
                Search everything for “{search.query}”
              </Link>
            </>
          )}
        </p>
      )}

      {off?.places && entries.length > 1 && <SortNote why={off.why} to={off.order} />}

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
            ? search.query
              ? `Nothing ${openId ? "on this shelf" : "in your library"} matches. Try fewer words${names.length ? ", or clear the filter" : ""}.`
              : `Nothing ${openId ? "on this shelf" : "in your library"} matches that filter.`
            : selected
              ? `No ${kind === "comics" ? "comics" : "books"} on this shelf yet.${kind || !menus ? "" : " Tap Add books to fill it."}`
              : `No ${kind === "comics" ? "comics" : "books"} here yet.`}
          </p>
      ) : (
        sections.map((section) => (
          <SectionBox key={section.key} drops={ownBookcase} keepsakes={dragging} sectionKey={section.key} title={section.title} aria-labelledby={`shelf-${section.key}`} className="flex flex-col gap-4">
            <SectionFold
              sectionKey={section.key}
              title={section.title}
              count={section.count ?? (section.series ? section.series.summary : countLabel(section.entries.length, kind))}
              countMuted={!!section.series}
              foldable={foldable}
              initiallyCollapsed={folded.has(section.key)}
              store={foldStore}
              named={!!selected}
            >
              {itemsOf(section).length === 0 && !section.series?.missing.length ? null : view === "spines" && section.key !== FACE_OUT_SECTION ? (
                <SpineShelf look={shelfLook}>
                  {standingIn(section).map((tile) => {
                    if (tile.kind === "keepsake")
                      return (
                        <li key={`keepsake-${tile.keepsake}`} data-keepsake={tile.keepsake} className={cn("spine-keepsake relative", tile.rest && "spine-keepsake-last")}>
                          {keepsakeButton(tile.keepsake, section.key, true)}
                        </li>
                      );
                    if (tile.kind === "missing") {
                      const m = tile.book;
                      return (
                        <li key={m.id} data-tile={tile.id}>
                          {missingMenu(
                            m,
                            <MissingSpine href={`/books/${m.id}`} title={m.title} position={m.position ?? null} layout={spineLayout({ title: m.title, pages: spinePages(null, null), series: section.series?.key })} />,
                            true,
                          )}
                        </li>
                      );
                    }
                    const { item } = tile;
                    return item.kind === "stack" ? (
                      <li key={item.id} data-tile={tile.id}>
                        {stackTile(item, <SpineStack href={tileHref(item)} name={item.name} entries={item.entries} layoutOf={layoutOf} palettes={palettes} />, true)}
                      </li>
                    ) : (
                      <li key={item.entry.id} data-tile={tile.id}>
                        {withMenu(
                          item.entry,
                          <SpineLink
                            href={`/books/${item.entry.book.id}`}
                            label={spineLabel(item.entry, section.series ? seriesNumber(item.entry) : null, loan?.labels[item.entry.id])}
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
                        {stackTile(item, <StackRow href={tileHref(item)} name={item.name} entries={item.entries} />, true)}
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
                      {missingMenu(
                        m,
                        <div className="flex items-center justify-between gap-3 text-sm">
                          <Link href={`/books/${m.id}`} className="min-w-0 flex-1 py-3 text-ink-muted hover:text-ink">
                            {m.position != null && <span className="text-ink-faint">#{m.position} </span>}
                            {m.title}
                          </Link>
                          <QuickAdd bookId={m.id} title={m.title} className="tap-target shrink-0 font-medium text-ink" />
                        </div>,
                        true,
                      )}
                    </li>
                  ))}
                </ul>
              ) : (
                <CoverShelf look={shelfLook}>
                  {standingIn(section).map((tile) => {
                    if (tile.kind === "keepsake")
                      return (
                        // The ones after the last book: in a row of keepsakes alone, the row is as tall as
                        // its tallest, so each says how tall it and the ones after it are (the row's first decides).
                        <li
                          key={`keepsake-${tile.keepsake}`}
                          data-keepsake={tile.keepsake}
                          className={cn("relative", tile.rest && "keepsake-li")}
                          style={tile.rest ? ({ "--keepsake-shape": `1 / ${keepsakeStand(tile.rest)}` } as React.CSSProperties) : undefined}
                        >
                          {plank}
                          {keepsakeButton(tile.keepsake, section.key)}
                          {edge === "labels" && <ShelfEdgeLabel label={keepsakeShelfLabel(tile.keepsake)} named />}
                        </li>
                      );
                    if (tile.kind === "missing")
                      return (
                        <li key={tile.id} data-tile={tile.id}>
                          {plank}
                          {missingMenu(tile.book, <MissingTile book={tile.book} edge={edge} />)}
                        </li>
                      );
                    const { item } = tile;
                    return item.kind === "stack" ? (
                      <li key={item.id} data-tile={tile.id}>
                        {plank}
                        {stackTile(item, <StackTile href={tileHref(item)} name={item.name} entries={item.entries} edge={edge} />)}
                      </li>
                    ) : (
                      <li key={item.entry.id} data-tile={tile.id}>
                        {plank}
                        {withMenu(
                          item.entry,
                          <CoverTile
                            entry={item.entry}
                            note={section.series ? { number: seriesNumber(item.entry), year: null } : noteOf(item.entry)}
                            edge={edge}
                            label={loan?.labels[item.entry.id]}
                          />,
                          arrangeFor(section),
                        )}
                      </li>
                    );
                  })}
                </CoverShelf>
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
  return ownBookcase ? (
    <LibraryProvider
      // Stacks hold books of one status (Read books of any year), whatever the sort. Your
      // profile shows them as others see them: nothing stacks there.
      stackGroupOf={menus && (stacking || openStack) ? Object.fromEntries(entries.map((e) => [e.id, stackGroupKey(e)] as const)) : undefined}
      stackOf={menus ? Object.fromEntries(entries.flatMap((e) => (e.stack_id && stacks?.[e.stack_id] ? [[e.id, e.stack_id] as const] : []))) : undefined}
      shelves={collections.map((c) => ({ id: c.id, name: c.name }))}
      openStack={
        openStack && menus
          ? { ...openStack, ids: stackBooks.map((e) => e.id), ordered: !filtering && stackBooks.some((e) => (e.stack_position ?? 0) > 0) }
          : null
      }
    >
      {bookcase}
    </LibraryProvider>
  ) : (
    bookcase
  );
}

/** What a stack or a series says beside a book: its number there and the year it was read. */
type BookNote = { number: number | null; year: string | null };

function noteText({ number, year }: BookNote): string | null {
  return [number != null ? `#${number}` : null, year].filter(Boolean).join(" · ") || null;
}

/** How a book's spine is drawn: its pages (the copy's, else the catalog's), title, author, series and genre (its series' own, from `genres`). */
function spineOf(entry: Entry, genres: ReadonlyMap<string, string>) {
  const series = seriesOf(entry)?.key ?? null;
  return spineLayout({
    title: entry.book.title,
    author: entry.book.authors[0],
    pages: spinePages(entry.total_pages, entry.book.page_count),
    genre: (series && genres.get(series)) || genreOf(entry),
    series,
  });
}

/** What a spine says to a screen reader: the whole title, author, place in the series and rating. */
function spineLabel(entry: Entry, number: number | null, label?: ShelfLabel): string {
  const { book } = entry;
  return [
    `${number != null ? `#${number} ` : ""}${book.title}${book.authors[0] ? ` by ${book.authors[0]}` : ""}`,
    label ? labelWords(label) : entry.rating != null ? `rated ${entry.rating / 2} of 5` : null,
  ]
    .filter(Boolean)
    .join(", ");
}

/** A stack on a spine shelf: its books side by side, opening the stack. */
function SpineStack({ href, name, entries, layoutOf, palettes }: { href: string; name: string; entries: Entry[]; layoutOf: (entry: Entry) => SpineLayout; palettes?: Record<string, SpinePalette> }) {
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

/** A book of the series you don't have yet: a faint slot that opens its page, with "+ Add" to put it in your library from here. */
function MissingTile({ book, edge }: { book: MissingBook; edge: ShelfEdge | null }) {
  return (
    <div className={cn("group relative flex flex-col", edge !== "labels" && "gap-2")}>
      <span className="shelf-stand shelf-empty relative flex aspect-[2/3] w-full flex-col items-center justify-center gap-1.5 rounded-md border-[1.5px] border-dashed border-line-strong p-2 text-center text-xs text-ink-muted transition-colors group-hover:border-ink-muted group-hover:text-ink">
        {book.position != null && <span className="text-ink-faint">#{book.position}</span>}
        <Link href={`/books/${book.id}`} className="line-clamp-3 static after:absolute after:inset-0" title={book.title}>
          {book.title}
        </Link>
        <QuickAdd bookId={book.id} title={book.title} className="tap-target relative z-10 px-2 font-semibold text-ink" />
      </span>
      {edge === "labels" ? (
        <ShelfEdgeLabel label={missingShelfLabel(book.title, book.position)} named />
      ) : edge === "names" ? (
        <ThinName number={book.position != null ? `#${book.position}` : null} title={book.title} />
      ) : (
        // Under a thin edge only ratings, and it has none.
        !edge && <span className="text-xs text-ink-faint">Not in your library</span>
      )}
    </div>
  );
}

/**
 * One book standing on the shelf: its cover, then its label on the shelf's edge. On a thin edge its
 * progress or rating below it, or its name (ShelfEdge); with no shelf style (a soft shadow instead
 * of a board) its progress or rating. A `label` of its own (a loan: who has it) shows on every edge.
 */
function CoverTile({ entry, note, edge, label }: { entry: Entry; note: BookNote; edge: ShelfEdge | null; label?: ShelfLabel }) {
  const { book } = entry;
  const caption = label ? labelWords(label) : noteText(note);
  return (
    <ShelfTile
      href={`/books/${book.id}`}
      book={book}
      glow={entry.status === "reading"}
      edge={edge}
      label={label ?? bookShelfLabel({ title: book.title, author: book.authors[0], status: entry.status, percent: entry.progress_percent, rating: entry.rating, ...note })}
      overName={!!label}
      below={
        <>
          {caption && <span className="-mb-1 text-xs text-ink-faint">{caption}</span>}
          {label ? null : entry.status === "reading" ? (
            <ProgressBar value={entry.progress_percent} label={`${book.title} progress`} className="h-1" />
          ) : entry.rating != null ? (
            <Stars rating={entry.rating} starClassName="size-3" />
          ) : null}
        </>
      }
    />
  );
}

/** A stack in the Library: its first covers fanned out, its name and how many books. On a thin edge with ratings, their average, so its row says one kind of thing. */
function StackTile({ href, name, entries, edge }: { href: string; name: string; entries: Entry[]; edge: ShelfEdge | null }) {
  const shown = entries.slice(0, 3);
  const years = stackYears(entries);
  const rating = stackRating(entries.map((e) => e.rating));
  return (
    <Link
      href={href}
      className={cn("group flex flex-col", edge !== "labels" && "gap-2")}
      title={`${name}: ${countLabel(entries.length)}${years ? `, read ${years}` : ""}`}
    >
      <span className="shelf-stand shelf-stack relative block aspect-[2/3]">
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
              <LitBook>
                <BookCover title={e.book.title} authors={e.book.authors} src={e.book.cover_url} className="w-full" />
              </LitBook>
            </span>
          ))
          .reverse()}
        {edge && shown[0] && <CoverReflection title={shown[0].book.title} src={shown[0].book.cover_url} />}
        <span aria-hidden className="shelf-shadow absolute inset-x-[8%] -bottom-1.5 h-3 rounded-full bg-black/35 blur-md" />
      </span>
      {edge === "labels" ? (
        <ShelfEdgeLabel label={stackShelfLabel(name, entries.length, years)} />
      ) : edge === "names" ? (
        <ThinName title={name} count={entries.length} />
      ) : edge === "thin" ? (
        <>
          <span className="sr-only">{`${name}, ${countLabel(entries.length)}`}</span>
          {rating != null && <Stars rating={rating} starClassName="size-3" />}
        </>
      ) : (
        <>
          <span className="flex items-baseline justify-between gap-2 text-xs">
            <span className="truncate font-medium text-ink">{name}</span>
            <span className="shrink-0 text-ink-faint">{entries.length}</span>
          </span>
          {years && <span className="-mt-1.5 text-xs text-ink-faint">{years}</span>}
        </>
      )}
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
