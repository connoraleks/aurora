"use client";

import Link from "next/link";
import { useActionState, useState, useTransition } from "react";
import { deleteGuestbookNoteAction, signGuestbookAction, type GuestbookState } from "@/app/(app)/people/[username]/guestbook-actions";
import { ReportForm } from "@/components/report-button";
import { MoreMenu, MoreMenuItem } from "@/components/ui/more-menu";
import { openOwnMenu } from "@/components/ui/right-click-menu";
import { Alert } from "@/components/ui/alert";
import { AskFirst } from "@/components/ui/ask-first";
import { Avatar } from "@/components/ui/avatar";
import { BookplateMark } from "@/components/bookplate";
import { ReaderPicture } from "@/components/reader-picture";
import { Button } from "@/components/ui/button";
import { Textarea } from "@/components/ui/field";
import type { Bookplate } from "@/domain/bookplate";
import { bookplateIsPicture } from "@/domain/profile-picture";
import { displayText } from "@/domain/moderation";
import { GUESTBOOK_MAX } from "@/domain/profile-space";
import { noteTime } from "@/domain/note-time";
import { cn } from "@/lib/cn";

export interface GuestbookNoteView {
  id: string;
  body: string;
  created_at: string;
  author: { id: string; username: string; display_name: string; avatar_url: string | null; bookplate?: Bookplate | null } | null;
}

/** Friends write a short note on someone's page. */
export function SignGuestbook({ profileId, firstName }: { profileId: string; firstName: string }) {
  const [state, action, pending] = useActionState<GuestbookState, FormData>(signGuestbookAction, {});
  const [body, setBody] = useState("");
  // A note went up: clear the box (adjusting state while rendering, not in an effect).
  const [seen, setSeen] = useState(state.posted);
  if (state.posted !== seen) {
    setSeen(state.posted);
    setBody("");
  }
  return (
    <form action={action} className="glass flex flex-col gap-3 rounded-2xl p-card">
      <input type="hidden" name="profileId" value={profileId} />
      <label htmlFor="guestbook-body" className="text-sm font-medium text-ink">
        Sign {firstName}&apos;s guestbook
      </label>
      <Textarea
        id="guestbook-body"
        name="body"
        rows={2}
        maxLength={GUESTBOOK_MAX}
        value={body}
        onChange={(e) => setBody(e.target.value)}
        placeholder="You HAVE to read Piranesi next…"
      />
      {state.error && <Alert tone="danger">{state.error}</Alert>}
      <div className="flex items-center justify-between gap-3">
        <span className="text-xs text-ink-faint tabular-nums">
          {body.length}/{GUESTBOOK_MAX}
        </span>
        <Button type="submit" size="sm" disabled={pending || !body.trim()}>
          {pending ? "Posting…" : "Post note"}
        </Button>
      </div>
    </form>
  );
}

/** One note, with Remove for its author and the page's owner, and Report for everyone else. */
export function GuestbookNoteItem({
  note,
  viewerId,
  ownerId,
  filterProfanity,
}: {
  note: GuestbookNoteView;
  viewerId: string;
  ownerId: string;
  filterProfanity: boolean;
}) {
  const [pending, start] = useTransition();
  const [error, setError] = useState<string | null>(null);
  const [gone, setGone] = useState(false);
  const [reporting, setReporting] = useState(false);
  const [removing, setRemoving] = useState(false);
  if (gone) return null;
  const mine = note.author?.id === viewerId;
  const canRemove = mine || ownerId === viewerId;
  const name = note.author?.display_name ?? "Someone";
  const plate = note.author?.bookplate ?? null;
  return (
    <li data-own-menu onContextMenu={openOwnMenu} className="glass flex gap-3 rounded-2xl p-card">
      {note.author ? (
        <Link href={`/people/${note.author.username}`} className="shrink-0">
          <ReaderPicture name={name} src={note.author.avatar_url} plate={plate} />
        </Link>
      ) : (
        <Avatar name={name} />
      )}
      <div className="flex min-w-0 flex-1 flex-col gap-1">
        <div className="flex flex-wrap items-baseline gap-x-2">
          {note.author ? (
            <Link href={`/people/${note.author.username}`} className="font-medium text-ink hover:underline">
              {name}
            </Link>
          ) : (
            <span className="font-medium text-ink">{name}</span>
          )}
          {plate && !bookplateIsPicture(note.author?.avatar_url) && <BookplateMark plate={plate} size={22} owner={name} className="self-center" />}
          <time dateTime={note.created_at} className="text-xs text-ink-faint">
            {noteTime(note.created_at)}
          </time>
          {/* Its author can remove it and a visitor report it. Whose page it is can do both, behind three dots. */}
          {!mine && canRemove ? (
            <MoreMenu label={`More for ${name}'s note`} className="-my-1 ml-auto self-center">
              <MoreMenuItem danger disabled={pending} onSelect={() => setRemoving(true)}>
                Remove
              </MoreMenuItem>
              <MoreMenuItem danger onSelect={() => setReporting(true)}>
                Report
              </MoreMenuItem>
            </MoreMenu>
          ) : (
            <Button
              size="sm"
              variant="ghost"
              edge="end"
              disabled={pending}
              aria-label={mine ? "Remove your note" : `Report ${name}'s note`}
              onClick={() => (mine ? setRemoving(true) : setReporting(true))}
              className="-my-1 ml-auto self-center"
            >
              {mine ? "Remove" : "Report"}
            </Button>
          )}
        </div>
        <p className={cn("whitespace-pre-line break-words text-ink", pending && "opacity-60")}>{displayText(note.body, filterProfanity)}</p>
        {error && <p className="text-sm text-danger">{error}</p>}
        {removing && (
          <AskFirst
            question="Remove this note?"
            detail="It's deleted for good."
            confirmLabel="Remove"
            danger
            action={() =>
              start(async () => {
                const r = await deleteGuestbookNoteAction(note.id);
                if (r.error) setError(r.error);
                else setGone(true);
              })
            }
            fields={{}}
            onCancel={() => setRemoving(false)}
          />
        )}
        {reporting && <ReportForm subjectType="guestbook" subjectId={note.id} onCancel={() => setReporting(false)} />}
      </div>
    </li>
  );
}
