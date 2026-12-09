import type { Metadata } from "next";
import { notFound } from "next/navigation";
import { z } from "zod";
import { PageHeader } from "@/components/ui/page-header";
import { getClub } from "@/lib/data";
import { BookSearch } from "./book-search";

export const metadata: Metadata = { title: "Add a book" };

export default async function AddBookPage({ searchParams }: PageProps<"/books/add">) {
  const { club } = await searchParams;
  const clubId = z.uuid().safeParse(club).data;
  if (club && !clubId) notFound();
  const clubDetail = clubId ? await getClub(clubId) : null;
  if (clubId && (!clubDetail || clubDetail.myRole === "member")) notFound();

  return (
    <div className="mx-auto max-w-2xl">
      <PageHeader
        eyebrow={clubDetail ? clubDetail.name : "Shelf"}
        title={clubDetail ? "Choose the club's book" : "Add a book"}
        description={
          clubDetail
            ? "Pick what the club reads now, or what's up next. Members add it to their own shelf to log progress."
            : "However you're reading it: paper, ebook or audiobook. You'll log progress on the next screen."
        }
      />
      <BookSearch clubId={clubDetail?.id} />
    </div>
  );
}
