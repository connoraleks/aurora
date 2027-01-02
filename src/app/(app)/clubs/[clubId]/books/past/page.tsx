import type { Metadata } from "next";
import { notFound, redirect } from "next/navigation";
import { PageHeader } from "@/components/ui/page-header";
import { PAST_WORDS, pastBookIdeas, pastBookKey } from "@/domain/club-past-books";
import { dayKey } from "@/domain/stats";
import { getClubRoom } from "@/lib/club-room";
import { getClub, getFinishedClubBooks } from "@/lib/data";
import { getViewerTimeZone } from "@/lib/time-zone";
import { PastBooks } from "./past-books";

export const metadata: Metadata = { title: PAST_WORDS.title };

/** Where a club's admins put the books it read before Book Worms, or outside it, on its shelf. */
export default async function PastBooksPage({ params }: PageProps<"/clubs/[clubId]/books/past">) {
  const { clubId } = await params;
  const club = await getClub(clubId);
  if (!club) notFound();
  if (club.myRole === "member") redirect(`/clubs/${club.id}/books`);
  const timeZone = await getViewerTimeZone();
  const [room, finished] = await Promise.all([getClubRoom(club.id, timeZone), getFinishedClubBooks(club.id)]);
  const current = club.currentBooks.find((cb) => cb.status === "current")?.book ?? null;
  const shelf = finished.map((cb) => cb.book);
  return (
    <div className="mx-auto w-full max-w-2xl">
      <PageHeader back={{ href: `/clubs/${club.id}/books`, label: "Books" }} title={PAST_WORDS.title} description={PAST_WORDS.intro} />
      <PastBooks
        clubId={club.id}
        shelf={shelf.map(pastBookKey)}
        current={current && pastBookKey(current)}
        ideas={pastBookIdeas(room?.shared ?? [], current ? [...shelf, current] : shelf)}
        today={dayKey(new Date(), timeZone)}
      />
    </div>
  );
}
