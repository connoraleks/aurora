import type { Metadata } from "next";
import Link from "next/link";
import { Suspense } from "react";
import { LibraryTabs } from "@/components/library-tabs";
import { BookCover } from "@/components/ui/book-cover";
import { Card } from "@/components/ui/card";
import { PageHeader } from "@/components/ui/page-header";
import { AWARD_GROUPS, awardHref, readLine } from "@/domain/awards";
import { loadAwards, type AwardSummary } from "@/lib/awards";
import { createClient, getViewer } from "@/lib/supabase/server";

export const metadata: Metadata = { title: "Awards" };

// Covers nobody picked yet are looked up after the page is sent (src/lib/suggested-covers.ts).
export const maxDuration = 60;

function AwardCard({ award }: { award: AwardSummary }) {
  const book = award.latest?.item.candidate;
  return (
    <Link href={awardHref(award.slug)} className="group block h-full rounded-2xl">
      <Card className="flex h-full gap-4 p-4 transition-colors group-hover:bg-surface-raised">
        {book && <BookCover title={book.title} authors={book.authors} src={book.coverUrl} className="w-16 shrink-0 self-start" />}
        <div className="flex min-w-0 flex-1 flex-col gap-1">
          <h3 className="font-display text-lg leading-snug font-semibold text-ink">{award.name}</h3>
          <p className="text-sm text-ink-muted">{award.about}</p>
          {book && (
            <p className="text-sm text-ink">
              <span className="font-semibold text-accent">{award.latest?.year}</span> {book.title}
            </p>
          )}
          {award.read > 0 && <p className="text-xs text-ink-faint">{readLine(award)}</p>}
        </div>
      </Card>
    </Link>
  );
}

async function Awards() {
  const [viewer, supabase] = await Promise.all([getViewer(), createClient()]);
  if (!viewer) return null;
  const awards = await loadAwards(supabase, viewer.id);
  return (
    <div className="flex flex-col gap-8">
      {AWARD_GROUPS.map((group) => ({ group, inIt: awards.filter((a) => a.group === group) }))
        .filter(({ inIt }) => inIt.length > 0)
        .map(({ group, inIt }) => (
          <section key={group} aria-label={group} className="flex flex-col gap-3">
            <h2 className="font-display text-xl font-semibold text-ink">{group}</h2>
            <ul className="grid gap-3 md:grid-cols-2 xl:grid-cols-3">
              {inIt.map((a) => (
                <li key={a.slug}>
                  <AwardCard award={a} />
                </li>
              ))}
            </ul>
          </section>
        ))}
    </div>
  );
}

export default function AwardsPage() {
  return (
    <>
      <LibraryTabs active="discover" />
      <PageHeader back={{ href: "/shelf/discover", label: "Discover" }} title="Book awards" description="Winners and nominees, year by year. Find one you haven't read." />
      <Suspense fallback={<div aria-busy="true" aria-label="Loading" className="h-96 animate-pulse rounded-2xl bg-surface-sunken motion-reduce:animate-none" />}>
        <Awards />
      </Suspense>
    </>
  );
}
