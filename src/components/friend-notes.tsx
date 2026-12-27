"use client";

import Link from "next/link";
import { useActionState, useState, useTransition } from "react";
import {
  deleteFriendNoteAction,
  dismissRecommendationAction,
  inviteToBuddyReadAction,
  removeFromBuddyReadAction,
  sendFriendNoteAction,
  setBuddyCohostAction,
  startBuddyReadAction,
  type FriendNoteState,
} from "@/app/(app)/books/friend-note-actions";
import { shelveBookAction } from "@/app/(app)/books/actions";
import { BookMenu } from "@/components/book-menu";
import { ReportForm } from "@/components/report-button";
import { MoreMenu, MoreMenuItem } from "@/components/ui/more-menu";
import { openOwnMenu } from "@/components/ui/right-click-menu";
import { Alert } from "@/components/ui/alert";
import { AskFirst } from "@/components/ui/ask-first";
import { Avatar } from "@/components/ui/avatar";
import { BookCover } from "@/components/ui/book-cover";
import { Button } from "@/components/ui/button";
import { Input, Textarea } from "@/components/ui/field";
import { ProgressBar } from "@/components/ui/progress";
import {
  BUDDY_READ_MAX,
  FRIEND_NOTE_MAX,
  buddyStandings,
  isBuddyHost,
  sentStatus,
  spotLabel,
  waitingLine,
  type BuddyMember,
  type BuddyRead,
  type BuddyRole,
  type FriendNote,
  type NotePerson,
  type WaitingNote,
} from "@/domain/friend-notes";
import { stars } from "@/domain/discovery";
import { displayText } from "@/domain/moderation";
import { noteTime } from "@/domain/profile-space";
import { percentText, wholePercent } from "@/domain/progress";
import { firstName } from "@/domain/words";


/** Tick the friends something goes to. */
function FriendPicker({ friends, chosen, onChange, max }: { friends: NotePerson[]; chosen: Set<string>; onChange: (next: Set<string>) => void; max?: number }) {
  const [q, setQ] = useState("");
  const needle = q.trim().toLowerCase();
  const shown = friends.filter((f) => !needle || f.display_name.toLowerCase().includes(needle) || f.username.toLowerCase().includes(needle));
  return (
    <fieldset className="flex flex-col gap-2">
      <legend className="pb-2 text-sm font-medium text-ink">To</legend>
      {friends.length > 8 && <Input value={q} onChange={(e) => setQ(e.target.value)} placeholder="Search your friends" aria-label="Search your friends" />}
      {/* -mx-2: each row is padded 8px for its hover fill, so the checkboxes start under "To". */}
      <ul className="-mx-2 flex max-h-64 flex-col overflow-y-auto">
        {shown.map((f) => {
          const on = chosen.has(f.id);
          const full = !on && max != null && chosen.size >= max;
          return (
            <li key={f.id}>
              <label className={`flex min-h-11 items-center gap-3 rounded-xl px-2 py-1.5 ${full ? "opacity-50" : "cursor-pointer hover:bg-surface-sunken"}`}>
                <input
                  type="checkbox"
                  name="friend"
                  value={f.id}
                  checked={on}
                  disabled={full}
                  onChange={(e) => {
                    const next = new Set(chosen);
                    if (e.target.checked) next.add(f.id);
                    else next.delete(f.id);
                    onChange(next);
                  }}
                  className="size-5 shrink-0 accent-accent"
                />
                <Avatar name={f.display_name} src={f.avatar_url} size="sm" />
                <span className="min-w-0 flex-1 truncate text-sm text-ink">{f.display_name}</span>
              </label>
            </li>
          );
        })}
        {shown.length === 0 && <li className="px-2 text-sm text-ink-muted">No friends match.</li>}
      </ul>
    </fieldset>
  );
}

type Mode = "recommend" | "spot" | "buddy";

const MODES: { id: Mode; label: string; hint: string }[] = [
  { id: "recommend", label: "Recommend it", hint: "Tell a friend they should read this. They get it with your note and can add it in one tap." },
  { id: "spot", label: "Leave a note at a spot", hint: "Your friend is told a note is waiting, but can only read it once their own reading gets there. No spoilers." },
  {
    id: "buddy",
    label: "Start a buddy read",
    hint: `Read it together, up to ${BUDDY_READ_MAX} of you. Everyone who joins sees each other's progress in this book and can leave notes along the way. Add dates now or later, and split it into weeks on the buddy read's page.`,
  },
];

/**
 * The three ways to bring a friend into a book: recommend it, leave a note that waits at a
 * spot, or start a buddy read. One friend picker, one box for words.
 */
