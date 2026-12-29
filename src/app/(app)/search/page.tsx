import type { Metadata } from "next";
import Link from "next/link";
import { PersonRow } from "@/components/person-row";
import { ShareLinkButton } from "@/components/share-link-button";
import { LibraryRow } from "@/components/candidate-list";
import { MorphCover } from "@/components/cover-morph";
import { ResultLink, ResultList } from "@/components/result-row";
import { Avatar } from "@/components/ui/avatar";
import { Forward } from "@/components/ui/menu-icons";
import { SectionCard } from "@/components/ui/section-card";
import { NoResultsSignal } from "@/components/usage-stats";
import { matchFriends } from "@/domain/friend-status";
import { authorKey, booksByAuthor, libraryAuthors } from "@/domain/author-search";
import {
  bookKey,
  byHandHref,
  LIBRARY_STATUS_LABELS,
  MIN_QUERY,
  SEARCH_SCOPES,
  SEARCH_SCOPE_LABELS,
  matchClubs,
  matchLibrary,
  matchPlaces,
  SEARCH_PLACES,
  searchScope,
  type SearchScope,
} from "@/domain/search";
import { librarySeries } from "@/domain/series-search";
import { counted } from "@/domain/words";
import { cn } from "@/lib/cn";
import { getFriendActivity, getFriendsOverview, getMyClubs, getMyProfile, getMyShelf, searchPeople } from "@/lib/data";
import { ComicSearch } from "../books/add/comic-search";
import { FriendButton, standingNote, type FriendStanding } from "../friends/friend-button";
import { AuthorResults } from "./author-results";
import { CatalogBooks } from "./catalog-books";
import { RecentSearches, SearchBox } from "./search-box";
import { SeriesResults } from "./series-results";
import { TopResults, type TopMine } from "./top-results";
import { BookMenu } from "@/components/book-menu";

export const metadata: Metadata = { title: "Search" };

const chipClass = (active: boolean) =>
  cn(
    "tap-target rounded-full px-4 py-1.5 text-sm font-medium whitespace-nowrap transition-colors",
    active ? "bg-primary text-primary-ink" : "glass text-ink-muted hover:text-ink",
  );

const href = (q: string, scope: SearchScope) => {
  const p = new URLSearchParams();
  if (q) p.set("q", q);
  if (scope !== "all") p.set("type", scope);
  const s = p.toString();
  return s ? `/search?${s}` : "/search";
};

/**
 * The Search tab: one box for everything, and the way to add a book. It answers with Top
 * Results, the best of every kind in one list; the pills narrow it to one kind. Your own library
 * and clubs match as you type (src/domain/search.ts); books, series, authors and comics come from
 * the catalogs; people from Book Worms. Tapping a book opens its page, so you can look before you
 * add. The iPhone app has the same screen as its Search tab (Search/SearchView.swift).
 */
export default async function SearchPage({ searchParams }: PageProps<"/search">) {
  const { q: rawQ, type, series } = await searchParams;
  const q = typeof rawQ === "string" ? rawQ.trim().slice(0, 200) : "";
  const scope = searchScope(type);
  const searching = q.length >= MIN_QUERY;

  return (
    <div className="mx-auto flex w-full max-w-2xl flex-col gap-5">
      <h1 className="font-display text-4xl font-semibold tracking-tight text-ink sm:text-5xl">Search</h1>
      <SearchBox initial={q} scope={scope} />
      <nav aria-label="What to search" className="-mx-1 flex gap-2 overflow-x-auto px-1 pb-1">
        {SEARCH_SCOPES.map((s) => (
          <Link key={s} href={href(q, s)} replace aria-current={s === scope ? "page" : undefined} className={chipClass(s === scope)}>
            {SEARCH_SCOPE_LABELS[s]}
          </Link>
        ))}
      </nav>
      <div data-search-results className="flex flex-col gap-5">
        {searching ? (
          <Results q={q} scope={scope} series={typeof series === "string" ? series.slice(0, 40) : undefined} />
        ) : scope === "comics" || scope === "books" || scope === "authors" || scope === "series" ? (
          <Hint scope={scope} />
        ) : (
          <BeforeTyping />
        )}
      </div>
    </div>
  );
}

