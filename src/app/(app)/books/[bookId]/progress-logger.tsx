"use client";

import { useRef, useState } from "react";
import { Alert } from "@/components/ui/alert";
import { Button } from "@/components/ui/button";
import { Input, Textarea } from "@/components/ui/field";
import type { Chapter } from "@/domain/chapters";
import { readPlayerText } from "@/domain/player-screenshot";
import { formatDuration, toClock, type ProgressMode, type ReadingFormat, wholePercent } from "@/domain/progress";
import { TIMER_WORDS, timerClock, timerLogFill } from "@/domain/reading-timer";
import { FORMATS, LABELS, preferredProgressMode, type UserSettings } from "@/domain/settings";
import { cn } from "@/lib/cn";
import type { ShelfEntry } from "@/lib/data";
import { logProgressAction, undoShelfMoveAction, type LogState } from "../actions";
import { useKeptForm } from "@/components/use-kept-form";
import { showNote } from "@/components/ui/note";
import { save } from "@/components/ui/save-form";
import { movedNotice } from "@/domain/shelve";
import { ChapterFinder } from "./chapter-finder";

const FORMAT_CHOICES = FORMATS.map((value) => ({ value, label: LABELS.format[value] }));

type LogMode = ProgressMode | "chapter";

const MODES_FOR: Record<ReadingFormat, { value: LogMode; label: string }[]> = {
  physical: [
    { value: "page", label: "Page" },
    { value: "percent", label: "Percent" },
  ],
  ebook: [
    { value: "percent", label: "Percent" },
    { value: "page", label: "Page" },
  ],
  audiobook: [
    { value: "left", label: "Time left" },
    { value: "time", label: "Time listened" },
    { value: "percent", label: "Percent" },
  ],
};
/** Before the reader has said how they read it: what fits any format. */
const MODES_FOR_ANY = MODES_FOR.ebook;

function Segmented<T extends string>({
  label,
  value,
  options,
  onChange,
}: {
  label: string;
  /** Null: nothing picked yet. */
  value: T | null;
  options: { value: T; label: string }[];
  onChange: (value: T) => void;
}) {
  return (
    <div role="radiogroup" aria-label={label} className="inline-flex rounded-md border border-line bg-surface-sunken p-0.5">
      {options.map((o) => (
        <button
          key={o.value}
          type="button"
          role="radio"
          aria-checked={value === o.value}
          onClick={() => onChange(o.value)}
          className={cn(
            "rounded px-3 py-1.5 text-sm font-medium transition-colors",
            value === o.value ? "bg-surface text-ink shadow-sm" : "text-ink-muted hover:text-ink",
          )}
        >
          {o.label}
        </button>
      ))}
    </div>
  );
}

interface Prefill {
  position: string;
  total: string;
  chapterIndex: number | null;
  chapterTimeKind: "in" | "left";
  summary: string;
}

