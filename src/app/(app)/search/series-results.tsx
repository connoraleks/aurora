"use client";

import { ResultLink, ResultList, SeriesStack } from "@/components/result-row";
import { SectionCard } from "@/components/ui/section-card";
import { answeredFor, useCatalogSearch } from "@/components/use-catalog-search";
import { mergeSeries, seriesHref, seriesLine, type SeriesMatch } from "@/domain/series-search";

/**
 * The Series view: the series among your own books at once (`mine`, matched on the server), then
 * the catalogs' a moment later. A tap opens the series, with every book in order.
 */
export function SeriesResults({ q, mine, limit }: { q: string; mine: SeriesMatch[]; limit: number }) {
  const search = useCatalogSearch("series", q, { waitMs: 500, minLetters: 3 });
  const asks = q.trim().length >= 3;
  const series = mergeSeries(mine, answeredFor(search, q)?.results ?? [], limit);

  if (series.length === 0) {
    const settled = search.settled === q.trim();
    return (
      <p className="text-sm text-ink-muted">
        {!asks
          ? "Type one more letter to look for series."
          : !settled
            ? "Searching…"
            : search.status === "error"
              ? "Series search isn't responding. Try again in a moment."
              : "No series match. Try the series' name, or look for one of its books."}
      </p>
    );
  }

  return (
    <SectionCard title="Series">
      <ResultList>
        {series.map((s) => (
          <ResultLink key={`${s.key}|${s.author}`} href={seriesHref(s.name, s.author)} lead={<SeriesStack books={s.books} name={s.name} />} title={s.name} line={seriesLine(s)} />
        ))}
      </ResultList>
    </SectionCard>
  );
}
