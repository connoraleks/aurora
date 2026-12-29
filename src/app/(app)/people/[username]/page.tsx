import type { Metadata } from "next";
import Link from "next/link";
import { cookies } from "next/headers";
import { notFound } from "next/navigation";
import { Fragment, Suspense, type ReactNode } from "react";
import { Bookcase } from "@/components/bookcase";
import { ProfileActions } from "@/components/profile-actions";
import { TrophyCase } from "@/components/trophy-case";
import { ReaderPicture } from "@/components/reader-picture";
import { Badge } from "@/components/ui/badge";
import { GoalRing } from "@/components/reading-goal";
import { Card, CardBody } from "@/components/ui/card";
import { describe, showcase } from "@/domain/achievements";
import { goalCount } from "@/domain/stats";
import { PROFILE_COLLAPSED_COOKIE, countLabel, filterKind, offersKindFilter, parseCollapsed, parseKind, parseSort, parseView, profileFoldPrefix, profileFolds } from "@/domain/bookcase";
import { QuoteItem } from "@/components/quotes";
import { COVERED_ON_PROFILE, lockedProfileMessage } from "@/domain/quotes";
import { profileArrangement, withoutDates } from "@/domain/profile-bookcase";
import { GuestbookNoteItem, SignGuestbook } from "@/components/guestbook";
import { HeaderPicture, PageBackdrop, PageHeading, StatusLine, ThemeBook, ThemedHeader, TopEight, themeClasses, themeStyle } from "@/components/profile-space";
import { FavoritesPanel, FeaturedReviewPanel, FeaturedShelfPanel, PromptsPanel } from "@/components/profile-showcase";
import { bannerBooks, favoriteStacks, headerNumbers } from "@/domain/favorite-books";
import { backdropBooks, guestbookTitle } from "@/domain/profile-space";
import { visiblePanels, type PanelKey } from "@/domain/profile-showcase";
import { FriendActions, hasFriendActions } from "@/components/friend-actions";
import { HeaderPictureSlot } from "@/components/header-picture";
import { PublicPageBooks } from "@/components/public-page";
import { ReaderPortraitPanel } from "@/components/reader-portrait";
import { authorPortraits } from "@/lib/authors";
import { getViewerTimeZone } from "@/lib/time-zone";
import { findPerson, getMyProfile, getMySettings, getPerson } from "@/lib/data";
import { preload } from "@/lib/preload";
import { getPublicPage, loadPublicPageChoice } from "@/lib/public-page";
import { getGuestbook, getMyAppTheme, getProfileSpace, type GuestbookNote } from "@/lib/profile-space";
import { washStops } from "@/domain/app-theme";
import { formatCount } from "@/domain/stats";
import type { ReaderQuotes } from "@/domain/quotes";
import { getReaderQuotes } from "@/lib/quotes";
import { createClient, getViewer } from "@/lib/supabase/server";
import { getMyBorrowing, getMyLending } from "@/lib/lending";
import { bookcasePalettes } from "@/lib/spine-colors";
import { PersonMenu } from "./person-menu";
import { wholePercent } from "@/domain/progress";
import { firstName } from "@/domain/words";
import { NumbersTeaserRows } from "@/components/book-numbers";
import { shelfTeaser } from "@/domain/book-numbers";
import { dayKey } from "@/domain/days";

export const metadata: Metadata = { title: "Profile" };

