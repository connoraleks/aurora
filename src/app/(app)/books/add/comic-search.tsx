"use client";

import { useActionState, useEffect, useState } from "react";
import { Alert } from "@/components/ui/alert";
import { BookCover } from "@/components/ui/book-cover";
import { Button } from "@/components/ui/button";
import { Field, Input } from "@/components/ui/field";
import { comicLabel, type ComicIssue, type ComicSeries } from "@/domain/comics";
import { useNoResultsSignal } from "@/lib/usage-client";
import { addBookAction, type FormState } from "../actions";
import { PlacementFields } from "./book-search";

/**
 * Comics search: series and issues from Metron. Type "Saga" for the series, or "Saga 12"
 * for that issue. Picking a series lists its issues in order. Trades, graphic novels and
 * manga volumes are on the Books tab too (they have ISBNs).
 */
export function ComicSearch({ clubId, roundId }: { clubId?: string; roundId?: string }) {
  const [query, setQuery] = useState("");
  const [found, setFound] = useState<{ series: ComicSeries[]; issues: ComicIssue[] }>({ series: [], issues: [] });
  const [status, setStatus] = useState<"idle" | "loading" | "error" | "done">("idle");
  const [error, setError] = useState<string | null>(null);
  const [open, setOpen] = useState<ComicSeries | null>(null);
  const [state, action, pending] = useActionState<FormState, FormData>(addBookAction, {});

  useEffect(() => {
    const q = query.trim();
    if (q.length < 2) return;
    const controller = new AbortController();
    const timer = setTimeout(async () => {
      setStatus("loading");
      try {
        const res = await fetch(`/api/v1/comics/search?q=${encodeURIComponent(q)}`, { signal: controller.signal });
        const body = await res.json();
        if (!res.ok) {
          setError(body.error ?? "Comic search isn't responding.");
          setStatus("error");
          return;
        }
        setFound(body);
        setOpen(null);
        setStatus("done");
      } catch (e) {
        if ((e as Error).name !== "AbortError") {
          setError("Comic search isn't responding.");
          setStatus("error");
        }
      }
    }, 450);
    return () => {
      clearTimeout(timer);
      controller.abort();
    };
  }, [query]);

  const active = query.trim().length >= 2;
  const shown = active ? status : "idle";
  useNoResultsSignal("comic", shown === "done" && found.series.length === 0 && found.issues.length === 0);

  return (
    <div className="flex flex-col gap-6">
      {state.error && <Alert tone="danger">{state.error}</Alert>}
      <Field label="Search comics by series, or series and issue">
        {(props) => (
          <Input
            {...props}
            type="search"
            value={query}
            onChange={(e) => setQuery(e.target.value)}
            placeholder="Saga, Saga 12, Batman 2016…"
            autoFocus
          />
        )}
      </Field>

      <div aria-live="polite" className="flex flex-col gap-3">
        {shown === "loading" && <p className="text-sm text-ink-muted">Searching…</p>}
        {shown === "error" && <Alert tone="danger">{error}</Alert>}
        {shown === "done" && found.series.length === 0 && (
          <p className="text-sm text-ink-muted">
            No series found. Try the series name alone, or look for collected editions on the Books tab.
          </p>
        )}

        {active && found.issues.length > 0 && !open && (
          <IssueList issues={found.issues} action={action} pending={pending} clubId={clubId} roundId={roundId} />
        )}

        {active && open && (
          <SeriesIssues series={open} onBack={() => setOpen(null)} action={action} pending={pending} clubId={clubId} roundId={roundId} />
        )}

        {active && !open && found.series.length > 0 && (
          <ul className="flex flex-col divide-y divide-line glass rounded-2xl">
            {found.series.map((s) => (
              <li key={s.metronSeriesId}>
                <button
                  type="button"
                  onClick={() => setOpen(s)}
                  className="flex w-full flex-col gap-0.5 p-4 text-left hover:bg-surface-sunken/60"
                >
                  <span className="font-display font-semibold">{s.name}</span>
                  <span className="text-sm text-ink-muted">
                    {[
                      s.publisher,
                      s.yearBegan && (s.yearEnd ? `${s.yearBegan}–${s.yearEnd}` : `${s.yearBegan}–`),
                      s.issueCount != null && `${s.issueCount} ${s.kind === "issue" ? "issues" : "volumes"}`,
                      s.seriesType,
                    ]
                      .filter(Boolean)
                      .join(" · ")}
                  </span>
                </button>
              </li>
            ))}
          </ul>
        )}
      </div>

      <p className="text-xs text-ink-muted">
        Comic details from{" "}
        <a href="https://metron.cloud" target="_blank" rel="noreferrer" className="underline">
          Metron
        </a>
        , the open comic database.
      </p>
    </div>
  );
}

