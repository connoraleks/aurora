import type { Metadata } from "next";
import { headers } from "next/headers";
import { notFound } from "next/navigation";
import { z } from "zod";
import { Card, CardBody } from "@/components/ui/card";
import { EmptyState } from "@/components/ui/empty-state";
import { preferredLanguage, type CoverOption } from "@/domain/covers";
import { listCoverOptions, type CoverBook } from "@/lib/covers";
import { createClient, getViewer } from "@/lib/supabase/server";
import { chooseClubCoverAction, chooseCoverAction } from "../../cover-actions";
import { UploadCover } from "./upload-cover";
import { BackField } from "@/components/back-trail";
import { BackLink } from "@/components/ui/back-link";

export const metadata: Metadata = { title: "Choose cover art" };

const LANGUAGE_NAMES: Record<string, string> = {
  eng: "English", spa: "Spanish", fre: "French", ger: "German", ita: "Italian", por: "Portuguese",
  dut: "Dutch", jpn: "Japanese", chi: "Chinese", kor: "Korean", rus: "Russian", pol: "Polish",
};

export default async function ChooseCoverPage({ params, searchParams }: PageProps<"/books/[bookId]/cover">) {
  const { bookId } = await params;
  const query = await searchParams;
  const failed = query.error === "1";
  // ?clubBook=… picks the club's cover art instead of the reader's own (owner and admins).
  const clubBookId = typeof query.clubBook === "string" && z.uuid().safeParse(query.clubBook).success ? query.clubBook : null;
  const supabase = await createClient();
  const viewer = await getViewer();
  const [{ data: book }, { data: mine }, { data: clubBook }] = await Promise.all([
    supabase.from("books").select("id, title, authors, isbn13, open_library_id, cover_url").eq("id", bookId).maybeSingle<CoverBook>(),
    supabase.from("user_books").select("cover_url").eq("user_id", viewer?.id ?? "").eq("book_id", bookId).maybeSingle<{ cover_url: string | null }>(),
    clubBookId
      ? supabase
          .from("club_books")
          .select("id, club_id, cover_url, cover_chosen, club:clubs!inner(name)")
          .eq("id", clubBookId)
          .eq("book_id", bookId)
          .maybeSingle<{ id: string; club_id: string; cover_url: string | null; cover_chosen: boolean; club: { name: string } }>()
      : Promise.resolve({ data: null }),
  ]);
  if (!book || (clubBookId && !clubBook)) notFound();
  const forClub = clubBook ?? null;
  const canSave = forClub ? true : !!mine; // the RPC checks club admin rights
  const shown = forClub ? (forClub.cover_url ?? book.cover_url) : (mine?.cover_url ?? book.cover_url);
  const action = forClub ? chooseClubCoverAction : chooseCoverAction;
  const hidden = (
    <>
      <input type="hidden" name="bookId" value={book.id} />
      {forClub && <input type="hidden" name="clubBookId" value={forClub.id} />}
      {/* Picked from a book's menu in the Library, it goes back there. */}
      <BackField href={forClub ? `/clubs/${forClub.club_id}/books/${forClub.id}` : `/books/${book.id}`} />
    </>
  );

  let options: CoverOption[] = [];
  let unavailable = false;
  try {
    options = await listCoverOptions(
      { ...book, cover_url: shown },
      preferredLanguage((await headers()).get("accept-language")),
    );
  } catch {
    unavailable = true;
  }

  return (
    <div className="flex flex-col gap-6">
      <div className="flex flex-col gap-1">
        <BackLink href={forClub ? `/clubs/${forClub.club_id}/books/${forClub.id}` : `/books/${book.id}`} label={forClub ? forClub.club.name : book.title} />
        <h1 className="font-display text-3xl font-semibold tracking-tight">
          {forClub ? "Choose the club's cover art" : "Choose cover art"}
        </h1>
        <p className="text-ink-muted">
          {forClub
            ? `What ${forClub.club.name} shows for ${book.title}. It follows the owner's cover art until you pick one.`
            : "Show off the edition you own. Your pick appears in your library, on your profile and in what friends see you reading."}
        </p>
        {!canSave && <p className="text-sm text-ink-muted">Add the book to your library to choose its cover art.</p>}
        {failed && (
          <p className="text-danger text-sm">
            {forClub ? "That didn't save. Only the club's owner and admins can choose its cover." : "That didn't save. Try again."}
          </p>
        )}
        {!forClub && viewer && canSave && <UploadCover bookId={book.id} userId={viewer.id} />}
        {(forClub ? forClub.cover_chosen : !!mine?.cover_url) && (
          <form action={action}>
            {hidden}
            <input type="hidden" name="coverUrl" value="" />
            <button type="submit" className="text-sm font-semibold text-accent hover:underline">
              {forClub ? "Go back to the owner's cover art" : "Go back to the standard cover"}
            </button>
          </form>
        )}
      </div>

      {options.length === 0 ? (
        <Card>
          <CardBody>
            <EmptyState title={unavailable ? "Open Library didn't answer" : "No other covers found"}>
              {unavailable ? "Try again in a minute." : "Open Library doesn't list other editions of this book with covers."}
            </EmptyState>
          </CardBody>
        </Card>
      ) : (
        <ul className="grid grid-cols-3 gap-4 sm:grid-cols-4 lg:grid-cols-6">
          {options.map((o) => (
            <li key={o.coverUrl}>
              <form action={action} className="flex flex-col gap-1.5">
                {hidden}
                <input type="hidden" name="coverUrl" value={o.coverUrl} />
                <button
                  type="submit"
                  disabled={o.current || !canSave}
                  aria-label={`Use the ${o.label} cover`}
                  className={`overflow-hidden rounded-md border transition hover:-translate-y-0.5 disabled:hover:translate-y-0 ${o.current ? "border-accent ring-2 ring-accent" : "border-line hover:border-line-strong"}`}
                >
                  {/* eslint-disable-next-line @next/next/no-img-element -- covers come from Open Library */}
                  <img src={o.coverUrl.replace("-L.jpg", "-M.jpg")} alt="" className="aspect-[2/3] w-full object-cover" loading="lazy" />
                </button>
                <span className="text-xs leading-snug text-ink-muted">
                  {o.current ? <strong className="text-ink">Current · </strong> : o.recommended ? <strong className="text-ink">Suggested · </strong> : null}
                  {o.label}
                  {o.language && o.language !== "eng" && ` · ${LANGUAGE_NAMES[o.language] ?? o.language}`}
                </span>
              </form>
            </li>
          ))}
        </ul>
      )}
    </div>
  );
}
