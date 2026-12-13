import type { Metadata } from "next";
import Link from "next/link";
import { notFound } from "next/navigation";
import { z } from "zod";
import { PageHeader } from "@/components/ui/page-header";
import { cn } from "@/lib/cn";
import { getClub } from "@/lib/data";
import { BookSearch } from "./book-search";
import { ComicSearch } from "./comic-search";

export const metadata: Metadata = { title: "Add a book" };

const tabClass = (active: boolean) =>
  cn(
    "rounded-full px-4 py-1.5 text-sm font-medium transition-colors",
    active ? "bg-primary text-primary-ink" : "glass text-ink-muted hover:text-ink",
  );

export default async function AddBookPage({ searchParams }: PageProps<"/books/add">) {
  const { club, round, type } = await searchParams;
  const clubId = z.uuid().safeParse(club).data;
  const roundId = z.uuid().safeParse(round).data;
  if ((club && !clubId) || (round && !roundId) || (roundId && !clubId)) notFound();
  const clubDetail = clubId ? await getClub(clubId) : null;
  // Any member can nominate; only admins set the club's books directly.
  if (clubId && (!clubDetail || (!roundId && clubDetail.myRole === "member"))) notFound();
  const comics = type === "comics";

  const tabHref = (comicsTab: boolean) => {
    const q = new URLSearchParams();
    if (clubId) q.set("club", clubId);
    if (roundId) q.set("round", roundId);
    if (comicsTab) q.set("type", "comics");
    const s = q.toString();
    return s ? `/books/add?${s}` : "/books/add";
  };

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
            : comics
            ? "Single issues and runs. Trades, graphic novels and manga volumes are on the Books tab too."
            : "However you're reading it: paper, ebook or audiobook. You'll log progress on the next screen."
        }
      />
      <nav aria-label="What to add" className="mb-6 flex gap-2">
        <Link href={tabHref(false)} className={tabClass(!comics)} aria-current={!comics ? "page" : undefined} replace>
          Books
        </Link>
        <Link href={tabHref(true)} className={tabClass(comics)} aria-current={comics ? "page" : undefined} replace>
          Comics
        </Link>
      </nav>
      {comics ? (
        <ComicSearch clubId={clubDetail?.id} roundId={roundId} />
      ) : (
        <BookSearch clubId={clubDetail?.id} roundId={roundId} />
      )}
    </div>
  );
}