type ActionProps = {
  action: (formData: FormData) => void;
  pending: boolean;
  clubId?: string;
  roundId?: string;
};

function SeriesIssues({ series, onBack, ...rest }: { series: ComicSeries; onBack: () => void } & ActionProps) {
  const [issues, setIssues] = useState<ComicIssue[]>([]);
  const [page, setPage] = useState(1);
  const [hasMore, setHasMore] = useState(false);
  const [status, setStatus] = useState<"loading" | "error" | "done">("loading");

  useEffect(() => {
    const controller = new AbortController();
    (async () => {
      try {
        const params = new URLSearchParams({ name: series.name, kind: series.kind, page: String(page) });
        const res = await fetch(`/api/v1/comics/series/${series.metronSeriesId}?${params}`, { signal: controller.signal });
        if (!res.ok) throw new Error(String(res.status));
        const body = (await res.json()) as { issues: ComicIssue[]; hasMore: boolean };
        setIssues((prev) => (page === 1 ? body.issues : [...prev, ...body.issues]));
        setHasMore(body.hasMore);
        setStatus("done");
      } catch (e) {
        if ((e as Error).name !== "AbortError") setStatus("error");
      }
    })();
    return () => controller.abort();
  }, [series, page]);

  return (
    <div className="flex flex-col gap-3">
      <div className="flex items-center justify-between gap-2">
        <button type="button" onClick={onBack} className="text-sm text-ink-muted underline">
          All series
        </button>
        <span className="font-display font-semibold">{series.name}</span>
      </div>
      {status === "error" && <Alert tone="danger">Couldn&apos;t load this series. Try again in a minute.</Alert>}
      {issues.length > 0 && <IssueList issues={issues} {...rest} />}
      {status === "loading" && <p className="text-sm text-ink-muted">Loading issues…</p>}
      {hasMore && status === "done" && (
        <Button
          variant="secondary"
          size="sm"
          onClick={() => {
            setStatus("loading");
            setPage((p) => p + 1);
          }}
        >
          More issues
        </Button>
      )}
      {!rest.clubId && issues.length > 0 && (
        <p className="text-sm text-ink-muted">
          Caught up on a run already? Add the latest issue you read, then use &ldquo;Mark earlier issues read&rdquo; on its page.
        </p>
      )}
    </div>
  );
}

function IssueList({ issues, action, pending, clubId, roundId }: { issues: ComicIssue[] } & ActionProps) {
  return (
    <ul className="flex flex-col divide-y divide-line glass rounded-2xl">
      {issues.map((issue) => (
        <li key={issue.metronId} className="flex gap-4 p-4">
          <BookCover title={issue.title} authors={[]} src={issue.coverUrl} className="w-14" />
          <div className="flex min-w-0 flex-1 flex-col gap-1">
            <span className="font-display font-semibold">{issue.title}</span>
            <span className="text-sm text-ink-muted">
              {[issue.seriesName, comicLabel(issue.kind, issue.number), issue.storeDate ?? issue.publishedYear]
                .filter(Boolean)
                .join(" · ")}
            </span>
            <form action={action} className="mt-2 flex flex-wrap items-center gap-2">
              <input
                type="hidden"
                name="comic"
                value={JSON.stringify({
                  metronId: issue.metronId,
                  metronSeriesId: issue.metronSeriesId,
                  seriesName: issue.seriesName,
                  number: issue.number,
                  position: issue.position,
                  title: issue.title,
                  coverUrl: issue.coverUrl,
                  publishedYear: issue.publishedYear,
                  kind: issue.kind,
                })}
              />
              <PlacementFields clubId={clubId} roundId={roundId} />
              <Button type="submit" size="sm" disabled={pending}>
                {roundId ? "Nominate" : clubId ? "Choose for club" : "Add"}
              </Button>
            </form>
          </div>
        </li>
      ))}
    </ul>
  );
}
