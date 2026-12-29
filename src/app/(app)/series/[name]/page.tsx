import type { Metadata } from "next";
import { notFound } from "next/navigation";
import { BackLink } from "@/components/ui/back-link";
import { forBookSpace } from "@/domain/author-page";
import { shelfForSeries } from "@/domain/series-search";
import { getMyShelf } from "@/lib/data";
import { nameFrom } from "@/lib/page-name";
import { SeriesSpaceView } from "./series-space";

export async function generateMetadata({ params }: PageProps<"/series/[name]">): Promise<Metadata> {
  return { title: nameFrom((await params).name) };
}

/**
 * A series: every book of it in reading order, yours marked, and a way to add the rest at once.
 * Reached from Search. Books keep their series as a plain name, so the page goes by name, with
 * the author along for a name two of them use. Your half is drawn with the page; the catalogs'
 * arrives a moment later. The iPhone app has the same screen (Search/SeriesView.swift).
 */
export default async function SeriesPage({ params, searchParams }: PageProps<"/series/[name]">) {
  const name = nameFrom((await params).name);
  if (!name) notFound();
  const { author: rawAuthor } = await searchParams;
  const author = (typeof rawAuthor === "string" ? rawAuthor.trim().slice(0, 200) : "") || null;
  const mine = shelfForSeries(name, author, await getMyShelf());

  return (
    <div className="mx-auto flex w-full max-w-2xl flex-col gap-5">
      <BackLink href={`/search?${new URLSearchParams({ q: name, type: "series" })}`} label="Search" />
      <SeriesSpaceView key={`${name}|${author}`} name={name} author={author} mine={mine.map(forBookSpace)} />
    </div>
  );
}
