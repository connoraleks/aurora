import type { Metadata } from "next";
import { notFound } from "next/navigation";
import { BackLink } from "@/components/ui/back-link";
import { readInSeries, type AuthorShelfEntry } from "@/domain/author-page";
import { booksByAuthor, isOpenLibraryAuthorKey } from "@/domain/author-search";
import { isFavoriteAuthor } from "@/lib/authors";
import { getMyShelf } from "@/lib/data";
import { createClient, getViewer } from "@/lib/supabase/server";
import { AuthorSpaceView } from "./author-space";

const nameFrom = (raw: string) => {
  try {
    return decodeURIComponent(raw).trim().slice(0, 200);
  } catch {
    return raw.trim().slice(0, 200);
  }
};

export async function generateMetadata({ params }: PageProps<"/authors/[name]">): Promise<Metadata> {
  return { title: nameFrom((await params).name) };
}

/**
 * An author's page, as your place in their books (src/domain/author-page.ts): who they are, the
 * book to read next, each series in order with yours ticked off, and the rest. Your half is
 * drawn with the page; the catalog's arrives a moment later. Reached from an author result in
 * Search or an author's name on a book's page. Books keep authors as plain names, so the page
 * goes by name (plus the catalog's id when the link had one). The iPhone app has the same
 * screen (Search/AuthorView.swift).
 */
export default async function AuthorPage({ params, searchParams }: PageProps<"/authors/[name]">) {
  const name = nameFrom((await params).name);
  if (name.length < 2) notFound();
  const { key: rawKey } = await searchParams;
  const [shelf, viewer, supabase] = await Promise.all([getMyShelf(), getViewer(), createClient()]);
  const favorite = viewer ? await isFavoriteAuthor(supabase, viewer.id, name).catch(() => false) : false;
  const mine = booksByAuthor(shelf, name);

  return (
    <div className="mx-auto flex w-full max-w-3xl flex-col gap-5">
      <BackLink href={`/search?${new URLSearchParams({ q: name, type: "authors" })}`} label="Search" />
      <AuthorSpaceView
        key={name}
        name={name}
        openLibraryKey={isOpenLibraryAuthorKey(rawKey) ? rawKey : null}
        mine={mine.map(forPage)}
        finished={readInSeries(shelf)}
        favorite={favorite}
      />
    </div>
  );
}

/** Only what the page draws: a review or a note stays out of the page's data. */
function forPage(e: Awaited<ReturnType<typeof getMyShelf>>[number]): AuthorShelfEntry {
  const { id, title, subtitle, authors, cover_url, page_count, published_year, series_name, series_position, series_count } = e.book;
  return {
    id: e.id,
    status: e.status,
    updated_at: e.updated_at,
    rating: e.rating,
    total_pages: e.total_pages,
    series_name: e.series_name,
    series_position: e.series_position,
    title_series: e.title_series,
    book: { id, title, subtitle, authors, cover_url, page_count, published_year, series_name, series_position, series_count },
  };
}