export function ShareWithFriends({
  bookId,
  friends,
  startPercent,
  initialMode = "recommend",
  initialFriend,
  onlySpot = false,
}: {
  bookId: string;
  friends: NotePerson[];
  /** Where the viewer is in the book, to start the spot at. */
  startPercent: number | null;
  initialMode?: Mode;
  initialFriend?: string;
  /** In a buddy read: only "leave a note at a spot", to the buddies passed as friends. */
  onlySpot?: boolean;
}) {
  const [mode, setMode] = useState<Mode>(initialMode);
  const [chosen, setChosen] = useState<Set<string>>(() => new Set(initialFriend && friends.some((f) => f.id === initialFriend) ? [initialFriend] : []));
  const [body, setBody] = useState("");
  const [percent, setPercent] = useState(String(wholePercent(startPercent ?? 0)));
  const [startsOn, setStartsOn] = useState("");
  const [endsOn, setEndsOn] = useState("");
  const [noteState, send, sending] = useActionState<FriendNoteState, FormData>(sendFriendNoteAction, {});
  const [buddyState, start, starting] = useActionState<FriendNoteState, FormData>(startBuddyReadAction, {});
  // Sent: clear the words, keep the friends (adjusting state while rendering, not in an effect).
  const [seen, setSeen] = useState(noteState.sent);
  if (noteState.sent !== seen) {
    setSeen(noteState.sent);
    setBody("");
  }
  const state = mode === "buddy" ? buddyState : noteState;
  const pending = sending || starting;
  const current = MODES.find((m) => m.id === mode)!;
  const datesOk = !startsOn || !endsOn || endsOn >= startsOn;
  const ready = chosen.size > 0 && (mode !== "spot" || body.trim().length > 0) && (mode !== "buddy" || datesOk);

  if (friends.length === 0) {
    return (
      <p className="glass rounded-2xl p-card text-sm text-ink-muted">
        Add a friend first, then you can recommend books, leave each other notes and read together.{" "}
        <Link href="/friends/people" className="font-medium text-ink underline-offset-2 hover:underline">
          Find friends
        </Link>
      </p>
    );
  }

  return (
    <form action={mode === "buddy" ? start : send} className="glass flex flex-col gap-5 rounded-2xl p-card">
      <input type="hidden" name="bookId" value={bookId} />
      <input type="hidden" name="kind" value={mode} />
      {!onlySpot && (
        <div role="tablist" aria-label="What to do" className="flex flex-wrap gap-2">
          {MODES.map((m) => (
            <Button key={m.id} type="button" size="sm" role="tab" aria-selected={mode === m.id} variant={mode === m.id ? "primary" : "secondary"} onClick={() => setMode(m.id)}>
              {m.label}
            </Button>
          ))}
        </div>
      )}
      <p className="text-sm text-ink-muted">{current.hint}</p>

      <FriendPicker friends={friends} chosen={chosen} onChange={setChosen} max={mode === "buddy" ? BUDDY_READ_MAX - 1 : undefined} />
      {mode === "buddy" && chosen.size >= BUDDY_READ_MAX - 1 && (
        <p className="text-sm text-ink-muted">
          That&apos;s a full buddy read. For a bigger group,{" "}
          <Link href="/clubs/new" className="font-medium text-ink underline-offset-2 hover:underline">
            start a club
          </Link>
          .
        </p>
      )}

      {mode === "buddy" && (
        <fieldset className="flex flex-col gap-2">
          <legend className="pb-2 text-sm font-medium text-ink">Dates (optional)</legend>
          <div className="grid grid-cols-1 gap-3 sm:grid-cols-2">
            <label className="flex flex-col gap-1.5 text-sm text-ink-muted">
              Start
              <Input type="date" name="startsOn" value={startsOn} onChange={(e) => setStartsOn(e.target.value)} />
            </label>
            <label className="flex flex-col gap-1.5 text-sm text-ink-muted">
              Finish by
              <Input type="date" name="endsOn" value={endsOn} min={startsOn || undefined} onChange={(e) => setEndsOn(e.target.value)} />
            </label>
          </div>
          {!datesOk && <p className="text-sm text-danger">Pick a finish date after the start.</p>}
        </fieldset>
      )}

      {mode === "spot" && (
        <label className="flex flex-col gap-1.5 text-sm font-medium text-ink">
          Where in the book
          <span className="flex items-center gap-2">
            <Input
              type="number"
              name="percent"
              inputMode="numeric"
              min={0}
              max={100}
              step={1}
              value={percent}
              onChange={(e) => setPercent(e.target.value)}
              className="w-24"
              aria-describedby="spot-hint"
            />
            <span className="font-normal text-ink-muted">% of the way through</span>
          </span>
          <span id="spot-hint" className="text-xs font-normal text-ink-faint">
            {startPercent != null ? `It starts where you are now (${percentText(startPercent)}).` : "Use the percent from your e-reader, or your page divided by the page count."}
          </span>
        </label>
      )}

      {mode !== "buddy" && (
        <label className="flex flex-col gap-1.5 text-sm font-medium text-ink">
          {mode === "spot" ? "Your note" : "Why they'd like it (optional)"}
          <Textarea
            name="body"
            rows={3}
            maxLength={FRIEND_NOTE_MAX}
            value={body}
            onChange={(e) => setBody(e.target.value)}
            placeholder={mode === "spot" ? "Text me the SECOND you read this chapter." : "This is so you. Trust me."}
          />
          <span className="text-xs font-normal text-ink-faint tabular-nums">
            {body.length}/{FRIEND_NOTE_MAX}
          </span>
        </label>
      )}

      {state.error && <Alert tone="danger">{state.error}</Alert>}
      {mode !== "buddy" && noteState.message && !sending && <Alert tone="success">{noteState.message}</Alert>}
      <div>
        <Button type="submit" disabled={pending || !ready}>
          {pending ? "Sending…" : mode === "recommend" ? "Recommend" : mode === "spot" ? "Leave the note" : "Start the buddy read"}
        </Button>
      </div>
    </form>
  );
}