export default async function PersonPage({ params, searchParams }: PageProps<"/people/[username]">) {
  const [{ username }, query] = await Promise.all([params, searchParams]);
  const shelfId = typeof query.shelf === "string" ? query.shelf : null;
  const sort = parseSort(query.sort, !!shelfId);
  const view = parseView(query.view);
  const kind = parseKind(query.type);
  const stackId = typeof query.stack === "string" ? query.stack : null;
  const seriesKey = typeof query.series === "string" ? query.series : null;
  // Two rounds to the database: whose page this is, then everything keyed by their id.
  const [found, viewer, me, cookieStore, timeZone] = await Promise.all([findPerson(username), getViewer(), getMyProfile(), cookies(), getViewerTimeZone()]);
  // A blocked person's profile is invisible (RLS), so this 404s across a block either way.
  if (!found) notFound();
  // The guestbook and quotes are drawn further down, by their own sections. Their reads start
  // here, beside the page's own, instead of after it. RLS decides what each one returns.
  const guestbook = getGuestbook(found.id);
  const quotes = getReaderQuotes(found.id, 12);
  preload(guestbook, quotes);
  // Your own page's library card offers to open your page to everyone.
  const ownChoice = viewer?.id === found.id ? createClient().then((supabase) => loadPublicPageChoice(supabase, found.id)) : null;
  // And what you lend, for the menus of the books in your bookcase.
  const ownLending = viewer?.id === found.id ? Promise.all([getMyLending(), getMyBorrowing()]) : null;
  // getMyAppTheme and getMySettings are the layout's own reads (cached for this request), so they cost nothing.
  const [page, space, appTheme, settings, publicPageOn, lends] = await Promise.all([getPerson(username), getProfileSpace(found.id), getMyAppTheme(), getMySettings(), ownChoice, ownLending]);
  if (!page) notFound();
  // The Spines view draws each book in its cover's colors, so it needs the shelf first.
  const palettes =
    view === "spines" && page.canSeeShelf
      ? await createClient().then((supabase) => bookcasePalettes(supabase, page.shelf.map((e) => e.book.cover_url)))
      : undefined;
  // Their reading isn't shared with you, but they may have opened their page to everyone: then
  // you see what someone without an account sees.
  const publicPage = page.canSeeShelf ? null : await getPublicPage(page.person.username);
  const filterProfanity = me?.filter_profanity ?? true;
  const first = firstName(page.person.display_name);
  const { person, isMe, friendship, sharedClubs, collections, canSeeShelf, acceptsFriendRequests, bookcase } = page;
  // Your own profile shows what others see: for them the server has already blanked the dates.
  const shelf = isMe && !bookcase.showDates ? withoutDates(page.shelf) : page.shelf;
  const read = shelf.filter((e) => e.status === "finished").length;
  const achievements = page.achievements.map(describe);
  const numbers = headerNumbers(page.summary, shelf);
  // What they read most, from the shelf this page already has: private books never reach it,
  // and a reader who hides their reading days gets all time.
  const teaser = canSeeShelf ? shelfTeaser(shelf, Number(dayKey(new Date(), timeZone).slice(0, 4))) : null;
  // Sections of this profile folded shut on this device (SectionFold keeps the cookie).
  const collapsed = profileFolds(parseCollapsed(cookieStore.get(PROFILE_COLLAPSED_COOKIE)?.value), person.id);

  const panels = visiblePanels(space.panels);
  // A panel the owner hid adds nothing to the covers behind their name either.
  const banner = bannerBooks(panels.includes("top_books") ? space.top_books : [], panels.includes("favorites") ? space.favorites : { authors: [], series: [] }, shelf);
  const stacks = favoriteStacks(space.favorites, shelf);
  // The page doesn't wait for the catalog: each author's place fills in when it answers.
  const portraits = panels.includes("favorites") ? authorPortraits(stacks.authors.map((a) => a.name)) : Promise.resolve({});
  // Every panel this page can show; the owner's order and hidden list decide what's drawn.
  const panel: Record<PanelKey, ReactNode> = {
    theme_book: space.theme_book && <ThemeBook book={space.theme_book} isMe={isMe} filterProfanity={filterProfanity} />,
    top_books: (space.shows_books || isMe) && <TopEight books={space.top_books} isMe={isMe} firstName={first} />,
    favorites: (
      <FavoritesPanel
        favorites={space.favorites}
        stacks={stacks}
        portraits={portraits}
        genres={person.favorite_genres}
        isMe={isMe}
        seriesHref={panels.includes("bookcase") ? (key) => `/people/${person.username}?series=${encodeURIComponent(key)}#bookcase-title` : null}
        filterProfanity={filterProfanity}
      />
    ),
    prompts: <PromptsPanel prompts={space.prompts} filterProfanity={filterProfanity} />,
    reading: (page.summary || page.goal || teaser) && (
        <section aria-labelledby="reading-title">
          <Card>
            <CardBody className="flex flex-col gap-4">
              <div className="flex items-baseline justify-between gap-3">
                <h2 id="reading-title" className="font-page text-xl font-semibold tracking-tight">
                  Reading
                </h2>
                {isMe && (
                  <div className="flex gap-5 text-sm font-medium text-ink">
                    <Link href="/goals" className="tap-target underline-offset-2 hover:underline">
                      Goals
                    </Link>
                    <Link href="/stats" className="tap-target underline-offset-2 hover:underline">
                      All stats
                    </Link>
                  </div>
                )}
              </div>
              {(page.goal || page.summary) && (
              <div className="flex flex-col gap-4 sm:flex-row sm:items-center">
                {page.goal && (
                  <div className="flex items-center gap-3 sm:min-w-64">
                    <GoalRing percent={wholePercent((page.goal.finished / page.goal.target) * 100)} size={56}>
                      <span className="text-sm font-semibold text-ink tabular-nums">
                        {/* A count of books fits the ring; pages and hours can run to thousands. */}
                        {page.goal.unit === "books"
                          ? page.goal.finished
                          : `${wholePercent((page.goal.finished / page.goal.target) * 100)}%`}
                      </span>
                    </GoalRing>
                    <p className="text-sm text-ink">
                      {goalCount(page.goal)} toward {isMe ? "your" : "their"} {page.goal.year} goal
                    </p>
                  </div>
                )}
                {page.summary && (
                  // How many books, this year and in all, is up in the header.
                  <dl className="grid flex-1 grid-cols-2 gap-3">
                    <StatFact label="Day streak" value={page.summary.streak} />
                    <StatFact label="Days this week" value={page.summary.days_this_week} />
                  </dl>
                )}
              </div>
              )}
              {teaser && (
                <NumbersTeaserRows
                  teaser={teaser}
                  href={`/people/${person.username}/numbers`}
                  whose={isMe ? { mine: true } : { mine: false, name: first }}
                />
              )}
            </CardBody>
          </Card>
        </section>
      ),
    portrait: <ReaderPortraitPanel portrait={page.portrait} isMe={isMe} timeZone={timeZone} />,
    achievements: achievements.length > 0 && (
        <TrophyCase
          views={achievements}
          front={showcase(achievements)}
          isMe={isMe}
          firstName={firstName(person.display_name)}
          timeZone={timeZone}
          keepsakesOut={isMe ? page.shelfLook.keepsakes : undefined}
        />
      ),
    review: space.featured_review && (
      <FeaturedReviewPanel review={space.featured_review} ownerId={person.id} isMe={isMe} filterProfanity={filterProfanity} />
    ),
    shelf: space.featured_shelf && (
      <FeaturedShelfPanel
        shelf={space.featured_shelf}
        isMe={isMe}
        seeAllHref={panels.includes("bookcase") && canSeeShelf ? `/people/${person.username}?shelf=${space.featured_shelf.id}#bookcase-title` : null}
        filterProfanity={filterProfanity}
      />
    ),
    bookcase: publicPage ? (
      <div className="flex flex-col gap-6">
        <PublicPageBooks page={publicPage} linked />
      </div>
    ) : (
      <section aria-labelledby="bookcase-title" className="flex flex-col gap-4">
        <div className="flex items-baseline justify-between gap-3">
          <h2 id="bookcase-title" className="font-page text-3xl font-semibold tracking-tight">
            {isMe ? "Your bookcase" : `${firstName(person.display_name)}'s bookcase`}
          </h2>
          {canSeeShelf && shelf.length > 0 && (
            <span className="text-sm text-ink-faint">
              {countLabel(shelf.length)}, {read} read
            </span>
          )}
        </div>
        {isMe && (
          <p className="text-sm text-ink-muted">
            This is what people who can see your library see{bookcase.showDates ? "" : ", without when you read each book"}.{" "}
            <Link href="/settings#privacy" className="font-medium text-ink underline-offset-2 hover:underline">
              Change who can see it
            </Link>
          </p>
        )}
        {!canSeeShelf ? (
          <Card>
            <CardBody>
              <p className="text-sm text-ink-muted">{person.display_name}&apos;s shelf isn&apos;t shared with you.</p>
            </CardBody>
          </Card>
        ) : shelf.length === 0 ? (
          <Card>
            <CardBody>
              <p className="text-sm text-ink-muted">Nothing in the library yet.</p>
            </CardBody>
          </Card>
        ) : (
          <Bookcase
            entries={filterKind(shelf, kind)}
            kind={kind}
            offerKinds={offersKindFilter(shelf, kind)}
            collections={collections}
            base={`/people/${person.username}`}
            view={view}
            sort={sort}
            shelfId={shelfId}
            arrangement={profileArrangement(bookcase)}
            pinned={bookcase.pinned}
            profileSettings={isMe ? bookcase : undefined}
            ownDates={isMe ? Object.fromEntries(page.shelf.map((e) => [e.id, e.finished_on])) : undefined}
            lends={lends ? { lending: lends[0], borrowing: lends[1] } : undefined}
            giveTo={!isMe && friendship?.status === "accepted" ? { username: person.username, firstName: first } : undefined}
            shelfLook={page.shelfLook}
            palettes={palettes}
            stacks={page.stacks}
            stackId={stackId}
            seriesKey={seriesKey}
            collapsed={collapsed}
            foldStore={{ cookie: PROFILE_COLLAPSED_COOKIE, prefix: profileFoldPrefix(person.id) }}
          />
        )}
      </section>
    ),
    quotes: (
      <Suspense fallback={null}>
        <ProfileQuotes quotes={quotes} firstName={firstName(person.display_name)} isMe={isMe} />
      </Suspense>
    ),
    guestbook: (isMe || canSeeShelf || friendship?.status === "accepted") && viewer && (
        <Suspense fallback={null}>
          <Guestbook
            guestbook={guestbook}
            ownerId={person.id}
            viewerId={viewer.id}
            firstName={first}
            isMe={isMe}
            canSign={!isMe && friendship?.status === "accepted"}
            filterProfanity={filterProfanity}
          />
        </Suspense>
      ),
  };

  return (
    <div data-theme-root className={`mx-auto flex max-w-5xl flex-col gap-6 ${themeClasses(space.theme)}`} style={themeStyle(space.theme)}>
      {/* Your own page with your theme across the app: the app's backdrop (layout) is this same
          one already, so it isn't drawn a second time. */}
      {!(page.isMe && appTheme && (washStops(appTheme) || backdropBooks(space).length > 0)) && <PageBackdrop space={space} />}
      <ThemedHeader banner={banner}>
      <div className="flex flex-col gap-4 sm:flex-row sm:items-center sm:group-data-banner/header:items-start">
        <HeaderPicture>
          <ReaderPicture name={person.display_name} src={person.avatar_url} plate={page.bookplate} size="lg" />
        </HeaderPicture>
        <div className="flex flex-1 flex-col gap-1">
          <h1 className="font-page text-3xl font-semibold tracking-tight">{person.display_name}</h1>
          <p className="text-sm text-ink-faint">@{person.username}</p>
          {space.status && <StatusLine status={space.status} filterProfanity={filterProfanity} />}
          {person.bio && <p className="text-ink-muted">{person.bio}</p>}
          {sharedClubs.length > 0 && (
            <div className="flex flex-wrap gap-2 pt-1">
              {sharedClubs.map((c) => (
                <Link key={c.id} href={`/clubs/${c.id}`}>
                  <Badge>{c.name}</Badge>
                </Link>
              ))}
            </div>
          )}
          {numbers.length > 0 && (
            <dl className="flex gap-x-8 pt-3">
              {numbers.map((n) => (
                <div key={n.label} className="flex flex-col">
                  <dd className="font-page text-2xl leading-tight font-semibold tracking-tight text-ink tabular-nums">{formatCount(n.value)}</dd>
                  <dt className="text-xs text-ink-muted">{n.label}</dt>
                </div>
              ))}
            </dl>
          )}
        </div>
        {isMe && (
          <ProfileActions
            username={person.username}
            displayName={person.display_name}
            timeZone={timeZone}
            publicPage={publicPageOn}
            shelfVisibility={settings.shelf_visibility}
          />
        )}
        {!isMe && (
          <div className="contents sm:flex sm:items-start sm:gap-2 sm:self-start">
            <FriendActions
              person={{ id: person.id, username: person.username }}
              firstName={first}
              friendship={friendship}
              acceptsFriendRequests={acceptsFriendRequests}
              canSeeShelf={canSeeShelf}
            />
            {/* Unfriend, Block and Report: behind three dots, as in the iPhone app. */}
            <PersonMenu
              person={{ id: person.id, username: person.username, display_name: person.display_name }}
              friendshipId={friendship?.status === "accepted" ? friendship.id : null}
            />
          </div>
        )}
      </div>
      <HeaderPictureSlot underActions={isMe || hasFriendActions(friendship, acceptsFriendRequests)} />
      </ThemedHeader>

      {panels.map((key) => (
        <Fragment key={key}>{panel[key]}</Fragment>
      ))}

    </div>
  );
}

