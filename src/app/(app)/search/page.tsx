import type { Metadata } from "next";
import Link from "next/link";
import { PersonRow } from "@/components/person-row";
import { ShareLinkButton } from "@/components/share-link-button";
import { Button } from "@/components/ui/button";
import { MorphCover } from "@/components/cover-morph";
import { SectionCard } from "@/components/ui/section-card";
import { NoResultsSignal } from "@/components/usage-stats";
import { matchFriends } from "@/domain/friend-status";
import { libraryAuthors } from "@/domain/author-search";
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
import { cn } from "@/lib/cn";
import { getFriendActivity, getFriendsOverview, getMyClubs, getMyProfile, getMyShelf, searchPeople } from "@/lib/data";
import { respondFriendAction, sendFriendRequestAction } from "../friends/actions";
import { ComicSearch } from "../books/add/comic-search";
import { AuthorResults } from "./author-results";
import { CatalogBooks } from "./catalog-books";
import { ComicsInAll } from "./comics-in-all";
import { RecentSearches, SearchBox } from "./search-box";
import { SearchTally } from "./tally";
import { BookMenu } from "@/components/book-menu";

export const metadata: Metadata = { title: "Search" };

const chipClass = (active: boolean) =>
  cn(
    "tap-target rounded-full px-4 py-1.5 text-sm font-medium transition-colors",
    active ? "bg-primary text-primary-ink" : "glass text-ink-muted hover:text-ink",
  );

const href = (q: string, scope: SearchScope) => {
  const p = new URLSearchParams();
  if (q) p.set("q", q);
  if (scope !== "all") p.set("type", scope);
  const s = p.toString();
  return s ? `/search?${s}` : "/search";
};

const count = (n: number) => <span className="text-sm text-ink-faint tabular-nums">{n}</span>;

function SeeAll({ q, scope, label }: { q: string; scope: SearchScope; label: string }) {
  return (
    <Link href={href(q, scope)} replace className="tap-target self-start text-sm font-medium text-ink-muted hover:text-ink">
      {label}
    </Link>
  );
}

/**
 * The Search tab: one box for everything. Your own library and clubs match as you type
 * (src/domain/search.ts); books, authors and comics come from the catalogs; people from Book
 * Worms; "Go to" finds pages of the app itself. Tapping a book opens its page, so you can look
 * before you add. The iPhone app has the same screen as its Search tab (Search/SearchView.swift).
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
        ) : scope === "comics" || scope === "books" || scope === "authors" ? (
          <Hint scope={scope} />
        ) : (
          <BeforeTyping />
        )}
      </div>
    </div>
  );
}

function Hint({ scope }: { scope: "books" | "authors" | "comics" }) {
  return (
    <>
      <p className="text-sm text-ink-muted">
        {scope === "books"
          ? "Search by title, author or ISBN. Tap a book to see its page before you add it."
          : scope === "authors"
            ? "Search authors by name. Tap one to see their books, yours first."
            : "Search comics by series, or series and issue: Saga, Saga 12, Batman 2016."}
      </p>
      {scope === "books" && (
        <Link href={byHandHref("")} className="tap-target self-start text-sm font-medium text-ink-muted hover:text-ink">
          Can&apos;t find it? Add it by hand
        </Link>
      )}
    </>
  );
}

/** Before you type: your recent searches, and what your friends are reading lately. */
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