/** Invite more friends into a buddy read. */
export function InviteBuddies({ id, friends, room }: { id: string; friends: NotePerson[]; room: number }) {
  const [chosen, setChosen] = useState<Set<string>>(new Set());
  const [state, action, pending] = useActionState<FriendNoteState, FormData>(inviteToBuddyReadAction, {});
  const [seen, setSeen] = useState(state.sent);
  if (state.sent !== seen) {
    setSeen(state.sent);
    setChosen(new Set());
  }
  if (friends.length === 0 || room <= 0) return null;
  return (
    <form action={action} className="flex flex-col gap-3">
      <input type="hidden" name="id" value={id} />
      <FriendPicker friends={friends} chosen={chosen} onChange={setChosen} max={room} />
      {state.error && <Alert tone="danger">{state.error}</Alert>}
      {state.message && !pending && <Alert tone="success">{state.message}</Alert>}
      <div>
        <Button type="submit" size="sm" disabled={pending || chosen.size === 0}>
          {pending ? "Inviting…" : "Invite"}
        </Button>
      </div>
    </form>
  );
}

function PersonLink({ person }: { person: NotePerson | null }) {
  if (!person) return <span className="font-medium text-ink">Someone</span>;
  return (
    <Link href={`/people/${person.username}`} className="font-medium text-ink hover:underline">
      {person.display_name}
    </Link>
  );
}

/**
 * A note the viewer may read: one a friend sent (a recommendation, or a note at a spot they
 * have reached), or one the viewer sent, with how it is doing.
 */