/** Notes friends left on the page, newest first, with the sign form for friends. */
async function Guestbook({
  guestbook,
  ownerId,
  viewerId,
  firstName,
  isMe,
  canSign,
  filterProfanity,
}: {
  /** The notes, already on their way (the page starts the read). */
  guestbook: Promise<GuestbookNote[]>;
  ownerId: string;
  viewerId: string;
  firstName: string;
  isMe: boolean;
  canSign: boolean;
  filterProfanity: boolean;
}) {
  const notes = await guestbook;
  if (notes.length === 0 && !canSign && !isMe) return null;
  return (
    <section id="guestbook" aria-labelledby="guestbook-title" className="flex scroll-mt-24 flex-col gap-4">
      <PageHeading id="guestbook-title">{guestbookTitle(firstName, isMe)}</PageHeading>
      {canSign && <SignGuestbook profileId={ownerId} firstName={firstName} />}
      {notes.length === 0 ? (
        <p className="glass rounded-2xl p-card text-sm text-ink-muted">
          {isMe ? "Friends can leave you notes here: a rec, a hello, a \"you HAVE to read this\"." : "No notes yet. Be the first."}
        </p>
      ) : (
        <ul className="flex flex-col gap-3">
          {notes.map((n) => (
            <GuestbookNoteItem key={n.id} note={n} viewerId={viewerId} ownerId={ownerId} filterProfanity={filterProfanity} />
          ))}
        </ul>
      )}
    </section>
  );
}