async function Results({ q, scope, series }: { q: string; scope: SearchScope; series?: string }) {
  const all = scope === "all";
  const wantsLibrary = all || scope === "books" || scope === "authors";
  const wantsPeople = all || scope === "people";
  const wantsClubs = all || scope === "clubs";
  const [shelf, clubs, overview, people, me] = await Promise.all([
    wantsLibrary ? getMyShelf() : [],
    wantsClubs ? getMyClubs() : [],
    wantsPeople ? getFriendsOverview() : null,
    wantsPeople ? searchPeople(q) : [],
    scope === "people" ? getMyProfile() : null,
  ]);

  const library = scope === "authors" ? [] : matchLibrary(q, shelf, all ? 4 : 20);
  const libraryTotal = all ? matchLibrary(q, shelf, 100).length : library.length;
  const myAuthors = all || scope === "authors" ? libraryAuthors(q, shelf) : [];
  const places = all ? matchPlaces(q, SEARCH_PLACES) : [];
  const clubMatches = matchClubs(q, clubs, all ? 3 : 20);
  const friendIds = new Set(overview?.friends.map((f) => f.id));
  const sent = new Set(overview?.outgoing.map((p) => p.id));
  // Someone who already asked you: the button accepts, as on the Friends page.
  const asked = new Map(overview?.incoming.map((p) => [p.id, p.friendshipId]));
  const friendMatches = overview ? matchFriends(overview.friends, q) : [];
  const peopleMatches = [...friendMatches, ...people.filter((p) => !friendIds.has(p.id))].slice(0, all ? 3 : 20);

  return (
    <SearchTally q={q} settled={library.length + peopleMatches.length + clubMatches.length + places.length} sayNothing={all}>
      {library.length > 0 && (
        <SectionCard title="In your library" aside={count(libraryTotal)}>
          <ul className="-my-3 flex flex-col divide-y divide-line">
            {library.map((e) => (
              <li key={e.id}>
                <BookMenu bookId={e.book_id} title={e.book.title} compact>
                  <Link href={`/books/${e.book_id}`} className="flex items-center gap-3 py-3 hover:text-accent">
                    <MorphCover bookId={e.book_id} title={e.book.title} authors={e.book.authors} src={e.book.cover_url} className="w-10" />
                    <span className="flex min-w-0 flex-col">
                      <span className="truncate font-medium">{e.book.title}</span>
                      <span className="truncate text-sm text-ink-muted">
                        {[e.book.authors.join(", "), LIBRARY_STATUS_LABELS[e.status]].filter(Boolean).join(" · ")}
                      </span>
                    </span>
                  </Link>
                </BookMenu>
              </li>
            ))}
          </ul>
          {all && libraryTotal > library.length && <SeeAll q={q} scope="books" label={`See all ${libraryTotal}`} />}
        </SectionCard>
      )}

      {(all || scope === "authors") && <AuthorResults q={q} mine={myAuthors} limit={all ? 3 : 12} more={all ? href(q, "authors") : undefined} quiet={all} />}

      {(all || scope === "books") && (
        <CatalogBooks
          q={q}
          limit={all ? 5 : 12}
          more={all ? href(q, "books") : undefined}
          shown={library.map((e) => bookKey(e.book.title, e.book.authors[0]))}
          quiet={all}
        />
      )}

      {all && <ComicsInAll q={q} comicsHref={href(q, "comics")} />}
      {scope === "comics" && <ComicSearch query={q} openSeriesId={series} />}

      {wantsPeople && peopleMatches.length > 0 && (
        <SectionCard title="People">
          <ul className="-my-3 flex flex-col divide-y divide-line">
            {peopleMatches.map((p) => (
              <PersonRow key={p.id} person={p} note={friendIds.has(p.id) ? "Friend" : asked.has(p.id) ? "Friend request" : undefined}>
                {friendIds.has(p.id) ? null : asked.has(p.id) ? (
                  <form action={respondFriendAction}>
                    <input type="hidden" name="friendshipId" value={asked.get(p.id)} />
                    <input type="hidden" name="op" value="accept" />
                    <Button type="submit" size="sm">
                      Accept
                    </Button>
                  </form>
                ) : sent.has(p.id) ? (
                  <span className="self-center text-xs text-ink-faint">Requested</span>
                ) : (
                  <form action={sendFriendRequestAction}>
                    <input type="hidden" name="userId" value={p.id} />
                    <Button type="submit" size="sm" variant="secondary">
                      Add
                    </Button>
                  </form>
                )}
              </PersonRow>
            ))}
          </ul>
          {all && peopleMatches.length >= 3 && <SeeAll q={q} scope="people" label="More people" />}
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

      {wantsClubs && clubMatches.length > 0 && (
        <SectionCard title="Your clubs">
          <ul className="-my-3 flex flex-col divide-y divide-line">
            {clubMatches.map((c) => (
              <li key={c.id}>
                <Link href={`/clubs/${c.id}`} className="flex flex-col py-3 hover:text-accent">
                  <span className="font-medium">{c.name}</span>
                  <span className="text-sm text-ink-muted">
                    {c.member_count} {c.member_count === 1 ? "member" : "members"}
                  </span>
                </Link>
              </li>
            ))}
          </ul>
        </SectionCard>
      )}
      {scope === "clubs" && clubMatches.length === 0 && (
        <p className="text-sm text-ink-muted">None of your clubs match. Clubs are private, so search shows only the ones you&apos;re in.</p>
      )}

      {places.length > 0 && (
        <SectionCard title="Go to">
          <ul className="-my-3 flex flex-col divide-y divide-line">
            {places.map((p) => (
              <li key={p.id}>
                <Link href={p.href} className="flex items-center justify-between gap-3 py-3 font-medium hover:text-accent">
                  <span>{p.title}</span>
                  <span aria-hidden className="text-ink-faint">
                    →
                  </span>
                </Link>
              </li>
            ))}
          </ul>
        </SectionCard>
      )}
    </SearchTally>
  );
}
