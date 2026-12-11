import type { Metadata } from "next";
import { headers } from "next/headers";
import Link from "next/link";
import { notFound } from "next/navigation";
import { Card, CardBody } from "@/components/ui/card";
import { EmptyState } from "@/components/ui/empty-state";
import { preferredLanguage, type CoverOption } from "@/domain/covers";
import { listCoverOptions, type CoverBook } from "@/lib/covers";
import { createClient } from "@/lib/supabase/server";
import { chooseCoverAction } from "../../cover-actions";

export const metadata: Metadata = { title: "Choose a cover" };

const LANGUAGE_NAMES: Record<string, string> = {
  eng: "English", spa: "Spanish", fre: "French", ger: "German", ita: "Italian", por: "Portuguese",
  dut: "Dutch", jpn: "Japanese", chi: "Chinese", kor: "Korean", rus: "Russian", pol: "Polish",
};

export default async function ChooseCoverPage({ params, searchParams }: PageProps<"/books/[bookId]/cover">) {
  const { bookId } = await params;
  const failed = (await searchParams).error === "1";
  const supabase = await createClient();
  const { data: book } = await supabase
    .from("books")
    .select("id, title, authors, isbn13, open_library_id, cover_url")
    .eq("id", bookId)
    .maybeSingle<CoverBook>();
  if (!book) notFound();

  let options: CoverOption[] = [];
  let unavailable = false;
  try {
    options = await listCoverOptions(book, preferredLanguage((await headers()).get("accept-language")));
  } catch {
    unavailable = true;
  }

  return (
    <div className="flex flex-col gap-6">
      <div className="flex flex-col gap-1">
        <Link href={`/books/${book.id}`} className="text-sm text-ink-muted hover:text-ink">
          ← {book.title}
        </Link>
        <h1 className="font-display text-3xl font-semibold tracking-tight">Choose a cover</h1>
        <p className="text-ink-muted">
          Pick the edition you know. Everyone in your clubs sees the cover you choose.
        </p>
        {failed && <p className="text-danger text-sm">That didn&apos;t save. Add the book to your shelf first, then try again.</p>}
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
              <form action={chooseCoverAction} className="flex flex-col gap-1.5">
                <input type="hidden" name="bookId" value={book.id} />
                <input type="hidden" name="coverUrl" value={o.coverUrl} />
                <button
                  type="submit"
                  disabled={o.current}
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
