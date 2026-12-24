import type { Metadata } from "next";
import Link from "next/link";
import { notFound } from "next/navigation";
import { Suspense } from "react";
import { AuthorPhoto } from "@/components/author-photo";
import { MorphCover } from "@/components/cover-morph";
import { PageHeader } from "@/components/ui/page-header";
import { SectionCard } from "@/components/ui/section-card";
import { authorPhotoUrl, booksByAuthor, isOpenLibraryAuthorKey } from "@/domain/author-search";
import { bookKey, LIBRARY_STATUS_LABELS } from "@/domain/search";
import { findAuthor } from "@/lib/authors";
import { getMyShelf } from "@/lib/data";
import { AuthorBooks } from "./author-books";
import { BookMenu } from "@/components/book-menu";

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
 * An author's page: your books by them first, then their other books from the catalog, most
 * read first. Reached from an author result in Search or an author's name on a book's page.
 * Books keep authors as plain names, so the page goes by name (plus the catalog's id when the
 * link had one). The iPhone app has the same screen (Authors/AuthorView.swift).
 */
export default async function AuthorPage({ params, searchParams }: PageProps<"/authors/[name]">) {
  const name = nameFrom((await params).name);
  if (name.length < 2) notFound();
  const { key: rawKey } = await searchParams;
  const key = isOpenLibraryAuthorKey(rawKey) ? rawKey : null;
  const mine = booksByAuthor(await getMyShelf(), name);

  return (
    <div className="mx-auto flex w-full max-w-2xl flex-col gap-5">
      <Suspense fallback={<Header name={name} photo={key ? authorPhotoUrl(key) : null} />}>
        <KnownHeader name={name} openLibraryKey={key} />
      </Suspense>

      {mine.length > 0 && (
        <SectionCard title="In your library" aside={<span className="text-sm text-ink-faint tabular-nums">{mine.length}</span>}>
          <ul className="-my-3 flex flex-col divide-y divide-line">
            {mine.map((e) => (
              <li key={e.id}>
                <BookMenu bookId={e.book_id} title={e.book.title} compact>
                  <Link href={`/books/${e.book_id}`} className="flex items-center gap-3 py-3 hover:text-accent">
                    <MorphCover bookId={e.book_id} title={e.book.title} authors={e.book.authors} src={e.book.cover_url} className="w-10" />
                    <span className="flex min-w-0 flex-col">
                      <span className="truncate font-medium">{e.book.title}</span>
                      <span className="truncate text-sm text-ink-muted">{LIBRARY_STATUS_LABELS[e.status]}</span>
                    </span>
                  </Link>
                </BookMenu>
              </li>
            ))}
          </ul>
        </SectionCard>
      )}

      <AuthorBooks name={name} openLibraryKey={key} shown={mine.map((e) => bookKey(e.book.title, e.book.authors[0]))} />
    </div>
  );
}

function Header({ name, photo, years }: { name: string; photo: string | null; years?: string | null }) {
  return (
    <PageHeader
      back={{ href: `/search?${new URLSearchParams({ q: name, type: "authors" })}`, label: "Search" }}
      lead={<AuthorPhoto name={name} src={photo} size="lg" />}
      title={name}
      description={years ?? undefined}
    />
  );
}

/** The header once the catalog has said who this is (their photo and years). */
async function KnownHeader({ name, openLibraryKey }: { name: string; openLibraryKey: string | null }) {
  const author = await findAuthor(name, openLibraryKey);
  return <Header name={name} photo={author?.photoUrl ?? (openLibraryKey ? authorPhotoUrl(openLibraryKey) : null)} years={author?.years} />;
}