export function ProgressLogger({
  shelf,
  bookPageCount,
  progressUnit = "page",
  chapters = [],
  bookAudioSeconds = null,
  lastPage = null,
  searchHint = "",
  timing = false,
  timedMinutes = null,
}: {
  /** The reading timer is timing this book: saving the log ends it. */
  timing?: boolean;
  /** The timer's time when the page loaded, in minutes (null under half a minute). */
  timedMinutes?: number | null;
  shelf: ShelfEntry;
  bookPageCount: number | null;
  /** The reader's "log progress in" setting. */
  progressUnit?: UserSettings["progress_unit"];
  /** The book's merged chapter list, for logging by chapter. */
  chapters?: Chapter[];
  /** Runtime of the audiobook edition the chapter times belong to. */
  bookAudioSeconds?: number | null;
  /** The page of the reader's latest log, to count on from. */
  lastPage?: number | null;
  /** Title and author, to look the book up on Audible when it has no chapters. */
  searchHint?: string;
}) {
  const [format, setFormat] = useState<ReadingFormat | null>(shelf.format);
  const [mode, setMode] = useState<LogMode>(preferredProgressMode(shelf.format, progressUnit));
  // The speed the screenshot showed, for your pages an hour. Only saved with the log it filled in.
  const [shownSpeed, setShownSpeed] = useState<number | null>(null);
  const { state, pending, form } = useKeptForm<LogState>(logProgressAction, {}, (result, _data, el) => {
    // Saved: the note and the rest are in the log now, and the form starts over.
    el?.reset();
    setShownSpeed(null);
    const { undo } = result;
    if (undo) showNote({ text: movedNotice("finished"), act: { label: "Undo", run: () => save(() => undoShelfMoveAction(undo)) } });
  });
  const [prefill, setPrefill] = useState<Prefill | null>(null);
  const [prefillKey, setPrefillKey] = useState(0);
  const [reading, setReading] = useState<"idle" | "busy" | string>("idle");
  const fileRef = useRef<HTMLInputElement>(null);
  const [pageText, setPageText] = useState("");
  const [chapterIndex, setChapterIndex] = useState<number>(prefill?.chapterIndex ?? 0);
  const [chapterTimeKind, setChapterTimeKind] = useState<"in" | "left">("in");

  function pickFormat(next: ReadingFormat) {
    setFormat(next);
    setMode(preferredProgressMode(next, progressUnit));
    setPrefill(null);
  }

  const timed = timerLogFill(timedMinutes);
  const totalPages = shelf.total_pages ?? bookPageCount;
  // Where page logging counts on from: the last logged page, else worked out from the percent.
  const fromPage = lastPage ?? (totalPages && shelf.progress_percent > 0 ? Math.round((shelf.progress_percent / 100) * totalPages) : null);

  function addPages(step: number) {
    const typed = Number.parseInt(pageText, 10);
    const next = (Number.isFinite(typed) ? typed : (fromPage ?? 0)) + step;
    setPageText(String(totalPages ? Math.min(totalPages, next) : next));
  }
  const totalSeconds = shelf.total_seconds ?? bookAudioSeconds;
  // Always offered, like on the iPhone: a book with no chapter list yet finds one from Audible
  // right in this tab, so nobody has to know about the Chapters card.
  const modes = [...(format ? MODES_FOR[format] : MODES_FOR_ANY), { value: "chapter" as const, label: "Chapter" }];
  const chapter = chapters[chapterIndex];
  const chapterHasAudio = chapter?.audioStart != null;

  async function readScreenshot(file: File) {
    setReading("busy");
    try {
      const { recognizeScreenshot } = await import("@/lib/ocr");
      const text = await recognizeScreenshot(file);
      const r = readPlayerText(text, chapters);
      setShownSpeed(r.speed);
      const parts = [
        r.chapterTitle,
        r.chapterElapsed != null ? `${timerClock(Math.round(r.chapterElapsed))} in` : null,
        r.bookLeft != null ? `${formatDuration(r.bookLeft)} left${r.speed && r.speed !== 1 ? ` at ${r.speed}×` : ""}` : null,
      ].filter(Boolean);
      const summary = `Read ${parts.join(" · ")}.`;
      const leftAt1x = r.bookLeft != null ? Math.round(r.bookLeft * (r.speed ?? 1)) : null;
      if (leftAt1x != null && totalSeconds) {
        // The whole book's time left is exact when its length is known. Audible scales it by speed.
        setMode("left");
        setPrefill({ position: toClock(leftAt1x), total: toClock(totalSeconds), chapterIndex: r.chapterIndex, chapterTimeKind: "in", summary });
      } else if (r.chapterIndex != null) {
        // No length yet: the chapter, and how far into it, place it just as well.
        const kind = r.chapterElapsed == null && r.chapterLeft != null ? "left" : "in";
        setMode("chapter");
        setChapterIndex(r.chapterIndex);
        setChapterTimeKind(kind);
        setPrefill({
          position: r.chapterElapsed != null ? timerClock(Math.round(r.chapterElapsed)) : r.chapterLeft != null ? timerClock(Math.round(r.chapterLeft)) : "",
          total: r.chapterElapsed != null && r.chapterLeft != null ? timerClock(Math.round(r.chapterElapsed + r.chapterLeft)) : "",
          chapterIndex: r.chapterIndex,
          chapterTimeKind: kind,
          summary,
        });
      } else if (leftAt1x != null) {
        setMode("left");
        setPrefill({
          position: toClock(leftAt1x),
          total: "",
          chapterIndex: null,
          chapterTimeKind: "in",
          summary: `${summary} Add the audiobook's length to finish (it's on the book's page in Audible).`,
        });
      } else {
        setReading(
          r.chapterTitle
            ? `Found "${r.chapterTitle}" but no time left for the whole book. In Audible's player settings, show the time left for the whole title, or add this book's chapter list.`
            : "Couldn't find the chapter or time left in that picture. Screenshot the full player screen.",
        );
        return;
      }
      setPrefillKey((k) => k + 1);
      setReading("idle");
    } catch {
      setReading("Couldn't read that picture. Try another screenshot, or type the time.");
    }
  }

  return (
    <form {...form} className="flex flex-col gap-4">
      <input type="hidden" name="shelfId" value={shelf.id} />
      <input type="hidden" name="bookId" value={shelf.book_id} />
      <input type="hidden" name="format" value={format ?? ""} />
      <input type="hidden" name="mode" value={mode} />
      {format === "audiobook" && shownSpeed != null && <input type="hidden" name="speed" value={shownSpeed} />}
      {mode === "chapter" && (
        <>
          <input type="hidden" name="chapterIndex" value={chapterIndex} />
          <input type="hidden" name="chapterTimeKind" value={chapterTimeKind} />
        </>
      )}

      <div className="flex flex-wrap items-center gap-3">
        <Segmented label="Format" value={format} options={FORMAT_CHOICES} onChange={pickFormat} />
        <Segmented
          label="Log by"
          value={mode}
          options={modes}
          onChange={(m) => {
            setMode(m);
            setPrefill(null);
          }}
        />
      </div>

      {format === "audiobook" && (
        <div className="flex flex-col gap-1">
          <div className="flex flex-wrap items-center gap-2">
            <input
              ref={fileRef}
              type="file"
              accept="image/*"
              className="sr-only"
              aria-label="Audiobook player screenshot"
              onChange={(e) => {
                const f = e.target.files?.[0];
                if (f) void readScreenshot(f);
                e.target.value = "";
              }}
            />
            <Button type="button" size="sm" variant="secondary" disabled={reading === "busy"} onClick={() => fileRef.current?.click()}>
              {reading === "busy" ? "Reading screenshot…" : "Fill in from a screenshot"}
            </Button>
            <span className="text-xs text-ink-faint">A screenshot of the Audible player. It&apos;s read on this device, not uploaded.</span>
          </div>
          {prefill && <p className="text-sm text-ink-muted">{prefill.summary} Check it, then save.</p>}
          {reading !== "idle" && reading !== "busy" && <p className="text-sm text-warning">{reading}</p>}
        </div>
      )}

      {mode === "page" && (
        <div className="flex flex-col gap-2">
          <div className="flex flex-wrap items-center gap-2 text-sm text-ink-muted">
            <label htmlFor="position">Page</label>
            <Input
              id="position"
              name="position"
              inputMode="numeric"
              required
              className="w-24!"
              value={pageText}
              onChange={(e) => setPageText(e.target.value)}
              placeholder={fromPage ? String(fromPage) : undefined}
            />
            <label htmlFor="total">of</label>
            <Input id="total" name="total" inputMode="numeric" required className="w-24!" defaultValue={totalPages ?? ""} />
            <span>pages in your copy</span>
          </div>
          <div className="flex flex-wrap items-center gap-2 text-sm text-ink-muted">
            {fromPage != null && <span>You were on page {fromPage}.</span>}
            {[10, 25, 50].map((step) => (
              <Button key={step} type="button" size="sm" variant="secondary" onClick={() => addPages(step)} aria-label={`Add ${step} pages`}>
                +{step}
              </Button>
            ))}
          </div>
        </div>
      )}
      {mode === "percent" && (
        <div className="flex items-center gap-2 text-sm text-ink-muted">
          <label htmlFor="position" className="sr-only">
            Percent read
          </label>
          <Input
            id="position"
            name="position"
            inputMode="decimal"
            required
            className="w-24!"
            defaultValue={wholePercent(shelf.progress_percent) || ""}
            key={`pct-${format}`}
          />
          <span>%</span>
        </div>
      )}
      {mode === "time" && (
        <div className="flex flex-wrap items-center gap-2 text-sm text-ink-muted">
          <label htmlFor="position">At</label>
          <Input id="position" name="position" required placeholder="4:30" className="w-28!" />
          <label htmlFor="total">of</label>
          <Input
            id="total"
            name="total"
            required
            placeholder="10:05"
            className="w-28!"
            defaultValue={totalSeconds ? toClock(totalSeconds) : ""}
          />
          <span>h:mm, or 4h 30m</span>
        </div>
      )}

      {mode === "left" && (
        <div className="flex flex-col gap-2">
          <div className="flex flex-wrap items-center gap-2 text-sm text-ink-muted">
            <Input
              id="position"
              name="position"
              required
              placeholder="6:12"
              className="w-28!"
              aria-label="Time left"
              key={`left-${prefillKey}`}
              defaultValue={prefill?.position ?? ""}
            />
            <label htmlFor="position">left of</label>
            <Input
              id="total"
              name="total"
              required
              placeholder="10:05"
              className="w-28!"
              aria-label="Audiobook length"
              key={`total-${prefillKey}`}
              defaultValue={prefill?.total || (totalSeconds ? toClock(totalSeconds) : "")}
            />
            <span>h:mm, or 6h 12m</span>
          </div>
          <p className="text-xs text-ink-muted">
            Only seeing the chapter in Audible? In the player, tap ⋯ then Player settings and set the progress bar to the
            whole title to see the book&apos;s time left. Use the time left at normal (1×) speed.
          </p>
        </div>
      )}

      {mode === "chapter" && chapters.length === 0 && <ChapterFinder bookId={shelf.book_id} searchHint={searchHint} />}
      {mode === "chapter" && chapters.length > 0 && (
        <div className="flex flex-col gap-2 text-sm text-ink-muted">
          <div className="flex flex-wrap items-center gap-2">
            <label htmlFor="chapter">In</label>
            <select
              id="chapter"
              value={chapterIndex}
              onChange={(e) => setChapterIndex(Number(e.target.value))}
              className="h-10 max-w-72 rounded-xl border border-line bg-surface-sunken px-3 text-[15px] text-ink"
            >
              {chapters.map((c) => (
                <option key={c.index} value={c.index}>
                  {c.title}
                </option>
              ))}
            </select>
          </div>
          {format === "audiobook" ? (
            <div className="flex flex-wrap items-center gap-2">
              <Input
                id="position"
                name="position"
                placeholder="14:03"
                className="w-24!"
                aria-label="Time in the chapter"
                key={`ch-${prefillKey}`}
                defaultValue={prefill?.position ?? ""}
              />
              <Segmented
                label="Time is"
                value={chapterTimeKind}
                options={[
                  { value: "in", label: "in" },
                  { value: "left", label: "left" },
                ]}
                onChange={setChapterTimeKind}
              />
              {!chapterHasAudio && (
                <>
                  <span>of a</span>
                  <Input
                    name="total"
                    placeholder="42:10"
                    className="w-24!"
                    aria-label="Chapter length"
                    key={`chlen-${prefillKey}`}
                    defaultValue={prefill?.total ?? ""}
                  />
                  <span>chapter</span>
                </>
              )}
            </div>
          ) : (
            <input type="hidden" name="position" value="" />
          )}
          <p className="text-xs text-ink-faint">
            {format === "audiobook"
              ? chapterHasAudio
                ? "The chapter time from your player, m:ss. Leave it empty for the start of the chapter."
                : "This book has no audiobook chapter times yet, so add the chapter's length, or find them under Chapters."
              : "Logs the start of the chapter."}
          </p>
        </div>
      )}

      {timing ? (
        <div className="flex flex-col gap-1">
          <input type="hidden" name="stopTimer" value="1" />
          <div className="flex flex-wrap items-center gap-2 text-sm text-ink-muted">
            <label htmlFor="minutes">{TIMER_WORDS.timeRead}</label>
            <Input id="minutes" name="minutes" inputMode="numeric" className="w-24!" defaultValue={timed.minutes ?? ""} placeholder="25" aria-describedby="minutes-note" />
            <span>{timed.minutes == null ? "minutes" : "minutes, from your timer"}</span>
          </div>
          <p id="minutes-note" className={cn("text-xs", timed.minutes == null && timedMinutes != null ? "text-warning" : "text-ink-faint")}>
            {timed.note}
          </p>
        </div>
      ) : (
        <details>
          <summary className="cursor-pointer text-sm text-ink-muted">Add time read</summary>
          <div className="mt-2 flex flex-wrap items-center gap-2 text-sm text-ink-muted">
            <label htmlFor="minutes" className="sr-only">
              {TIMER_WORDS.timeRead}
            </label>
            <Input id="minutes" name="minutes" inputMode="numeric" className="w-24!" placeholder="25" />
            <span>minutes. Counts toward a minutes goal and your hours.</span>
          </div>
        </details>
      )}

      <details>
        <summary className="cursor-pointer text-sm text-ink-muted">Add a note</summary>
        <Textarea name="note" maxLength={1000} className="mt-2" placeholder="A thought for your reading log. Friends and clubmates can see it." />
      </details>

      {state.error && <Alert tone="danger">{state.error}</Alert>}
      {state.ok && !pending && <Alert tone="success">{state.ok}</Alert>}

      <div className="flex flex-wrap items-center gap-2">
        <Button type="submit" name="intent" value="log" disabled={pending}>
          {pending ? "Saving…" : "Save"}
        </Button>
      </div>
    </form>
  );
}