export function FriendNoteItem({ note, viewerId, filterProfanity, showBook = false }: { note: FriendNote; viewerId: string; filterProfanity: boolean; showBook?: boolean }) {
  const [pending, start] = useTransition();
  const [error, setError] = useState<string | null>(null);
  const [gone, setGone] = useState(false);
  const [reporting, setReporting] = useState(false);
  const [removing, setRemoving] = useState(false);
  if (gone) return null;
  const mine = note.author?.id === viewerId;
  const other = mine ? note.recipient : note.author;
  const run = (work: () => Promise<{ error?: string }>) =>
    start(async () => {
      const r = await work();
      if (r.error) setError(r.error);
      else setGone(true);
    });
  return (
    <li data-own-menu onContextMenu={openOwnMenu} className="flex gap-3 py-3">
      {other ? (
        <Link href={`/people/${other.username}`} className="shrink-0">
          <Avatar name={other.display_name} src={other.avatar_url} size="sm" />
        </Link>
      ) : (
        <Avatar name="?" size="sm" />
      )}
      <div className="flex min-w-0 flex-1 flex-col gap-1">
        <p className="text-sm text-ink-muted">
          {mine ? (
            <>
              You {note.kind === "recommend" ? "recommended this to" : `left a note at ${spotLabel(note.percent ?? 0)} for`} <PersonLink person={other} />
            </>
          ) : (
            <>
              <PersonLink person={other} /> {note.kind === "recommend" ? "recommended this to you" : `left you a note at ${spotLabel(note.percent ?? 0)}`}
            </>
          )}
          {showBook && note.book && (
            <>
              {" "}
              in{" "}
              <Link href={`/books/${note.book.id}#friends`} className="font-medium text-ink hover:underline">
                {note.book.title}
              </Link>
            </>
          )}{" "}
          <time dateTime={note.created_at} className="text-xs text-ink-faint">
            {noteTime(note.created_at)}
          </time>
        </p>
        {note.body && <p className="whitespace-pre-line break-words text-ink">{displayText(note.body, filterProfanity)}</p>}
        {mine && other && <p className="text-xs text-ink-faint">{sentStatus(note, firstName(other.display_name))}</p>}
        {error && <p className="text-sm text-danger">{error}</p>}
        {!mine && note.kind === "recommend" && note.outcome == null && (
          <div className="flex">
            <Button size="sm" variant="ghost" edge="start" disabled={pending} onClick={() => run(() => dismissRecommendationAction(note.id))}>
              Not for me
            </Button>
          </div>
        )}
        {reporting && <ReportForm subjectType="friend_note" subjectId={note.id} onCancel={() => setReporting(false)} />}
        {removing && (
          <AskFirst
            question={mine ? "Take this back?" : "Remove this?"}
            detail={mine ? `It's deleted, and ${other ? firstName(other.display_name) : "they"} won't see it anymore.` : "It's deleted for both of you."}
            confirmLabel={mine ? "Take back" : "Remove"}
            danger
            action={() => run(() => deleteFriendNoteAction(note.id))}
            fields={{}}
            onCancel={() => setRemoving(false)}
          />
        )}
      </div>
      {/* One thing to do is said in a word; removing or reporting is behind three dots. */}
      {mine || !note.body ? (
        <Button size="sm" variant="ghost" edge="end" disabled={pending} onClick={() => setRemoving(true)} className="-mt-1 shrink-0">
          {mine ? "Take back" : "Remove"}
        </Button>
      ) : (
        <MoreMenu label="More for this note" className="-mt-1 -mr-1.5">
          <MoreMenuItem danger disabled={pending} onSelect={() => setRemoving(true)}>
            Remove
          </MoreMenuItem>
          <MoreMenuItem danger onSelect={() => setReporting(true)}>
            Report
          </MoreMenuItem>
        </MoreMenu>
      )}
    </li>
  );
}

/** A recommendation in the Friends tab: the book, who sent it and why, Add or Not for me. */
export function RecommendationCard({ note, filterProfanity }: { note: FriendNote; filterProfanity: boolean }) {
  const [pending, start] = useTransition();
  const [gone, setGone] = useState(false);
  const [reporting, setReporting] = useState(false);
  if (gone || !note.book) return null;
  return (
    <li className="flex gap-3 py-3">
      <BookMenu bookId={note.book.id} title={note.book.title} compact className="shrink-0">
        <Link href={`/books/${note.book.id}#friends`} className="block">
          <BookCover title={note.book.title} authors={note.book.authors} src={note.book.cover_url} className="w-14" />
        </Link>
      </BookMenu>
      <div className="flex min-w-0 flex-1 flex-col gap-1">
        <Link href={`/books/${note.book.id}#friends`} className="font-medium text-ink hover:underline">
          {note.book.title}
        </Link>
        <p className="text-sm text-ink-muted">
          <PersonLink person={note.author} /> thinks you&apos;d like it
        </p>
        {note.body && <p className="whitespace-pre-line break-words text-sm text-ink">&ldquo;{displayText(note.body, filterProfanity)}&rdquo;</p>}
        <div className="flex flex-wrap items-center gap-2 pt-1">
          <form action={shelveBookAction}>
            <input type="hidden" name="bookId" value={note.book.id} />
            <input type="hidden" name="status" value="want_to_read" />
            <Button type="submit" size="sm">
              Want to read
            </Button>
          </form>
          <Button
            size="sm"
            variant="ghost"
            disabled={pending}
            onClick={() =>
              start(async () => {
                const r = await dismissRecommendationAction(note.id);
                if (!r.error) setGone(true);
              })
            }
          >
            Not for me
          </Button>
        </div>
        {reporting && <ReportForm subjectType="friend_note" subjectId={note.id} onCancel={() => setReporting(false)} />}
      </div>
      {/* Reporting sits behind three dots, as on a note, so it never wraps under the buttons. */}
      {note.body && (
        <MoreMenu label="More for this recommendation" className="-mt-1 -mr-1.5">
          <MoreMenuItem danger onSelect={() => setReporting(true)}>
            Report
          </MoreMenuItem>
        </MoreMenu>
      )}
    </li>
  );
}

