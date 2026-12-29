import type { Metadata } from "next";
import Link from "next/link";
import { notFound } from "next/navigation";
import { AuthorLinks } from "@/components/author-links";
import { BookCoverLink, BookTitleLink } from "@/components/book-links";
import { ClubFinishShare } from "@/components/club-finish-share";
import { ClubFinishTimes } from "@/components/finish-times";
import { Button, ButtonLink } from "@/components/ui/button";
import { Card, CardBody } from "@/components/ui/card";
import { EmptyState } from "@/components/ui/empty-state";
import { ProgressBar } from "@/components/ui/progress";
import { chapterAt } from "@/domain/chapters";
import { buildThreads, unlockedMessage, type Thread } from "@/domain/discussion";
import { arrangeDiscussion } from "@/domain/passages";
import { lockedMessage } from "@/domain/spoilers";
import { type CommentRow, getClub, getDiscussion, getMyProfile, getBookChapters, visitDiscussion } from "@/lib/data";
import { getClubFinishTimes } from "@/lib/finish-times";
import { markSeen } from "@/lib/notifications";
import { getViewer } from "@/lib/supabase/server";
import { SaveForm } from "@/components/ui/save-form";
import { shelveBookAction, updateShelfAction } from "../../../../books/actions";
import { CommentItem, type CommentContext } from "./comment-item";
import { NewComment } from "./composer";
import { PassageCard } from "./passage-card";
import { BackLink } from "@/components/ui/back-link";
import { percentText } from "@/domain/progress";

export const metadata: Metadata = { title: "Discussion" };

