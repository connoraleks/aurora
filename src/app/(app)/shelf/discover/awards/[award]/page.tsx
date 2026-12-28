import type { Metadata } from "next";
import Link from "next/link";
import { notFound } from "next/navigation";
import { Suspense } from "react";
import { LibraryTabs } from "@/components/library-tabs";
import { SuggestionRowView } from "@/components/suggestion-card";
import { PageHeader } from "@/components/ui/page-header";
import { PickMenu } from "@/components/ui/pick-menu";
import { ProgressBar } from "@/components/ui/progress";
import { awardBySlug, awardHref, readLine, type Award } from "@/domain/awards";
import { awardChoice, loadAward, type AwardChoice } from "@/lib/awards";
import { cn } from "@/lib/cn";
import { loadOpenRounds } from "@/lib/discovery";
import { createClient, getViewer } from "@/lib/supabase/server";

// Covers nobody picked yet are looked up after the page is sent (src/lib/suggested-covers.ts).
export const maxDuration = 60;

export async function generateMetadata({ params }: PageProps<"/shelf/discover/awards/[award]">): Promise<Metadata> {
  return { title: awardBySlug((await params).award)?.name ?? "Awards" };
}

const VIEWS = [
  { id: "years", label: "Year by year" },
  { id: "winners", label: "All winners" },
] as const;

async function AwardBooks({ award, choice }: { award: Award; choice: AwardChoice }) {
  const [viewer, supabase] = await Promise.all([getViewer(), createClient()]);
  if (!viewer) return null;
  const [page, rounds] = await Promise.all([loadAward(supabase, viewer.id, award, choice), loadOpenRounds(supabase)]);
  const { category, view, decade } = choice;
  return (
    <>
      <div className="mb-8 flex flex-col gap-4">
        <div className="flex flex-wrap items-center gap-2">
          <nav aria-label="Show" className="glass inline-flex rounded-full p-0.5">
            {VIEWS.map((v) => (
              <Link
                key={v.id}
                href={awardHref(award.slug, { category: category.slug, view: v.id })}
                aria-current={view === v.id ? "true" : undefined}
                className={cn(
                  "tap-target flex h-8 items-center rounded-full px-3.5 text-sm font-medium transition-colors",
                  view === v.id ? "bg-primary text-primary-ink" : "text-ink-muted hover:text-ink",
                )}
              >
                {v.label}
              </Link>
            ))}
          </nav>
          {page.categories.length > 1 && (
            <PickMenu
              what="Prize"
              chosen={category.slug}
              choices={page.categories.map((c) => ({ id: c.slug, label: c.name, href: awardHref(award.slug, { category: c.slug, view }) }))}
            />
          )}
          {view === "years" && page.decades.length > 1 && (
            <PickMenu
              what="Decade"
              chosen={String(decade)}
              choices={page.decades.map((d) => ({ id: String(d), label: `${d}s`, href: awardHref(award.slug, { category: category.slug, decade: d }) }))}
            />
          )}
        </div>
        <div className="flex max-w-sm flex-col gap-1.5">
          <p className="text-sm text-ink-muted">{readLine(page)}</p>
          <ProgressBar value={(100 * page.read) / Math.max(1, page.total)} label={readLine(page)} />
        </div>
      </div>
      <div className="flex flex-col gap-10">
        {page.rows.map((row) => (
          <SuggestionRowView key={row.title} row={row} rounds={rounds} />
        ))}
      </div>
    </>
  );
}

export default async function AwardPage({ params, searchParams }: PageProps<"/shelf/discover/awards/[award]">) {
  const [{ award: slug }, asked] = await Promise.all([params, searchParams]);
  const award = awardBySlug(slug);
  const one = (v: string | string[] | undefined) => (typeof v === "string" ? v : null);
  const choice = award && awardChoice(award, { category: one(asked.category), view: one(asked.view), decade: one(asked.decade) });
  if (!award || !choice) notFound();
  return (
    <>
      <LibraryTabs active="discover" />
      <PageHeader
        back={{ href: "/shelf/discover/awards", label: "Book awards" }}
        title={award.name}
        description={
          <>
            {award.about}{" "}
            <a href={award.site} target="_blank" rel="noreferrer" className="underline underline-offset-2 hover:text-ink">
              Official site
            </a>
          </>
        }
      />
      <Suspense
        key={`${choice.category.slug}-${choice.view}-${choice.decade}`}
        fallback={<div aria-busy="true" aria-label="Loading" className="h-96 animate-pulse rounded-2xl bg-surface-sunken motion-reduce:animate-none" />}
      >
        <AwardBooks award={award} choice={choice} />
      </Suspense>
    </>
  );
}
