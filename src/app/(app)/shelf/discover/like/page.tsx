import type { Metadata } from "next";
import { Suspense } from "react";
import { z } from "zod";
import { LibraryTabs } from "@/components/library-tabs";
import { SuggestionRowView } from "@/components/suggestion-card";
import { ButtonLink } from "@/components/ui/button";
import { EmptyState } from "@/components/ui/empty-state";
import { PageHeader } from "@/components/ui/page-header";
import { loadMoreLike, loadOpenRounds } from "@/lib/discovery";
import { createClient, getViewer } from "@/lib/supabase/server";

export const metadata: Metadata = { title: "More like this" };

interface Ref {
  bookId: string | null;
  openLibraryId: string | null;
  title: string;
  authors: string[];
}

async function Rows({ like }: { like: Ref }) {
  const [viewer, supabase] = await Promise.all([getViewer(), createClient()]);
  if (!viewer) return null;
  const [rows, rounds] = await Promise.all([loadMoreLike(supabase, viewer.id, like), loadOpenRounds(supabase)]);
  if (rows.length === 0) {
    return (
      <EmptyState
        title="Nothing similar found"
        action={<ButtonLink href="/shelf/discover">Back to Discover</ButtonLink>}
      >
        Open Library didn&apos;t have close matches for this one.
      </EmptyState>
    );
  }
  return (
    <div className="flex flex-col gap-10">
      {rows.map((row) => (
        <SuggestionRowView key={row.title} row={row} rounds={rounds} />
      ))}
    </div>
  );
}

const list = (v: string | string[] | undefined) => (Array.isArray(v) ? v : v ? [v] : []);

export default async function MoreLikePage({ searchParams }: PageProps<"/shelf/discover/like">) {
  const params = await searchParams;
  const title = String(list(params.title)[0] ?? "").slice(0, 500);
  const like: Ref = {
    bookId: z.uuid().safeParse(list(params.book)[0]).data ?? null,
    openLibraryId: /^OL\d+W$/.test(String(list(params.ol)[0] ?? "")) ? String(list(params.ol)[0]) : null,
    title,
    authors: list(params.author)
      .slice(0, 3)
      .map((a) => a.slice(0, 200)),
  };
  return (
    <>
      <LibraryTabs active="discover" />
      <PageHeader
        back={{ href: "/shelf/discover", label: "Discover" }}
        title={title ? `More like ${title}` : "More like this"}
        description="Books about the same things, then more by the same author."
        actions={
          <ButtonLink href="/shelf/discover" variant="secondary" size="sm">
            Back
          </ButtonLink>
        }
      />
      {title ? (
        <Suspense
          fallback={
            <div aria-busy="true" className="h-64 animate-pulse rounded-2xl bg-surface-sunken" aria-label="Loading" />
          }
        >
          <Rows like={like} />
        </Suspense>
      ) : (
        <EmptyState title="Pick a book first" action={<ButtonLink href="/shelf/discover">Back to Discover</ButtonLink>}>
          Tap More, then More like this, on any suggestion.
        </EmptyState>
      )}
    </>
  );
}
