import type { Metadata } from "next";
import { Suspense } from "react";
import { LibraryTabs } from "@/components/library-tabs";
import { SuggestionRowView } from "@/components/suggestion-card";
import { ButtonLink } from "@/components/ui/button";
import { EmptyState } from "@/components/ui/empty-state";
import { PageHeader } from "@/components/ui/page-header";
import { loadDiscover } from "@/lib/discovery";
import { createClient, getViewer } from "@/lib/supabase/server";

export const metadata: Metadata = { title: "Discover" };

async function Rows() {
  const [viewer, supabase] = await Promise.all([getViewer(), createClient()]);
  if (!viewer) return null;
  const rows = await loadDiscover(supabase, viewer.id);
  if (rows.length === 0) {
    return (
      <EmptyState title="No suggestions yet" action={<ButtonLink href="/books/add">Find a book</ButtonLink>}>
        Rate a few books you&apos;ve loved, or add friends, and suggestions will start showing up here.
      </EmptyState>
    );
  }
  return (
    <div className="flex flex-col gap-10">
      {rows.map((row) => (
        <SuggestionRowView key={`${row.id}-${row.title}`} row={row} />
      ))}
      <p className="text-xs text-ink-faint">
        Ratings and trending books come from{" "}
        <a href="https://openlibrary.org" className="underline hover:text-ink" target="_blank" rel="noreferrer">
          Open Library
        </a>
        . Friends&apos; picks only include people whose library you can already see.
      </p>
    </div>
  );
}

function RowsLoading() {
  return (
    <div className="flex flex-col gap-10" aria-busy="true" aria-label="Loading suggestions">
      {[0, 1].map((i) => (
        <div key={i} className="flex flex-col gap-3">
          <div className="h-6 w-56 animate-pulse rounded bg-surface-sunken" />
          <div className="flex gap-4 overflow-hidden">
            {[0, 1, 2, 3, 4].map((j) => (
              <div
                key={j}
                className="aspect-[2/3] w-40 shrink-0 animate-pulse rounded-[6px] bg-surface-sunken sm:w-44"
              />
            ))}
          </div>
        </div>
      ))}
    </div>
  );
}

export default function DiscoverPage() {
  return (
    <>
      <LibraryTabs active="discover" />
      <PageHeader
        eyebrow="Library"
        title="Find your next read"
        description="Picks from your friends and clubs, more of what you loved, and what's trending. Tap Not for me to hide one for good."
      />
      <Suspense fallback={<RowsLoading />}>
        <Rows />
      </Suspense>
    </>
  );
}