function StatFact({ label, value }: { label: string; value: number }) {
  return (
    <div className="flex flex-col">
      <dd className="font-display text-2xl font-semibold text-ink tabular-nums">{value}</dd>
      <dt className="order-first text-xs text-ink-muted">{label}</dt>
    </div>
  );
}

/**
 * The reader's saved quotes under the bookcase: up to three pinned favourites first, then
 * the newest. Covered when the person looking hasn't started the book; left out (and only
 * counted) when they're reading it and haven't got that far.
 */
async function ProfileQuotes({ quotes, firstName, isMe }: { quotes: Promise<ReaderQuotes>; firstName: string; isMe: boolean }) {
  const [data, me] = await Promise.all([quotes, getMyProfile()]);
  const locked = lockedProfileMessage(data.lockedCount);
  if (data.quotes.length === 0 && !locked && !isMe) return null;
  const more = data.total - data.quotes.length;
  return (
    <section aria-labelledby="quotes-title" className="flex flex-col gap-4">
      <div className="flex items-baseline justify-between gap-3">
        <h2 id="quotes-title" className="font-page text-3xl font-semibold tracking-tight">
          {isMe ? "Your quotes" : `${firstName}'s quotes`}
        </h2>
        {data.total > 0 && <span className="text-sm text-ink-faint">{data.total}</span>}
      </div>
      {data.quotes.length === 0 && isMe && (
        <Card>
          <CardBody>
            <p className="text-sm text-ink-muted">
              Lines you save from your books show here. Add one from any book&apos;s page, or select text in the iPhone reader. Pin up to three favorites to the top.
            </p>
          </CardBody>
        </Card>
      )}
      {data.quotes.length > 0 && (
        <ul className="grid grid-cols-1 gap-4 sm:grid-cols-2">
          {data.quotes.map((q) => (
            <QuoteItem
              key={q.id}
              quote={q}
              byline={{ name: q.book_title, href: `/books/${q.book_id}#quotes` }}
              source={{ title: q.book_title, authors: q.book_authors, coverUrl: q.book_cover_url }}
              coveredText={COVERED_ON_PROFILE}
              filterProfanity={me?.filter_profanity ?? true}
              editHref={`/books/${q.book_id}#quotes`}
              className="glass rounded-2xl p-card"
            />
          ))}
        </ul>
      )}
      {(locked || more > 0) && (
        <p className="text-sm text-ink-muted">{[more > 0 ? `${more} more on ${isMe ? "your" : "their"} books' pages.` : null, locked].filter(Boolean).join(" ")}</p>
      )}
    </section>
  );
}
