"use client";

import { useRouter } from "next/navigation";
import { useRef, useState, type ChangeEvent } from "react";
import { Alert } from "@/components/ui/alert";
import { Button } from "@/components/ui/button";
import { ProgressBar } from "@/components/ui/progress";
import { applyOptions, ImportFileError, parseExport, summarize, type ImportOptions, type ImportRow } from "@/domain/imports";
import { finishImportAction, importChunkAction, startImportAction } from "./actions";

const CHUNK = 20;
const MAX_BYTES = 20 * 1024 * 1024;

type Stage =
  | { kind: "pick" }
  | { kind: "ready"; fileName: string; rows: ImportRow[]; skipped: number }
  | { kind: "running"; done: number; total: number }
  | { kind: "done"; added: number; merged: number; unsure: number; failed: number };

const plural = (n: number, one: string, many = `${one}s`) => `${n.toLocaleString()} ${n === 1 ? one : many}`;

/** Goodreads export → summary and choices → import in small batches with a progress bar. */
export function GoodreadsImport() {
  const router = useRouter();
  const input = useRef<HTMLInputElement>(null);
  const [stage, setStage] = useState<Stage>({ kind: "pick" });
  const [error, setError] = useState<string | null>(null);
  const [options, setOptions] = useState<ImportOptions>({ wantToRead: true, reviews: true });

  async function choose(event: ChangeEvent<HTMLInputElement>) {
    const file = event.target.files?.[0];
    event.target.value = "";
    if (!file) return;
    setError(null);
    if (file.size > MAX_BYTES) return setError("That file is too big to be a Goodreads export.");
    try {
      const parsed = parseExport(await file.text());
      if (parsed.rows.length === 0) return setError("That export has no books in it.");
      setStage({ kind: "ready", fileName: file.name, rows: parsed.rows, skipped: parsed.skipped });
    } catch (e) {
      setError(e instanceof ImportFileError ? e.message : "Couldn't read that file. Choose the .csv file Goodreads gave you.");
    }
  }

  async function run(rows: ImportRow[], fileName: string) {
    const chosen = applyOptions(rows, options);
    setError(null);
    const started = await startImportAction("goodreads", fileName, chosen.length).catch(() => ({ error: "Couldn't reach Book Worms. Try again." }));
    if ("error" in started) return setError(started.error);

    const totals = { added: 0, merged: 0, unsure: 0, failed: 0 };
    setStage({ kind: "running", done: 0, total: chosen.length });
    for (let i = 0; i < chosen.length; i += CHUNK) {
      const batch = chosen.slice(i, i + CHUNK);
      let result = await importChunkAction(started.id, batch).catch(() => null);
      // One retry for a dropped connection or a slow search.
      if (!result || "error" in result) result = await importChunkAction(started.id, batch).catch(() => null);
      if (!result || "error" in result) totals.failed += batch.length;
      else {
        totals.added += result.added;
        totals.merged += result.merged;
        totals.unsure += result.unsure;
        totals.failed += result.failed;
      }
      setStage({ kind: "running", done: Math.min(i + CHUNK, chosen.length), total: chosen.length });
    }
    await finishImportAction(started.id).catch(() => undefined);
    setStage({ kind: "done", ...totals });
    router.refresh();
  }

  if (stage.kind === "running") {
    return (
      <div className="flex flex-col gap-3" aria-live="polite">
        <p className="text-sm text-ink">
          Bringing in your books… {stage.done.toLocaleString()} of {plural(stage.total, "book")}
        </p>
        <ProgressBar value={(stage.done / Math.max(stage.total, 1)) * 100} label="Import progress" />
        <p className="text-sm text-ink-muted">Keep this page open. Books without an ISBN take a moment longer to find.</p>
      </div>
    );
  }

  if (stage.kind === "done") {
    return (
      <div className="flex flex-col gap-4">
        <Alert tone={stage.failed ? "info" : "success"}>
          Added {plural(stage.added, "book")} to your library
          {stage.merged ? `, and filled in details on ${plural(stage.merged, "book")} you already had` : ""}.
          {stage.failed ? ` ${plural(stage.failed, "book")} couldn't be added; importing the same file again picks them up.` : ""}
        </Alert>
        {stage.unsure > 0 && (
          <p className="text-sm text-ink-muted">
            We weren&apos;t sure about {plural(stage.unsure, "match", "matches")}. Check them below.
          </p>
        )}
        <div className="flex flex-wrap gap-2">
          <Button onClick={() => router.push("/shelf")}>Open your library</Button>
          <Button variant="ghost" onClick={() => setStage({ kind: "pick" })}>
            Import another file
          </Button>
        </div>
      </div>
    );
  }

  if (stage.kind === "ready") {
    const s = summarize(stage.rows);
    const count = applyOptions(stage.rows, options).length;
    return (
      <div className="flex flex-col gap-4">
        {error && <Alert tone="danger">{error}</Alert>}
        <div>
          <p className="font-medium text-ink">{plural(s.total, "book")} in {stage.fileName}</p>
          <p className="text-sm text-ink-muted">
            {[
              s.finished && `${s.finished.toLocaleString()} read`,
              s.reading && `${s.reading.toLocaleString()} reading`,
              s.wantToRead && `${s.wantToRead.toLocaleString()} want to read`,
              s.didNotFinish && `${s.didNotFinish.toLocaleString()} did not finish`,
              s.shelves && plural(s.shelves, "custom shelf", "custom shelves"),
            ]
              .filter(Boolean)
              .join(" · ")}
          </p>
        </div>
        <div className="flex flex-col gap-3">
          {s.wantToRead > 0 && (
            <Toggle
              checked={options.wantToRead}
              onChange={(wantToRead) => setOptions({ ...options, wantToRead })}
              label={`Include your want-to-read list (${s.wantToRead.toLocaleString()})`}
              hint="It feeds your clubs' wishlist overlap when you opt in there."
            />
          )}
          {s.reviews > 0 && (
            <Toggle
              checked={options.reviews}
              onChange={(reviews) => setOptions({ ...options, reviews })}
              label={`Bring your reviews (${s.reviews.toLocaleString()})`}
              hint="They're seen by the same people who can see your library."
            />
          )}
        </div>
        <p className="text-sm text-ink-muted">
          Books already in your library keep their status and progress; we only fill in what&apos;s missing. Imported reads count toward
          your totals and yearly goal, not streaks or reading time. You can undo the import afterwards.
        </p>
        <div className="flex flex-wrap gap-2">
          <Button onClick={() => run(stage.rows, stage.fileName)} disabled={count === 0}>
            Import {plural(count, "book")}
          </Button>
          <Button variant="ghost" onClick={() => setStage({ kind: "pick" })}>
            Choose another file
          </Button>
        </div>
      </div>
    );
  }

  return (
    <div className="flex flex-col gap-4">
      {error && <Alert tone="danger">{error}</Alert>}
      <ol className="list-decimal space-y-1 pl-5 text-sm text-ink-muted">
        <li>
          On a computer or your phone&apos;s browser, open{" "}
          <a href="https://www.goodreads.com/review/import" target="_blank" rel="noreferrer" className="underline hover:text-ink">
            Goodreads&apos; Import and export page
          </a>
          . (The Goodreads app can&apos;t export.)
        </li>
        <li>Choose <span className="text-ink">Export Library</span>. Goodreads can take a few minutes to make the file.</li>
        <li>When the download link appears, save the file, then choose it below.</li>
      </ol>
      <input ref={input} type="file" accept=".csv,text/csv" className="sr-only" onChange={choose} aria-label="Goodreads export file" />
      <div>
        <Button onClick={() => input.current?.click()}>Choose your Goodreads file</Button>
      </div>
      <p className="text-xs text-ink-faint">The file is read on this page and never stored. Private notes are left behind.</p>
    </div>
  );
}

function Toggle({ checked, onChange, label, hint }: { checked: boolean; onChange: (v: boolean) => void; label: string; hint: string }) {
  return (
    <label className="flex cursor-pointer items-start gap-3">
      <input type="checkbox" role="switch" checked={checked} onChange={(e) => onChange(e.target.checked)} className="mt-1 size-5 shrink-0 accent-accent" />
      <span className="flex flex-col">
        <span className="text-sm text-ink">{label}</span>
        <span className="text-xs text-ink-muted">{hint}</span>
      </span>
    </label>
  );
}
