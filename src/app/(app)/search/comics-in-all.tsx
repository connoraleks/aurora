"use client";

import Link from "next/link";
import { useEffect, useState } from "react";
import { SectionCard } from "@/components/ui/section-card";
import { type ComicSeries } from "@/domain/comics";
import { useTally } from "./tally";

export const comicSeriesLine = (s: ComicSeries) =>
  [
    s.publisher,
    s.yearBegan && (s.yearEnd === s.yearBegan ? `${s.yearBegan}` : s.yearEnd ? `${s.yearBegan}–${s.yearEnd}` : `${s.yearBegan}–`),
    s.issueCount != null && `${s.issueCount} ${s.kind === "issue" ? "issue" : "volume"}${s.issueCount === 1 ? "" : "s"}`,
  ]
    .filter(Boolean)
    .join(" · ");

/**
 * Comic series in the All view: the first few that fit, once you've stopped typing (the comic
 * database allows few lookups a minute, so it isn't asked on every letter). A tap opens the
 * series in the Comics view. When the lookup can't be made (too many lately, or it's down),
 * the old "Search comics for …" row stands in, so comics are never out of reach.
 */
export function ComicsInAll({ q, comicsHref, limit = 3 }: { q: string; comicsHref: string; limit?: number }) {
  const [found, setFound] = useState<{ q: string; series: ComicSeries[]; failed: boolean }>({ q: "", series: [], failed: false });
  const asks = q.trim().length >= 3;

  useEffect(() => {
    if (!asks) return;
    const controller = new AbortController();
    const timer = setTimeout(async () => {
      try {
        const res = await fetch(`/api/v1/comics/search?q=${encodeURIComponent(q)}`, { signal: controller.signal });
        if (!res.ok) return setFound({ q, series: [], failed: true });
        const body = (await res.json()) as { series?: ComicSeries[] };
        setFound({ q, series: Array.isArray(body.series) ? body.series : [], failed: false });
      } catch (error) {
        if ((error as Error).name !== "AbortError") setFound({ q, series: [], failed: true });
      }
    }, 700);
    return () => {
      clearTimeout(timer);
      controller.abort();
    };
  }, [q, asks]);

  const answered = found.q === q;
  const series = answered ? found.series : [];
  const failed = answered && found.failed;
  useTally("comics", series.length > 0 ? "some" : asks && !answered ? "loading" : "none");

  if (failed) {
    return (
      <Link href={comicsHref} replace className="glass flex items-center justify-between gap-3 rounded-2xl p-4 text-sm font-medium hover:text-accent">
        <span>
          Search comics for <span className="font-semibold">“{q}”</span>
        </span>
        <span aria-hidden>→</span>
      </Link>
    );
  }
  if (series.length === 0) return null;

  return (
    <SectionCard title="Comics">
      <ul className="-my-3 flex flex-col divide-y divide-line">
        {series.slice(0, limit).map((s) => (
          <li key={s.metronSeriesId}>
            <Link href={`${comicsHref}&series=${encodeURIComponent(s.metronSeriesId)}`} replace className="flex flex-col py-3 hover:text-accent">
              <span className="font-medium">{s.name}</span>
              <span className="text-sm text-ink-muted">{comicSeriesLine(s)}</span>
            </Link>
          </li>
        ))}
      </ul>
      {series.length > limit && (
        <Link href={comicsHref} replace className="tap-target self-start text-sm font-medium text-ink-muted hover:text-ink">
          More comics
        </Link>
      )}
    </SectionCard>
  );
}
