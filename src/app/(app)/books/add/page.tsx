import type { Metadata } from "next";
import Link from "next/link";
import { notFound } from "next/navigation";
import { Suspense } from "react";
import { z } from "zod";
import { PageHeader } from "@/components/ui/page-header";
import { cn } from "@/lib/cn";
import { getClub, getVoteWishes, type ClubDetail } from "@/lib/data";
import { getViewer } from "@/lib/supabase/server";
import { ChooseFromWishlists } from "../../clubs/[clubId]/vote/from-wishlists";
import { BookSearch, ClubPlacementProvider } from "./book-search";
import { ComicSearch } from "./comic-search";

export const metadata: Metadata = { title: "Add a book" };

const tabClass = (active: boolean) =>
  cn(
    "rounded-full px-4 py-1.5 text-sm font-medium transition-colors",
    active ? "bg-primary text-primary-ink" : "glass text-ink-muted hover:text-ink",
  );

/** Nominating: what the club wants to read, to choose from before searching. */
async function Suggestions({ club, roundId }: { club: ClubDetail; roundId: string }) {
  const [{ books, lists }, viewer] = await Promise.all([getVoteWishes(club), getViewer()]);
  return (
    <ChooseFromWishlists
      club={club}
      roundId={roundId}
      books={books}
      lists={lists.length}
      mine={lists.some((l) => l.user_id === viewer?.id)}
      canNominate
      returns
    />
  );
}

export default async function AddBookPage({ searchParams }: PageProps<"/books/add">) {
  const { club, round, type, as, from, title } = await searchParams;
  const clubId = z.uuid().safeParse(club).data;
  const roundId = z.uuid().safeParse(round).data;
  if ((club && !clubId) || (round && !roundId) || (roundId && !clubId)) notFound();
  const clubDetail = clubId ? await getClub(clubId) : null;
  // Any member can nominate; only admins set the club's books directly.
  if (clubId && (!clubDetail || (!roundId && clubDetail.myRole === "member"))) notFound();
  const comics = type === "comics";
  // From Search's "Add it by hand": the form opens with what was typed, and Back returns there.
  const fromSearch = from === "search" && !clubId;
  const typed = fromSearch && typeof title === "string" ? title.trim().slice(0, 200) : "";
  // Choosing a new "Reading now" book finishes the club's current one. While there is one, the
  // page starts on Up next, and replacing it is a choice the admin makes on purpose.
  const current = !roundId ? clubDetail?.currentBooks.find((cb) => cb.status === "current") : undefined;
  const clubDefault: "current" | "upcoming" = as === "current" || !current ? "current" : "upcoming";
  const replacing = current && clubDefault === "current" ? current : undefined;

  const tabHref = (comicsTab: boolean) => {
    const q = new URLSearchParams();
    if (clubId) q.set("club", clubId);
    if (roundId) q.set("round", roundId);
    if (comicsTab) q.set("type", "comics");
    if (as === "upcoming" || as === "current") q.set("as", as);
    if (fromSearch) q.set("from", "search");
    if (typed) q.set("title", typed);
    const s = q.toString();
    return s ? `/books/add?${s}` : "/books/add";
  };

  return (
    <div className="mx-auto max-w-2xl">
      <PageHeader
        back={
          clubDetail
            ? roundId
              ? { href: `/clubs/${clubDetail.id}/vote`, label: "Vote" }
              : { href: `/clubs/${clubDetail.id}`, label: clubDetail.name }
            : fromSearch
              ? { href: typed ? `/search?q=${encodeURIComponent(typed)}&type=books` : "/search?type=books", label: "Search" }
              : { href: "/shelf", label: "Library" }
        }
        title={roundId ? "Nominate a book" : clubDetail ? (replacing ? `Replace ${replacing.book.title}` : current ? "Add to Up next" : "Choose the club's book") : "Add a book"}
        description={
          roundId
            ? "Suggest something for the club to vote on. Add a line on why, if you like."
            : clubDetail
            ? replacing
              ? `A book picked for Reading now replaces ${replacing.book.title}, which moves to the club's finished books. Pick Up next to keep reading it.`
              : current
              ? `Add what the club reads after ${current.book.title}. Members add it to their own library to log progress.`
              : "Pick what the club reads now, or what's up next. Members add it to their own library to log progress."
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
      <ClubPlacementProvider defaultStatus={clubDefault} currentTitle={current?.book.title ?? null}>
        {comics ? (
          <ComicSearch clubId={clubDetail?.id} roundId={roundId} />
        ) : (
          <BookSearch
            clubId={clubDetail?.id}
            roundId={roundId}
            byHand={fromSearch}
            byHandTitle={typed}
            suggestions={
              clubDetail &&
              roundId && (
                <Suspense>
                  <Suggestions club={clubDetail} roundId={roundId} />
                </Suspense>
              )
            }
          />
        )}
      </ClubPlacementProvider>
    </div>
  );
}
