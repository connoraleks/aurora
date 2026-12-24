"use client";

import { useActionState, useState, useTransition } from "react";
import { Alert } from "@/components/ui/alert";
import { Button } from "@/components/ui/button";
import { Input, Textarea } from "@/components/ui/field";
import type { AudibleCandidate } from "@/domain/audible";
import type { ChapterLists } from "@/domain/chapters";
import { formatDuration, toClock } from "@/domain/progress";
import {
  fetchAudibleChaptersAction,
  saveChapterListAction,
  searchAudibleAction,
  type ChapterFormState,
} from "../chapter-actions";

function clock(seconds: number) {
  const h = Math.floor(seconds / 3600);
  const m = Math.floor((seconds % 3600) / 60);
  const s = seconds % 60;
  return `${h}:${String(m).padStart(2, "0")}:${String(s).padStart(2, "0")}`;
}

const SOURCE_LABEL: Record<string, string> = {
  epub: "measured by the Aurora reader",
  manual: "typed in by a reader",
  audnexus: "from Audible",
};

/**
 * The book's chapter lists: the shared map that lines up listeners and readers.
 * Anyone reading the book can fill them in; titles can give things away, so the list
 * itself stays folded.
 */
export function ChaptersPanel({
  bookId,
  searchHint,
  lists,
  textSource,
  audioSource,
  audibleAsin,
  totalPages,
}: {
  bookId: string;
  searchHint: string;
  lists: ChapterLists;
  textSource: string | null;
  audioSource: string | null;
  audibleAsin: string | null;
  totalPages: number | null;
}) {
  const [query, setQuery] = useState(searchHint);
  const [results, setResults] = useState<AudibleCandidate[] | null>(null);
  const [message, setMessage] = useState<ChapterFormState>({});
  const [busy, startTransition] = useTransition();

  function search() {
    setMessage({});
    startTransition(async () => {
      const found = await searchAudibleAction(query);
      if ("error" in found) setMessage({ error: found.error });
      else {
        setResults(found);
        if (found.length === 0) setMessage({ error: "No matches. Try the title alone, or paste the Audible link." });
      }
    });
  }

  function pick(asin: string) {
    startTransition(async () => {
      const result = await fetchAudibleChaptersAction(bookId, asin);
      setMessage(result);
      if (result.ok) setResults(null);
    });
  }

  const audioCount = lists.audio.length;
  const textCount = lists.text.length;

  return (
    <div className="flex flex-col gap-4 text-sm">
      <p className="text-ink-muted">
        Chapters line up everyone&apos;s progress, whatever they&apos;re reading on: a listener on &ldquo;Chapter 12, 14:03&rdquo; lands on the same
        spot as a reader on page 210.
      </p>
      <ul className="flex flex-col gap-1 text-ink-muted">
        <li>
          <span className="font-medium text-ink">Book:</span>{" "}
          {textCount ? `${textCount} ${textCount === 1 ? "chapter" : "chapters"}, ${SOURCE_LABEL[textSource ?? "manual"]}` : "no chapter list yet. Open the book in the Aurora iPhone reader to add one."}
        </li>
        <li>
          <span className="font-medium text-ink">Audiobook:</span>{" "}
          {audioCount
            ? `${audioCount} ${audioCount === 1 ? "chapter" : "chapters"}, ${formatDuration(lists.audioSeconds ?? 0)}, ${SOURCE_LABEL[audioSource ?? "manual"]}${audibleAsin ? ` (${audibleAsin})` : ""}`
            : "no chapter times yet."}
        </li>
      </ul>

      <details>
        <summary className="cursor-pointer text-ink-muted hover:text-ink">{audioCount ? "Use a different audiobook edition" : "Find audiobook chapter times"}</summary>
        <div className="mt-3 flex flex-col gap-3">
          <div className="flex gap-2">
            <Input value={query} onChange={(e) => setQuery(e.target.value)} aria-label="Search Audible or paste a link" onKeyDown={(e) => e.key === "Enter" && (e.preventDefault(), search())} />
            <Button type="button" variant="secondary" onClick={search} disabled={busy}>
              {busy ? "Looking…" : "Search"}
            </Button>
          </div>
          <p className="text-xs text-ink-faint">Search Audible, or paste the book&apos;s Audible link. No Amazon sign-in needed; only chapter names and times are saved.</p>
          {results && results.length > 0 && (
            <ul className="flex flex-col divide-y divide-line rounded-xl border border-line">
              {results.map((r) => (
                <li key={r.asin} className="flex items-center justify-between gap-3 px-3 py-2">
                  <div className="min-w-0">
                    <p className="truncate font-medium">{r.title}</p>
                    <p className="truncate text-xs text-ink-faint">
                      {[r.authors.join(", "), r.narrators.length ? `read by ${r.narrators.join(", ")}` : null, r.runtimeSeconds ? formatDuration(r.runtimeSeconds) : null]
                        .filter(Boolean)
                        .join(" · ")}
                    </p>
                  </div>
                  <Button type="button" size="sm" onClick={() => pick(r.asin)} disabled={busy}>
                    Use this
                  </Button>
                </li>
              ))}
            </ul>
          )}
        </div>
      </details>

      {message.error && <Alert tone="danger">{message.error}</Alert>}
      {message.ok && <Alert tone="success">{message.ok}</Alert>}

      <details>
        <summary className="cursor-pointer text-ink-muted hover:text-ink">See or edit the chapter lists (may contain spoilers)</summary>
        <div className="mt-3 flex flex-col gap-6">
          <ListEditor
            bookId={bookId}
            kind="text"
            label="Book chapters"
            hint="One per line. Add where it starts if you know it: Chapter 3 | p. 40, or Chapter 3 | 12%. Chapters without one are spread evenly."
            initial={lists.text.map((c) => `${c.title} | ${Math.round(c.startPercent * 100) / 100}%`).join("\n")}
            totalPages={totalPages}
          />
          <ListEditor
            bookId={bookId}
            kind="audio"
            label="Audiobook chapters"
            hint="One per line with its start time: Chapter 3 | 1:02:03."
            initial={lists.audio.map((c) => `${c.title} | ${clock(c.startSeconds)}`).join("\n")}
            audioSeconds={lists.audioSeconds}
          />
        </div>
      </details>
    </div>
  );
}

