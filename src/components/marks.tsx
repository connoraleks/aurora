"use client";

import { useActionState, useState } from "react";
import { removeMarkAction, saveMarkNoteAction, type MarkNoteState } from "@/app/(app)/books/mark-actions";
import { Alert } from "@/components/ui/alert";
import { Button } from "@/components/ui/button";
import { Textarea } from "@/components/ui/field";
import { MoreMenu, MoreMenuDivider, MoreMenuItem } from "@/components/ui/more-menu";
import { openOwnMenu } from "@/components/ui/right-click-menu";
import { MARK_NOTE_MAX, markColor, markShareText, type BookMark, type MarkColor } from "@/domain/marks";
import { formatCount } from "@/domain/words";
import { cn } from "@/lib/cn";

/** The bar beside a highlight, in the color it has in the reader. */
const BAR: Record<MarkColor, string> = {
  theme: "border-accent",
  yellow: "border-mark-yellow",
  green: "border-mark-green",
  blue: "border-mark-blue",
  pink: "border-mark-pink",
  purple: "border-mark-purple",
};

function NoteForm({ mark, bookId, onDone }: { mark: BookMark; bookId: string; onDone: () => void }) {
  const [note, setNote] = useState(mark.note ?? "");
  const [state, action, pending] = useActionState<MarkNoteState, FormData>(async (prev, data) => {
    const result = await saveMarkNoteAction(prev, data);
    if (result.saved) onDone();
    return result;
  }, {});
  const length = Array.from(note.trim()).length;
  const over = length > MARK_NOTE_MAX;
  return (
    <form action={action} className="ml-3.5 flex flex-col gap-2">
      <input type="hidden" name="markId" value={mark.id} />
      <input type="hidden" name="bookId" value={bookId} />
      <Textarea
        name="note"
        value={note}
        onChange={(e) => setNote(e.target.value)}
        placeholder="What made you mark this?"
        aria-label="Your note on this highlight"
        aria-invalid={over || undefined}
        autoFocus
        className="min-h-20"
      />
      {over && (
        <p className="self-end text-xs text-danger tabular-nums">
          {formatCount(length)} / {formatCount(MARK_NOTE_MAX)}
        </p>
      )}
      {state.error && <Alert tone="danger">{state.error}</Alert>}
      <div className="flex gap-2">
        <Button type="submit" size="sm" disabled={pending || over}>
          {pending ? "Saving…" : "Save note"}
        </Button>
        <Button size="sm" variant="ghost" onClick={onDone}>
          Cancel
        </Button>
      </div>
    </form>
  );
}

function CopyButton({ text }: { text: string }) {
  const [copied, setCopied] = useState(false);
  async function copy() {
    await navigator.clipboard?.writeText(text);
    setCopied(true);
    setTimeout(() => setCopied(false), 2000);
  }
  return (
    <Button size="sm" variant="ghost" onClick={copy}>
      <span aria-live="polite">{copied ? "Copied" : "Copy"}</span>
    </Button>
  );
}

/**
 * One of your highlights from the iPhone reader: the passage beside a bar in its color, your
 * note, and its chapter. Copy stays a button; the note editor and Remove wait in the
 * three-dot menu, as on a quote.
 */
export function MarkItem({ mark, book }: { mark: BookMark; book: { id: string; title: string; authors: string[] } }) {
  const [editing, setEditing] = useState(false);
  const [removing, setRemoving] = useState(false);
  return (
    <li data-own-menu onContextMenu={openOwnMenu}>
      <figure className="flex flex-col gap-2">
        <blockquote className={cn("border-l-2 pl-3 font-display text-[17px] leading-relaxed whitespace-pre-line text-ink", BAR[markColor(mark.color)])}>
          {mark.excerpt}
        </blockquote>
        {mark.note && !editing && <p className="pl-3.5 text-sm whitespace-pre-line text-ink-muted">{mark.note}</p>}
        {mark.chapter_title && <figcaption className="pl-3.5 text-xs text-ink-faint">{mark.chapter_title}</figcaption>}
        {editing ? (
          <NoteForm mark={mark} bookId={book.id} onDone={() => setEditing(false)} />
        ) : (
          <div className="flex items-center gap-1 pl-1">
            <CopyButton text={markShareText(mark, book.title, book.authors)} />
            <MoreMenu label="More for this highlight" align="left">
              <MoreMenuItem onSelect={() => setEditing(true)}>{mark.note ? "Edit note" : "Add a note"}</MoreMenuItem>
              <MoreMenuDivider />
              <MoreMenuItem danger onSelect={() => setRemoving(true)}>
                Remove
              </MoreMenuItem>
            </MoreMenu>
          </div>
        )}
        {removing && (
          <form action={removeMarkAction} className="flex flex-wrap items-center gap-1 pl-1">
            <input type="hidden" name="markId" value={mark.id} />
            <input type="hidden" name="bookId" value={book.id} />
            <span className="px-1 text-sm text-ink-muted">Remove this highlight? It goes from the reader too.</span>
            <Button type="submit" size="sm" variant="danger">
              Remove
            </Button>
            <Button size="sm" variant="ghost" onClick={() => setRemoving(false)}>
              Keep
            </Button>
          </form>
        )}
      </figure>
    </li>
  );
}
