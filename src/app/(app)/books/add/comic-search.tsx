"use client";

import Link from "next/link";
import { useActionState, useEffect, useState } from "react";
import { Alert } from "@/components/ui/alert";
import { BookCover } from "@/components/ui/book-cover";
import { Button } from "@/components/ui/button";
import { Field, Input } from "@/components/ui/field";
import { comicLabel, type ComicIssue, type ComicSeries } from "@/domain/comics";
import { useNoResultsSignal } from "@/lib/usage-client";
import { addBookAction, addComicSeriesAction, type FormState } from "../actions";
import { PlacementFields } from "./book-search";

/**
 * Comics search: series and issues from Metron. Type "Saga" for the series, or "Saga 12"
 * for that issue. Picking a series lists its issues in order. Trades, graphic novels and
 * manga volumes are on the Books tab too (they have ISBNs).
 */
/**
 * `query`, when given, comes from outside (the Search tab's box) and the component shows no
 * box of its own. `openSeriesId` opens that series' issues once the results are in (a series
 * tapped in Search's All view).
 */
export function ComicSearch({ clubId, roundId, query: outside, openSeriesId }: { clubId?: string; roundId?: string; query?: string; openSeriesId?: string }) {
  const [typed, setQuery] = useState("");
  const query = outside ?? typed;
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
        setOpen((body.series as ComicSeries[] | undefined)?.find((s) => s.metronSeriesId === openSeriesId) ?? null);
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
  }, [query, openSeriesId]);

  const active = query.trim().length >= 2;
  const shown = active ? status : "idle";
  useNoResultsSignal("comic", shown === "done" && found.series.length === 0 && found.issues.length === 0);

  return (
    <div className="flex flex-col gap-6">
      {state.error && <Alert tone="danger">{state.error}</Alert>}
      {outside === undefined && (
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
      )}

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
                      s.issueCount != null && `${s.issueCount} ${s.kind === "issue" ? "issue" : "volume"}${s.issueCount === 1 ? "" : "s"}`,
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
  /** Issues a trade on the reader's shelf already collects: Metron id → that trade's title. */
  const [inTrades, setInTrades] = useState<Record<string, string>>({});

  useEffect(() => {
    const controller = new AbortController();
    (async () => {
      try {
        const params = new URLSearchParams({ name: series.name, kind: series.kind, page: String(page) });
        const res = await fetch(`/api/v1/comics/series/${series.metronSeriesId}?${params}`, { signal: controller.signal });
        if (!res.ok) throw new Error(String(res.status));
        const body = (await res.json()) as { issues: ComicIssue[]; hasMore: boolean; inTrades?: Record<string, string> };
        setIssues((prev) => (page === 1 ? body.issues : [...prev, ...body.issues]));
        setInTrades((prev) => (page === 1 ? (body.inTrades ?? {}) : { ...prev, ...body.inTrades }));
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
      {!rest.clubId && issues.length > 1 && (
        <WholeSeries series={series} count={hasMore ? series.issueCount : issues.length} covered={tradeNote(issues, inTrades)} />
      )}
      {issues.length > 0 && <IssueList issues={issues} inTrades={inTrades} {...rest} />}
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
          Only read part of it? Add the last issue you read, then use &ldquo;Mark earlier issues read&rdquo; on its page.
        </p>
      )}
    </div>
  );
}

const selectClass = "h-10 rounded-xl border border-line bg-surface-sunken px-3 text-[15px] text-ink";

/**
 * The whole run in one step, for someone who has read it (or means to): every issue goes in
 * as read, or on Want to read, instead of adding them one at a time.
 */
function WholeSeries({ series, count, covered }: { series: ComicSeries; count: number | null; covered: string | null }) {
  const [state, action, pending] = useActionState<FormState, FormData>(addComicSeriesAction, {});
  const [when, setWhen] = useState("earlier");
  const [today] = useState(() => new Date().toLocaleDateString("en-CA"));
  const noun = series.kind === "issue" ? "issues" : "volumes";
  return (
    <form action={action} className="glass flex flex-col gap-3 rounded-2xl p-4">
      <input type="hidden" name="metronSeriesId" value={series.metronSeriesId} />
      <input type="hidden" name="seriesName" value={series.name} />
      <input type="hidden" name="kind" value={series.kind} />
      <div className="flex flex-col gap-0.5">
        <span className="font-display font-semibold">Add the whole series</span>
        <span className="text-sm text-ink-muted">
          {count != null ? `All ${count} ${noun} in one step.` : `Every ${noun === "issues" ? "issue" : "volume"} in one step.`} Ones already in your
          library stay as they are.
        </span>
        {covered && <span className="text-sm text-ink">{covered}</span>}
      </div>
      <div className="flex flex-wrap items-center gap-2">
        <Button type="submit" name="status" value="finished" size="sm" disabled={pending}>
          I&apos;ve read them all
        </Button>
        <select name="finishedWhen" value={when} onChange={(e) => setWhen(e.target.value)} className={selectClass} aria-label="When you finished">
          <option value="earlier">A while ago</option>
          <option value="date">On a date…</option>
        </select>
        {when === "date" && <Input type="date" name="finishedOn" max={today} aria-label="Finished on" className="h-10 w-44" />}
      </div>
      <div>
        <Button type="submit" name="status" value="want_to_read" size="sm" variant="secondary" disabled={pending}>
          Want to read them all
        </Button>
      </div>
      {pending && <p className="text-sm text-ink-muted">Adding…</p>}
      {state.error && <Alert tone="danger">{state.error}</Alert>}
      {state.ok && (
        <p className="text-sm text-ink-muted">
          {state.ok}{" "}
          <Link href="/shelf" className="tap-target underline">
            See your library
          </Link>
        </p>
      )}
    </form>
  );
}

/**
 * "Your World War Hulk HC already has 5 of these." Said before adding, so a story read in a
 * trade isn't logged again as issues by accident. Null when no trade covers any.
 */
function tradeNote(issues: readonly ComicIssue[], inTrades: Record<string, string>): string | null {
  const titles = new Map<string, number>();
  for (const issue of issues) {
    const title = inTrades[issue.metronId];
    if (title) titles.set(title, (titles.get(title) ?? 0) + 1);
  }
  if (titles.size === 0) return null;
  const covered = issues.filter((i) => inTrades[i.metronId]).length;
  if (titles.size > 1) return `Trades in your library already have ${covered} of these.`;
  return `Your ${[...titles.keys()][0]} already has ${covered} of these.`;
}

function IssueList({
  issues,
  inTrades = {},
  action,
  pending,
  clubId,
  roundId,
}: { issues: ComicIssue[]; inTrades?: Record<string, string> } & ActionProps) {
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
            {inTrades[issue.metronId] && <span className="text-sm text-ink">In your {inTrades[issue.metronId]}</span>}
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
