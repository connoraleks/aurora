import type { Metadata } from "next";
import Link from "next/link";
import { cookies } from "next/headers";
import { notFound } from "next/navigation";
import { Fragment, Suspense, type ReactNode } from "react";
import { Bookcase } from "@/components/bookcase";
import { ProfileActions } from "@/components/profile-actions";
import { TrophyCase } from "@/components/trophy-case";
import { Avatar } from "@/components/ui/avatar";
import { BookplateMark } from "@/components/bookplate";
import { Badge } from "@/components/ui/badge";
import { Button, ButtonLink } from "@/components/ui/button";
import { GoalRing } from "@/components/reading-goal";
import { Card, CardBody } from "@/components/ui/card";
import { describe, showcase } from "@/domain/achievements";
import { goalCount } from "@/domain/stats";
import { PROFILE_COLLAPSED_COOKIE, countLabel, filterKind, offersKindFilter, parseCollapsed, parseKind, parseSort, parseView, profileFoldPrefix, profileFolds } from "@/domain/bookcase";
import { QuoteItem } from "@/components/quotes";
import { COVERED_ON_PROFILE, lockedProfileMessage } from "@/domain/quotes";
import { profileArrangement, withoutDates } from "@/domain/profile-bookcase";
import { GuestbookNoteItem, SignGuestbook } from "@/components/guestbook";
import { PageBackdrop, PageHeading, StatusLine, ThemeBook, ThemedHeader, TopEight, themeClasses, themeStyle } from "@/components/profile-space";
import { FavoritesPanel, FeaturedReviewPanel, FeaturedShelfPanel, PromptsPanel } from "@/components/profile-showcase";
import { bookplateIsPicture } from "@/domain/profile-picture";
import { guestbookTitle } from "@/domain/profile-space";
import { visiblePanels, type PanelKey } from "@/domain/profile-showcase";
import { HeaderPictureSlot } from "@/components/header-picture";
import { PublicPageBooks } from "@/components/public-page";
import { ReaderPortraitPanel } from "@/components/reader-portrait";
import { ReadingMatchShare } from "@/components/reading-match-share";
import { getViewerTimeZone } from "@/lib/time-zone";
import { findPerson, getMyProfile, getMySettings, getPerson } from "@/lib/data";
import { preload } from "@/lib/preload";
import { getPublicPage, loadPublicPageChoice } from "@/lib/public-page";
import { getGuestbook, getMyAppTheme, getProfileSpace, type GuestbookNote } from "@/lib/profile-space";
import { washStops } from "@/domain/app-theme";
import type { ReaderQuotes } from "@/domain/quotes";
import { getReaderQuotes } from "@/lib/quotes";
import { createClient, getViewer } from "@/lib/supabase/server";
import { bookcasePalettes } from "@/lib/spine-colors";
import { respondFriendAction, sendFriendRequestAction } from "../../friends/actions";
import { PersonMenu } from "./person-menu";
import { wholePercent } from "@/domain/progress";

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
  // getMyAppTheme and getMySettings are the layout's own reads (cached for this request), so they cost nothing.
  const [page, space, appTheme, settings, publicPageOn] = await Promise.all([getPerson(username), getProfileSpace(found.id), getMyAppTheme(), getMySettings(), ownChoice]);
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
  const firstName = page.person.display_name.split(" ")[0];
  const { person, isMe, friendship, sharedClubs, collections, canSeeShelf, acceptsFriendRequests, bookcase } = page;
  // Your own profile shows what others see: for them the server has already blanked the dates.
  const shelf = isMe && !bookcase.showDates ? withoutDates(page.shelf) : page.shelf;
  const read = shelf.filter((e) => e.status === "finished").length;
  const achievements = page.achievements.map(describe);
  // Sections of this profile folded shut on this device (SectionFold keeps the cookie).
  const collapsed = profileFolds(parseCollapsed(cookieStore.get(PROFILE_COLLAPSED_COOKIE)?.value), person.id);

  const panels = visiblePanels(space.panels);
  // Every panel this page can show; the owner's order and hidden list decide what's drawn.
  const panel: Record<PanelKey, ReactNode> = {
    theme_book: space.theme_book && <ThemeBook book={space.theme_book} isMe={isMe} filterProfanity={filterProfanity} />,
    top_books: (space.shows_books || isMe) && <TopEight books={space.top_books} isMe={isMe} firstName={firstName} />,
    favorites: <FavoritesPanel favorites={space.favorites} genres={person.favorite_genres} isMe={isMe} filterProfanity={filterProfanity} />,
    prompts: <PromptsPanel prompts={space.prompts} filterProfanity={filterProfanity} />,
    reading: (page.summary || page.goal) && (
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
                  <dl className="grid flex-1 grid-cols-2 gap-3 sm:grid-cols-4">
                    <StatFact label={`Read in ${new Date().getFullYear()}`} value={page.summary.books_this_year} />
                    <StatFact label="Day streak" value={page.summary.streak} />
                    <StatFact label="Days this week" value={page.summary.days_this_week} />
                    <StatFact label="All time" value={page.summary.books_all_time} />
                  </dl>
                )}
              </div>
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
          firstName={person.display_name.split(" ")[0]}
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
            {isMe ? "Your bookcase" : `${person.display_name.split(" ")[0]}'s bookcase`}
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
            giveTo={!isMe && friendship?.status === "accepted" ? { username: person.username, firstName } : undefined}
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
        <ProfileQuotes quotes={quotes} firstName={person.display_name.split(" ")[0]} isMe={isMe} />
      </Suspense>
    ),
    guestbook: (isMe || canSeeShelf || friendship?.status === "accepted") && viewer && (
        <Suspense fallback={null}>
          <Guestbook
            guestbook={guestbook}
            ownerId={person.id}
            viewerId={viewer.id}
            firstName={firstName}
            isMe={isMe}
            canSign={!isMe && friendship?.status === "accepted"}
            filterProfanity={filterProfanity}
          />
        </Suspense>
      ),
  };

  return (
    <div data-theme-root className={`mx-auto flex max-w-5xl flex-col gap-6 ${themeClasses(space.theme)}`} style={themeStyle(space.theme)}>
      {/* Your own page with your theme across the app: the app's wash (layout) is this same
          backdrop already, so it isn't drawn a second time. A "Book cover" page still glows. */}
      {!(page.isMe && appTheme && washStops(appTheme)) && <PageBackdrop space={space} />}
      <ThemedHeader>
      <div className="flex flex-col gap-4 sm:flex-row sm:items-center">
        {/* A bookplate sits beside your picture, or takes its place when it is your picture or you have none. */}
        <div className="flex shrink-0 items-center gap-3">
          {!(page.bookplate && bookplateIsPicture(person.avatar_url)) && <Avatar name={person.display_name} src={person.avatar_url} size="lg" />}
          {page.bookplate && <BookplateMark plate={page.bookplate} size={56} owner={person.display_name} />}
        </div>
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
          <div className="flex flex-wrap items-start gap-2">
            {!friendship && acceptsFriendRequests && (
              <form action={sendFriendRequestAction}>
                <input type="hidden" name="userId" value={person.id} />
                <input type="hidden" name="username" value={person.username} />
                <Button type="submit">Add friend</Button>
              </form>
            )}
            {friendship?.status === "pending" && friendship.incoming && (
              <form action={respondFriendAction}>
                <input type="hidden" name="friendshipId" value={friendship.id} />
                <input type="hidden" name="op" value="accept" />
                <input type="hidden" name="username" value={person.username} />
                <Button type="submit">Accept request</Button>
              </form>
            )}
            {friendship?.status === "accepted" && (
              <ButtonLink href={`/messages/with/${person.username}`} prefetch={false}>
                Message
              </ButtonLink>
            )}
            {friendship?.status === "accepted" && (
              <ButtonLink href={`/friends/league?challenge=${person.id}#challenge`} variant="secondary">
                Challenge to a duel
              </ButtonLink>
            )}
            {friendship?.status === "accepted" && canSeeShelf && <ReadingMatchShare friendId={person.id} />}
            {friendship && friendship.status !== "accepted" && (
              <form action={respondFriendAction}>
                <input type="hidden" name="friendshipId" value={friendship.id} />
                <input type="hidden" name="op" value="remove" />
                <input type="hidden" name="username" value={person.username} />
                <Button type="submit" variant="secondary">
                  {friendship.incoming ? "Decline" : "Cancel request"}
                </Button>
              </form>
            )}
            {/* Unfriend, Block and Report: behind three dots, as in the iPhone app. */}
            <PersonMenu
              person={{ id: person.id, username: person.username, display_name: person.display_name }}
              friendshipId={friendship?.status === "accepted" ? friendship.id : null}
            />
          </div>
        )}
      </div>
      <HeaderPictureSlot underActions={isMe} />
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
