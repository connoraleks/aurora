import type { Metadata } from "next";
import { notFound } from "next/navigation";
import { z } from "zod";
import { PageHeader } from "@/components/ui/page-header";
import { getClub } from "@/lib/data";
import { BookSearch } from "./book-search";

export const metadata: Metadata = { title: "Add a book" };

export default async function AddBookPage({ searchParams }: PageProps<"/books/add">) {
  const { club, round } = await searchParams;
  const clubId = z.uuid().safeParse(club).data;
  const roundId = z.uuid().safeParse(round).data;
  if ((club && !clubId) || (round && !roundId) || (roundId && !clubId)) notFound();
  const clubDetail = clubId ? await getClub(clubId) : null;
  // Any member can nominate; only admins set the club's books directly.
  if (clubId && (!clubDetail || (!roundId && clubDetail.myRole === "member"))) notFound();

  return (
    <div className="mx-auto max-w-2xl">
      <PageHeader
        eyebrow={clubDetail ? clubDetail.name : "Library"}
        title={roundId ? "Nominate a book" : clubDetail ? "Choose the club's book" : "Add a book"}
        description={
          roundId
            ? "Suggest something for the club to vote on. Add a line on why, if you like."
            : clubDetail
            ? "Pick what the club reads now, or what's up next. Members add it to their own library to log progress."
            : "However you're reading it: paper, ebook or audiobook. You'll log progress on the next screen."
        }
      />
      <BookSearch clubId={clubDetail?.id} roundId={roundId} />
    </div>
  );
}
