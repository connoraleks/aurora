import type { Metadata } from "next";
import Link from "next/link";
import { notFound } from "next/navigation";
import { CoverBackdrop } from "@/components/cover-backdrop";
import { ShareWithFriends } from "@/components/friend-notes";
import { BookCover } from "@/components/ui/book-cover";
import { getBookPage, getFriendsOverview } from "@/lib/data";

export const metadata: Metadata = { title: "Share with friends" };

const MODES = ["recommend", "spot", "buddy"] as const;

/** Recommend a book to friends, leave them a note at a spot, or start a buddy read. */
export default async function ShareBookPage({ params, searchParams }: PageProps<"/books/[bookId]/share">) {
  const [{ bookId }, query] = await Promise.all([params, searchParams]);
  const [page, overview] = await Promise.all([getBookPage(bookId), getFriendsOverview()]);
  if (!page) notFound();
  const { book, shelf } = page;
  const mode = MODES.find((m) => m === query.to) ?? "recommend";
  const started = shelf && (shelf.status !== "want_to_read" || shelf.progress_percent > 0);
  return (
    <div className="mx-auto flex max-w-2xl flex-col gap-5">
      <CoverBackdrop book={book} />
      <Link href={`/books/${book.id}#friends`} className="tap-target text-sm font-medium text-ink-muted hover:text-ink">
        ← Back to the book
      </Link>
      <header className="flex items-center gap-4">
        <BookCover title={book.title} authors={book.authors} src={book.cover_url} className="w-16" />
        <div className="flex min-w-0 flex-col gap-1">
          <p className="text-xs font-semibold tracking-[0.2em] text-ink-faint uppercase">Share with friends</p>
          <h1 className="font-display text-2xl leading-tight font-semibold tracking-tight text-ink">{book.title}</h1>
          {book.authors.length > 0 && <p className="text-sm text-ink-muted">{book.authors.join(", ")}</p>}
        </div>
      </header>
      <ShareWithFriends
        bookId={book.id}
        friends={overview.friends.map(({ id, username, display_name, avatar_url }) => ({ id, username, display_name, avatar_url }))}
        startPercent={started ? (shelf.status === "finished" ? 100 : shelf.progress_percent) : null}
        initialMode={mode}
        initialFriend={typeof query.friend === "string" ? query.friend : undefined}
      />
    </div>
  );
}
