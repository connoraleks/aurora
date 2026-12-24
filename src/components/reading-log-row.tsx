import type { ReactElement } from "react";
import { deleteProgressEventAction } from "@/app/(app)/books/actions";
import { AskFirstButton } from "@/components/ui/ask-first";
import { buttonClasses } from "@/components/ui/button";
import { cn } from "@/lib/cn";
import { pagesDelta } from "@/domain/book-page";
import { formatDuration, percentText } from "@/domain/progress";
import { minutesText } from "@/domain/reading-timer";
import type { ProgressEventRow } from "@/lib/data";

/** What a log entry's row needs of the entry. */
export type LogEntry = Pick<ProgressEventRow, "id" | "format" | "percent" | "page" | "position_seconds" | "chapter_label" | "note" | "created_at" | "minutes">;

/** Where an entry left the reader: "Page 161", "3h 12m in" or "42%". */
export function describeEvent(e: Pick<LogEntry, "page" | "position_seconds" | "percent">) {
  if (e.page != null) return `Page ${e.page}`;
  if (e.position_seconds != null) return `${formatDuration(e.position_seconds)} in`;
  return percentText(e.percent);
}

/**
 * One entry of a reading log, with Delete: on a book's page (`when` is its date) and under a
 * day of the reading history (`when` is its time of day). `previousPage` is the page of the
 * entry before it in the same book.
 */
export function ReadingLogEntry({ event, previousPage, bookId, when }: { event: LogEntry; previousPage: number | null; bookId: string; when: string }) {
  const detail = [
    pagesDelta(event.page, previousPage),
    event.page != null || event.position_seconds != null ? percentText(event.percent) : null,
    event.chapter_label,
    event.minutes ? minutesText(event.minutes) : null,
  ].filter(Boolean);
  return (
    <li className="flex flex-wrap items-start justify-between gap-3 py-2.5">
      {/* The words take the room that's left and wrap inside it, so the time and Delete hold the row's end on a phone too. */}
      <div className="min-w-0 flex-1 basis-40">
        <span className="text-sm">
          {/* "Page 161" never splits; the details after it wrap between items, not inside one, and a
              line that wraps ends on its dot instead of starting the next with it. */}
          <span className="whitespace-nowrap">
            <span className="font-semibold text-ink">{describeEvent(event)}</span>
            {detail.length > 0 && <span className="text-xs text-ink-faint"> ·</span>}
          </span>
          {detail.map((d, i) => (
            <span key={d} className="text-xs text-ink-faint">
              {" "}
              <span className="whitespace-nowrap">
                {d}
                {i < detail.length - 1 && " ·"}
              </span>
            </span>
          ))}
        </span>
      </div>
      {/* Delete asks first (the entry's pages, time and note go for good); the question takes the line below. */}
      <span className="ml-auto flex shrink-0 flex-wrap items-center gap-1 text-xs text-ink-faint has-[[role=alertdialog]]:basis-full">
        <time dateTime={event.created_at}>{when}</time>
        <AskFirstButton
          label="Delete"
          edge="end"
          ariaLabel="Delete this entry"
          question="Delete this entry?"
          detail="It comes off your reading log, with its note."
          confirmLabel="Delete"
          danger
          action={deleteProgressEventAction}
          fields={{ eventId: String(event.id), bookId }}
        />
      </span>
      {/* The note has the row's whole width, under the words and the time. */}
      {event.note && <p className="-mt-2 basis-full text-sm text-ink-muted">{event.note}</p>}
    </li>
  );
}

/** A log's entries, newest first: the latest three, and the rest behind "Show all". */
export function ReadingLogList({ rows }: { rows: ReactElement[] }) {
  const SHOWN = 3;
  return (
    <>
      <ol className="-my-1 flex flex-col divide-y divide-line">{rows.slice(0, SHOWN)}</ol>
      {rows.length > SHOWN && (
        <details className="group">
          <summary className={cn(buttonClasses({ variant: "ghost", size: "sm" }), "-ml-3.5 cursor-pointer list-none text-accent group-open:hidden")}>
            Show all {rows.length}
          </summary>
          <ol className="flex flex-col divide-y divide-line border-t border-line">{rows.slice(SHOWN)}</ol>
        </details>
      )}
    </>
  );
}