export default async function DiscussionPage({ params }: PageProps<"/clubs/[clubId]/books/[clubBookId]">) {
  const { clubId, clubBookId } = await params;
  const seen = markSeen({ clubBook: clubBookId });
  const [club, discussion, viewer, profile, news, times] = await Promise.all([
    getClub(clubId),
    getDiscussion(clubBookId),
    getViewer(),
    getMyProfile(),
    visitDiscussion(clubBookId),
    getClubFinishTimes(clubBookId),
  ]);
  if (!club || !discussion || !viewer || discussion.clubBook.club_id !== club.id) notFound();
  const { clubBook, comments, passages, summary, myShelf } = discussion;
  const book = clubBook.book;
  const items = arrangeDiscussion(buildThreads(comments), passages);
  const totalPages = myShelf?.total_pages ?? book.page_count;
  // Chapters the viewer has reached, so a comment can be tagged "about chapter 12" without
  // showing titles further ahead.
  const chapters = (await getBookChapters(book.id)).chapters.filter((c) => c.startPercent <= summary.viewer_percent);
  const locked = lockedMessage(summary.locked_count, summary.next_locked_percent);
  const currentChapter = chapterAt(chapters, summary.viewer_percent);
  const unlocked = unlockedMessage(comments, news, viewer.id);

  const ctx: CommentContext = {
    clubId: club.id,
    clubBookId: clubBook.id,
    viewerId: viewer.id,
    viewerPercent: summary.viewer_percent,
    isAdmin: club.myRole !== "member",
    filterProfanity: profile?.filter_profanity ?? true,
    chapters,
    totalPages,
    news,
  };

  await seen;
  return (
    <div className="mx-auto flex max-w-3xl flex-col gap-6">
      <header className="flex gap-5">
        <div className="flex w-20 shrink-0 flex-col items-center gap-1.5">
          <BookCoverLink book={book} className="w-20" />
          {club.myRole !== "member" && (
            <Link href={`/books/${book.id}/cover?clubBook=${clubBook.id}`} className="tap-target text-center text-[11px] leading-tight font-medium text-ink-muted hover:text-ink">
              Club cover art
            </Link>
          )}
        </div>
        <div className="flex min-w-0 flex-col gap-1.5">
          <BackLink href={`/clubs/${club.id}`} label={club.name} />
          <h1 className="text-3xl tracking-tight">
            <BookTitleLink book={book} />
          </h1>
          <p className="text-sm text-ink-muted">
            Discussion{book.authors.length > 0 && " · "}
            <AuthorLinks authors={book.authors} />
          </p>
        </div>
      </header>

      {clubBook.status === "finished" && <ClubFinishShare clubBookId={clubBook.id} clubName={club.name} bookId={book.id} />}

      <ClubFinishTimes times={times} viewerId={viewer.id} />

      {/* Where the viewer is, and what that unlocks. */}
      <Card>
        <CardBody className="flex flex-col gap-3">
          {!myShelf ? (
            <div className="flex flex-col gap-3 sm:flex-row sm:items-center sm:justify-between">
              <p className="text-sm text-ink-muted">
                Log where you are to see discussion up to that point. Until then you only see comments about the start.
              </p>
              <form action={shelveBookAction}>
                <input type="hidden" name="bookId" value={book.id} />
                <input type="hidden" name="via" value="club" />
                <Button type="submit" size="sm">
                  Start reading
                </Button>
              </form>
            </div>
          ) : (
            <>
              <div className="flex items-center justify-between gap-4 text-sm">
                <span>
                  {myShelf.spoiler_shield && myShelf.status !== "finished"
                    ? currentChapter
                      ? `You're in ${currentChapter.title}. Showing discussion up to where you are.`
                      : `Showing discussion up to ${percentText(summary.viewer_percent)}, where you are.`
                    : myShelf.status === "finished"
                      ? "You've finished, so everything is visible."
                      : "Spoiler shield is off: you see everything."}
                </span>
                <ButtonLink href={`/books/${book.id}#log`} size="sm" variant="secondary" className="shrink-0 whitespace-nowrap">
                  Log progress
                </ButtonLink>
              </div>
              <ProgressBar value={summary.viewer_percent} label="Your position" />
              {unlocked && <p className="text-sm font-semibold text-accent">{unlocked}</p>}
            </>
          )}
          {locked && (
            <div className="flex flex-wrap items-center justify-between gap-2 rounded-md bg-surface-sunken px-3 py-2 text-sm text-ink-muted">
              <span>🔒 {locked}</span>
              {myShelf && myShelf.spoiler_shield && (
                <SaveForm action={updateShelfAction}>
                  <input type="hidden" name="shelfId" value={myShelf.id} />
                  <input type="hidden" name="bookId" value={book.id} />
                  <input type="hidden" name="spoilerShield" value="off" />
                  <Button type="submit" size="sm" variant="ghost">
                    Show everything
                  </Button>
                </SaveForm>
              )}
            </div>
          )}
          {/* The way back, where "Show everything" was. */}
          {!locked && myShelf && !myShelf.spoiler_shield && myShelf.status !== "finished" && (
            <div className="flex flex-wrap items-center justify-between gap-2 rounded-md bg-surface-sunken px-3 py-2 text-sm text-ink-muted">
              <span>Comments past your place are showing.</span>
              <SaveForm action={updateShelfAction}>
                <input type="hidden" name="shelfId" value={myShelf.id} />
                <input type="hidden" name="bookId" value={book.id} />
                <input type="hidden" name="spoilerShield" value="on" />
                <Button type="submit" size="sm" variant="ghost">
                  Hide spoilers again
                </Button>
              </SaveForm>
            </div>
          )}
        </CardBody>
      </Card>

      <NewComment startOpen={items.length === 0} clubId={club.id} clubBookId={clubBook.id} viewerPercent={summary.viewer_percent} chapters={chapters} totalPages={totalPages} />

      {items.length === 0 ? (
        <EmptyState title={summary.locked_count > 0 ? "Nothing here yet at your point" : "No comments yet"}>
          {summary.locked_count > 0 ? "Others are further ahead. Keep reading." : "Start the conversation."}
        </EmptyState>
      ) : (
        <ol className="flex flex-col gap-4">
          {items.map(({ passage, threads }) => (
            <li key={passage?.id ?? threads[0].comment.id}>
              {passage ? (
                <PassageCard ctx={ctx} passage={passage}>
                  {threads.map((t) => (
                    <ThreadView key={t.comment.id} ctx={ctx} thread={t} />
                  ))}
                </PassageCard>
              ) : (
                <Card>
                  <CardBody className="flex flex-col gap-4">
                    <ThreadView ctx={ctx} thread={threads[0]} />
                  </CardBody>
                </Card>
              )}
            </li>
          ))}
        </ol>
      )}
    </div>
  );
}

/** A comment and the replies under it. */
function ThreadView({ ctx, thread: t }: { ctx: CommentContext; thread: Thread<CommentRow> }) {
  return (
    <>
      <CommentItem
        ctx={ctx}
        comment={t.comment}
        rootAnchor={t.comment.anchor_percent}
        canReply={!t.comment.deleted_at}
        note={t.orphan ? "Replying to a comment you can't see." : undefined}
      />
      {t.replies.length > 0 && (
        <ol className="ml-4 flex flex-col gap-4 border-l-2 border-line pl-4">
          {t.replies.map((r) => (
            <li key={r.id}>
              <CommentItem ctx={ctx} comment={r} rootAnchor={t.comment.anchor_percent} canReply />
            </li>
          ))}
        </ol>
      )}
    </>
  );
}