/** A note further on: who and where, and nothing else. */
export function WaitingNoteRow({ note, showBook = false }: { note: WaitingNote; showBook?: boolean }) {
  return (
    <li className="flex items-center gap-3 py-3">
      <span aria-hidden className="flex size-8 shrink-0 items-center justify-center rounded-full bg-accent-soft text-accent">
        <svg viewBox="0 0 20 20" className="size-4" fill="currentColor">
          <path d="M10 2a4 4 0 0 0-4 4v2H5a1 1 0 0 0-1 1v8a1 1 0 0 0 1 1h10a1 1 0 0 0 1-1V9a1 1 0 0 0-1-1h-1V6a4 4 0 0 0-4-4Zm2 6H8V6a2 2 0 1 1 4 0v2Z" />
        </svg>
      </span>
      <p className="min-w-0 flex-1 text-sm text-ink-muted">
        <span className="font-medium text-ink">{note.author.display_name}</span> left you a note
        {showBook && (
          <>
            {" "}
            in{" "}
            <Link href={`/books/${note.book.id}#friends`} className="font-medium text-ink hover:underline">
              {note.book.title}
            </Link>
          </>
        )}
        . <span className="text-ink">{waitingLine(note.percent)}.</span>
      </p>
    </li>
  );
}

const ROLE_LABEL: Record<BuddyRole, string | null> = { host: "Host", cohost: "Co-host", reader: null };

/** "Finished · 4.5★", "Finished · rating hidden until you finish", "40%". */
function standing(m: BuddyMember): string {
  if (m.status === "invited") return "Invited";
  if (m.percent == null) return "Joined";
  if (m.percent >= 100) return m.rating != null ? `Finished · ${stars(m.rating)}` : "Finished";
  return percentText(m.percent);
}

/**
 * Everyone in a buddy read, furthest first, each with their place in the book. A finished
 * buddy's rating shows once you've finished too. Hosts get a menu on each reader: make or
 * unmake a co-host, take them out.
 */
export function BuddyStandings({ read, viewerId }: { read: BuddyRead; viewerId: string }) {
  const host = isBuddyHost(read);
  const [pending, start] = useTransition();
  const [error, setError] = useState<string | null>(null);
  const run = (work: () => Promise<{ error?: string }>) =>
    start(async () => {
      const r = await work();
      setError(r.error ?? null);
    });
  return (
    <>
      <ul className="flex flex-col gap-3">
        {buddyStandings(read).map((m) => {
          const mine = m.id === viewerId;
          const roleLabel = ROLE_LABEL[m.role];
          return (
            <li key={m.id} className="flex items-center gap-3">
              <Link href={`/people/${m.username}`} className="shrink-0">
                <Avatar name={m.display_name} src={m.avatar_url} size="sm" />
              </Link>
              <div className="flex min-w-0 flex-1 flex-col gap-1">
                <div className="flex items-baseline justify-between gap-2 text-sm">
                  <span className="flex min-w-0 items-baseline gap-2">
                    <Link href={`/people/${m.username}`} className="truncate font-medium text-ink hover:text-accent">
                      {mine ? "You" : m.display_name}
                    </Link>
                    {roleLabel && m.status === "joined" && <span className="shrink-0 text-xs text-ink-faint">{roleLabel}</span>}
                  </span>
                  <span className="shrink-0 text-ink-muted tabular-nums">{standing(m)}</span>
                </div>
                {m.percent != null && <ProgressBar value={m.percent} label={`${mine ? "Your" : `${firstName(m.display_name)}'s`} progress`} />}
                {m.rated && m.rating == null && <p className="text-xs text-ink-faint">Their rating shows when you finish.</p>}
              </div>
              {host && !mine && m.role !== "host" && (
                <MoreMenu label={`More for ${m.display_name}`} className="-mr-1.5">
                  {m.status === "joined" && (
                    <MoreMenuItem disabled={pending} onSelect={() => run(() => setBuddyCohostAction(read.id, m.id, m.role !== "cohost"))}>
                      {m.role === "cohost" ? "Remove as co-host" : "Make co-host"}
                    </MoreMenuItem>
                  )}
                  <MoreMenuItem danger disabled={pending} onSelect={() => run(() => removeFromBuddyReadAction(read.id, m.id))}>
                    {m.status === "invited" ? "Cancel invitation" : "Take out of this buddy read"}
                  </MoreMenuItem>
                </MoreMenu>
              )}
              {/* Keeps every row's percent and bar lined up with the rows that have a menu. */}
              {host && (mine || m.role === "host") && <span aria-hidden className="size-8 shrink-0 -mr-1.5" />}
            </li>
          );
        })}
      </ul>
      {error && <Alert tone="danger">{error}</Alert>}
    </>
  );
}
