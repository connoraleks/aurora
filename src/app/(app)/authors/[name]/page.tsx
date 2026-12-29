import type { Metadata } from "next";
import { notFound } from "next/navigation";
import { BackLink } from "@/components/ui/back-link";
import { forBookSpace, readInSeries } from "@/domain/author-page";
import { booksByAuthor, isOpenLibraryAuthorKey } from "@/domain/author-search";
import { isFavoriteAuthor } from "@/lib/authors";
import { getMyShelf } from "@/lib/data";
import { createClient, getViewer } from "@/lib/supabase/server";
import { nameFrom } from "@/lib/page-name";
import { AuthorSpaceView } from "./author-space";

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
        mine={mine.map(forBookSpace)}
        finished={readInSeries(shelf)}
        favorite={favorite}
      />
    </div>
  );
}