function ListEditor({
  bookId,
  kind,
  label,
  hint,
  initial,
  totalPages,
  audioSeconds,
}: {
  bookId: string;
  kind: "text" | "audio";
  label: string;
  hint: string;
  initial: string;
  totalPages?: number | null;
  audioSeconds?: number | null;
}) {
  const [state, action, pending] = useActionState<ChapterFormState, FormData>(saveChapterListAction, {});
  return (
    <form action={action} className="flex flex-col gap-2">
      <input type="hidden" name="bookId" value={bookId} />
      <input type="hidden" name="kind" value={kind} />
      <label className="font-medium" htmlFor={`chapters-${kind}`}>
        {label}
      </label>
      <Textarea id={`chapters-${kind}`} name="lines" defaultValue={initial} className="min-h-40 font-mono text-xs" spellCheck={false} />
      <p className="text-xs text-ink-faint">{hint}</p>
      <div className="flex flex-wrap items-center gap-2 text-ink-muted">
        {kind === "text" ? (
          <>
            <Input name="totalPages" inputMode="numeric" defaultValue={totalPages ?? ""} className="h-8 w-24" aria-label="Pages in your copy" />
            <span>pages in your copy (for p. numbers)</span>
          </>
        ) : (
          <>
            <Input name="audioLength" defaultValue={audioSeconds ? toClock(audioSeconds) : ""} placeholder="16:10" className="h-8 w-24" aria-label="Audiobook length" />
            <span>audiobook length (h:mm)</span>
          </>
        )}
        <Button type="submit" size="sm" variant="secondary" disabled={pending} className="ml-auto">
          {pending ? "Saving…" : "Save"}
        </Button>
      </div>
      {state.error && <Alert tone="danger">{state.error}</Alert>}
      {state.ok && !pending && <Alert tone="success">{state.ok}</Alert>}
    </form>
  );
}