const HINTS = {
  books: "Search by title, author or ISBN. Tap a book to see its page before you add it.",
  series: "Search series by name. Tap one to see every book in order, yours marked.",
  authors: "Search authors by name. Tap one to see their books, yours first.",
  comics: "Search comics by series, or series and issue: Saga, Saga 12, Batman 2016.",
};

function Hint({ scope }: { scope: keyof typeof HINTS }) {
  return (
    <>
      <p className="text-sm text-ink-muted">{HINTS[scope]}</p>
      {scope === "books" && (
        <Link href={byHandHref("")} className="tap-target self-start text-sm font-medium text-ink-muted hover:text-ink">
          Can&apos;t find it? Add it by hand
        </Link>
      )}
    </>
  );
}

/** Before you type: your recent searches, the other ways to add a book, and what your friends are reading lately. */
async function BeforeTyping() {
  const overview = await getFriendsOverview();
  const activity = overview.friends.length ? await getFriendActivity(overview.friends.map((f) => f.id), 40) : [];
  const seen = new Set<string>();
  const friendBooks = activity
    .flatMap((a) => (a.book && a.user && !seen.has(a.book.id) && seen.add(a.book.id) ? [{ book: a.book, who: a.user.display_name }] : []))
    .slice(0, 8);
  return (
    <>
      <RecentSearches />
      <SectionCard title="Add another way">
        <ul className="-my-3 flex flex-col divide-y divide-line">
          <OtherWay href="/shelf/import" title="Import from Goodreads and more" detail="StoryGraph, Hardcover, Audible" icon="M12 4v10.5M7.5 10.5 12 15l4.5-4.5M5 19.5h14" />
          <OtherWay href={byHandHref("")} title="Add a book by hand" icon="M4.5 19.5 5.5 15 16 4.5l3.5 3.5L9 18.5zM13.5 7l3.5 3.5" />
        </ul>
      </SectionCard>
      {friendBooks.length > 0 && (
        <SectionCard title="Your friends are reading">
          <ul className="-mx-1 flex gap-3 overflow-x-auto px-1 pb-1">
            {friendBooks.map(({ book, who }) => (
              <li key={book.id} className="w-24 shrink-0">
                <BookMenu bookId={book.id} title={book.title} compact>
                  <Link href={`/books/${book.id}`} className="flex flex-col gap-1.5 hover:text-accent">
                    <MorphCover bookId={book.id} title={book.title} authors={book.authors} src={book.cover_url} className="w-24" />
                    <span className="line-clamp-2 text-xs font-medium">{book.title}</span>
                    <span className="truncate text-xs text-ink-faint">{who}</span>
                  </Link>
                </BookMenu>
              </li>
            ))}
          </ul>
        </SectionCard>
      )}
    </>
  );
}

function OtherWay({ href, title, detail, icon }: { href: string; title: string; detail?: string; icon: string }) {
  return (
    <li>
      <Link href={href} className="flex min-h-14 items-center gap-3.5 py-3 hover:text-accent">
        <svg aria-hidden viewBox="0 0 24 24" className="size-5 shrink-0 text-accent" fill="none" stroke="currentColor" strokeWidth="1.8" strokeLinecap="round" strokeLinejoin="round">
          <path d={icon} />
        </svg>
        <span className="flex min-w-0 flex-1 flex-col">
          <span className="font-medium">{title}</span>
          {detail && <span className="text-sm text-ink-muted">{detail}</span>}
        </span>
        <Forward className="size-5" />
      </Link>
    </li>
  );
}

async function Results({ q, scope, series }: { q: string; scope: SearchScope; series?: string }) {
  const all = scope === "all";
  const wantsLibrary = all || scope === "books" || scope === "authors" || scope === "series";
  const wantsPeople = all || scope === "people";
  const [shelf, clubs, overview, people, me] = await Promise.all([
    wantsLibrary ? getMyShelf() : [],
    all || scope === "clubs" ? getMyClubs() : [],
    wantsPeople ? getFriendsOverview() : null,
    wantsPeople ? searchPeople(q) : [],
    scope === "people" ? getMyProfile() : null,
  ]);

  const library = all || scope === "books" ? matchLibrary(q, shelf, 20) : [];
  const clubMatches = matchClubs(q, clubs, 20);
  const friendIds = new Set(overview?.friends.map((f) => f.id));
  const sent = new Set(overview?.outgoing.map((p) => p.id));
  // Someone who already asked you: the button accepts, as on the Friends page.
  const asked = new Map(overview?.incoming.map((p) => [p.id, p.friendshipId]));
  const standing = (id: string): FriendStanding => {
    const friendshipId = asked.get(id);
    return friendIds.has(id) ? { is: "friend" } : friendshipId ? { is: "asked", friendshipId } : { is: sent.has(id) ? "sent" : "none" };
  };
  const peopleMatches = [...(overview ? matchFriends(overview.friends, q) : []), ...people.filter((p) => !friendIds.has(p.id))]
    .slice(0, 20)
    .map((person) => ({ person, standing: standing(person.id) }));

  if (all) {
    const mySeries = librarySeries(q, shelf);
    const writers = new Set([...library.map((e) => e.book.authors[0]), ...mySeries.map((s) => s.author)].filter((a) => !!a) as string[]);
    const mine: TopMine = {
      library: library.map((e) => ({
        bookId: e.book_id,
        title: e.book.title,
        authors: e.book.authors,
        coverUrl: e.book.cover_url,
        series: e.book.series_name ?? null,
        comic: !!e.book.comic_kind,
      })),
      series: mySeries,
      authors: libraryAuthors(q, shelf),
      authorCounts: Object.fromEntries([...writers].map((name) => [authorKey(name), booksByAuthor(shelf, name).length])),
      clubs: clubMatches.map((c) => ({ id: c.id, name: c.name, description: c.description, members: c.member_count })),
      people: peopleMatches,
      places: matchPlaces(q, SEARCH_PLACES),
    };
    return <TopResults q={q} mine={mine} />;
  }

  return (
    <>
      {library.length > 0 && (
        <SectionCard title="In your library" aside={<span className="text-sm text-ink-faint tabular-nums">{library.length}</span>}>
          <ResultList>
            {library.map((e) => (
              <LibraryRow
                key={e.id}
                bookId={e.book_id}
                title={e.book.title}
                authors={e.book.authors}
                coverUrl={e.book.cover_url}
                line={[e.book.authors.join(", "), LIBRARY_STATUS_LABELS[e.status]].filter(Boolean).join(" · ")}
              />
            ))}
          </ResultList>
        </SectionCard>
      )}
      {scope === "books" && <CatalogBooks q={q} limit={12} shown={library.map((e) => bookKey(e.book.title, e.book.authors[0]))} />}
      {scope === "series" && <SeriesResults q={q} mine={librarySeries(q, shelf)} limit={12} />}
      {scope === "authors" && <AuthorResults q={q} mine={libraryAuthors(q, shelf)} limit={12} />}
      {scope === "comics" && <ComicSearch query={q} openSeriesId={series} />}

      {scope === "people" && peopleMatches.length > 0 && (
        <SectionCard title="People">
          <ul className="-my-3 flex flex-col divide-y divide-line">
            {peopleMatches.map(({ person, standing }) => (
              <PersonRow key={person.id} person={person} note={standingNote(standing)}>
                {standing.is === "friend" ? null : <FriendButton userId={person.id} standing={standing} />}
              </PersonRow>
            ))}
          </ul>
        </SectionCard>
      )}
      {scope === "people" && peopleMatches.length === 0 && (
        <>
          <NoResultsSignal kind="people" />
          <p className="text-sm text-ink-muted">Nobody by that name yet. Try their @username, or send them your profile link.</p>
          {me && (
            <div>
              <ShareLinkButton path={`/people/${me.username}`} title="Add me on Book Worms" label="Invite a friend" />
            </div>
          )}
        </>
      )}

      {scope === "clubs" && clubMatches.length > 0 && (
        <SectionCard title="Your clubs">
          <ResultList>
            {clubMatches.map((c) => (
              <ResultLink key={c.id} href={`/clubs/${c.id}`} lead={<Avatar name={c.name} />} title={c.name} line={counted(c.member_count, "member")} />
            ))}
          </ResultList>
        </SectionCard>
      )}
      {scope === "clubs" && clubMatches.length === 0 && (
        <p className="text-sm text-ink-muted">None of your clubs match. Clubs are private, so search shows only the ones you&apos;re in.</p>
      )}
    </>
  );
}
