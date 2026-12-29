"use client";

import Link from "next/link";
import { useState, type ReactNode } from "react";
import { PersonLink, PersonPhotoLink } from "@/components/person-link";
import { ReportForm } from "@/components/report-button";
import { BookCover } from "@/components/ui/book-cover";
import { AskFirst } from "@/components/ui/ask-first";
import { Button } from "@/components/ui/button";
import { Textarea } from "@/components/ui/field";
import { ShelfMark } from "@/components/shelf-book-row";
import { menuChip, menuHeading } from "@/components/ui/menu";
import { MoreMenu, MoreMenuDivider, MoreMenuItem } from "@/components/ui/more-menu";
import { openOwnMenu } from "@/components/ui/right-click-menu";
import { chatTime, coverLine, linkParts, MESSAGE_LIMIT, sharedBook, type ChatMessage, type ChatPlace } from "@/domain/chat";
import { REACTION_LABELS, REACTIONS, type ReactionKind } from "@/domain/discussion";
import { displayText } from "@/domain/moderation";
import { percentText } from "@/domain/progress";
import { bookSites, type SharedChatBook } from "@/lib/chat-books";
import { cn } from "@/lib/cn";

type Change = (name: string, args: Record<string, unknown>, otherwise: string) => Promise<boolean>;

const REPLY_GONE: Record<ChatMessage["state"], string> = {
  open: "",
  covered: "About a part you haven't reached",
  deleted: "Message deleted",
  hidden: "Hidden by a club admin",
};

export function MessageItem({
  message: m,
  first,
  inClub,
  isAdmin,
  canWrite,
  viewerId,
  filterProfanity,
  timeZone,
  books,
  shared,
  onReply,
  change,
}: {
  message: ChatMessage;
  first: boolean;
  inClub: boolean;
  isAdmin: boolean;
  canWrite: boolean;
  viewerId: string;
  filterProfanity: boolean;
  timeZone: string;
  books: ChatPlace[];
  /** The books shared in this chat, by id, for their cards. */
  shared: ReadonlyMap<string, SharedChatBook>;
  onReply: (message: ChatMessage) => void;
  change: Change;
}) {
  const [mode, setMode] = useState<"view" | "edit" | "delete" | "report" | "cover">("view");
  const mine = m.author?.id === viewerId;
  const name = m.author?.display_name ?? "Former member";
  const open = m.state === "open";
  const time = chatTime(m.created_at, timeZone);
  const words = mine ? (m.body ?? "") : displayText(m.body ?? "", filterProfanity);
  // The card once it's there; until then, or when the book isn't yours to open, the link.
  const link = open ? sharedBook(words, bookSites()) : null;
  const book = link && shared.get(link.id);
  const cover = (book: string) => change("cover_message", { p_message: m.id, p_book: book }, "Couldn't cover that message. Try again.");
  const canUncover = !!m.book && (mine || (isAdmin && m.covered_by_other));
  const react = (kind: ReactionKind, on: boolean) => change("react_to_message", { p_message: m.id, p_kind: kind, p_on: on }, "Couldn't save your reaction. Try again.");

  const menu = open && (
    <MoreMenu label={`More for ${mine ? "your" : `${name}'s`} message`} align={mine ? "right" : "left"} className="text-ink-faint">
      <p className={menuHeading}>Sent {time}</p>
      {canWrite && (
        <>
          <div className="flex flex-wrap gap-1.5 p-1.5">
            {REACTIONS.map((kind) => {
              const on = m.reactions.some((r) => r.kind === kind && r.mine);
              return (
                <button key={kind} type="button" role="menuitemcheckbox" aria-checked={on} data-menu-close onClick={() => void react(kind, !on)} className={menuChip(on)}>
                  {REACTION_LABELS[kind]}
                </button>
              );
            })}
          </div>
          <MoreMenuItem onSelect={() => onReply(m)}>Reply</MoreMenuItem>
        </>
      )}
      <MoreMenuItem onSelect={() => void navigator.clipboard?.writeText(m.body ?? "").catch(() => {})}>Copy</MoreMenuItem>
      {mine && !m.hidden && <MoreMenuItem onSelect={() => setMode("edit")}>Edit</MoreMenuItem>}
      {!m.book && !m.hidden && books.length > 0 && (
        <MoreMenuItem onSelect={() => (books.length === 1 ? void cover(books[0].id) : setMode("cover"))}>Mark as a spoiler</MoreMenuItem>
      )}
      {canUncover && <MoreMenuItem onSelect={() => void change("uncover_message", { p_message: m.id }, "Couldn't uncover that message. Try again.")}>Uncover for everyone</MoreMenuItem>}
      <MoreMenuDivider />
      {mine && (
        <MoreMenuItem danger onSelect={() => setMode("delete")}>
          Delete
        </MoreMenuItem>
      )}
      {!mine && inClub && isAdmin && (
        <MoreMenuItem onSelect={() => void change("hide_message", { p_message: m.id, p_hidden: !m.hidden }, "Couldn't change that. Try again.")}>
          {m.hidden ? "Unhide" : "Hide from the club"}
        </MoreMenuItem>
      )}
      {!mine && (
        <MoreMenuItem danger onSelect={() => setMode("report")}>
          Report
        </MoreMenuItem>
      )}
    </MoreMenu>
  );

  return (
    <li id={`message-${m.id}`} data-own-menu onContextMenu={openOwnMenu} className={cn("relative flex gap-2", first ? "pt-3" : "pt-1", mine && "justify-end")}>
      {!mine && inClub && (first ? <PersonPhotoLink person={m.author} name={name} /> : <span aria-hidden className="w-7 shrink-0" />)}
      <div className={cn("flex min-w-0 flex-1 flex-col gap-1", mine ? "items-end" : "items-start")}>
        {!mine && inClub && first && (
          <PersonLink username={m.author?.username} className="px-1 text-xs font-medium text-ink-muted">
            {name}
          </PersonLink>
        )}
        {mode === "edit" ? (
          <EditMessage
            body={m.body ?? ""}
            onCancel={() => setMode("view")}
            onSave={async (body) => {
              if (await change("edit_message", { p_message: m.id, p_body: body }, "Couldn't save that edit. Try again.")) setMode("view");
            }}
          />
        ) : (
          <div className={cn("flex max-w-[88%] items-center gap-1 sm:max-w-[75%]", mine && "flex-row-reverse")}>
            <Bubble m={m} mine={mine} words={book ? link.words : words} card={book && <BookLinkCard book={book} />} filterProfanity={filterProfanity} onReveal={() => void change("reveal_message", { p_message: m.id }, "Couldn't show that message. Try again.")} />
            {menu}
          </div>
        )}
        {m.reactions.length > 0 && (
          <div className="flex flex-wrap gap-1">
            {m.reactions.map((r) => (
              <button
                key={r.kind}
                type="button"
                disabled={!canWrite}
                // Pressed says it's yours; the name is what's on the pill ("Love 2").
                aria-pressed={r.mine}
                onClick={() => void react(r.kind, !r.mine)}
                className={cn("tap-target rounded-full border px-2 py-0.5 text-xs", r.mine ? "border-accent text-accent" : "border-line text-ink-muted hover:border-line-strong")}
              >
                {REACTION_LABELS[r.kind]} <span className="tabular-nums">{r.count}</span>
              </button>
            ))}
          </div>
        )}
        {(m.edited_at || (m.hidden && open)) && (
          <span className="px-1 text-xs text-ink-faint">{[m.edited_at && "Edited", m.hidden && open && "Hidden from the club"].filter(Boolean).join(" · ")}</span>
        )}
        {mode === "delete" && (
          <AskFirst
            question="Delete your message?"
            detail="It goes for everyone."
            confirmLabel="Delete"
            danger
            action={async () => {
              if (await change("delete_message", { p_message: m.id }, "Couldn't delete that message. Try again.")) setMode("view");
            }}
            fields={{}}
            onCancel={() => setMode("view")}
          />
        )}
        {mode === "cover" && (
          <div role="group" aria-label="Which book does it spoil?" className="flex w-full max-w-md animate-settle-in flex-col gap-2 rounded-xl border border-line bg-surface-sunken p-4 text-sm">
            <p className="font-medium text-ink">Which book does it spoil?</p>
            <div className="flex flex-wrap gap-1.5">
              {books.map((b) => (
                <button
                  key={b.id}
                  type="button"
                  className={cn(menuChip(false), "max-w-full")}
                  onClick={async () => {
                    if (await cover(b.id)) setMode("view");
                  }}
                >
                  <span className="truncate">{b.title}</span>
                </button>
              ))}
            </div>
            <Button size="sm" variant="ghost" edge="start" className="self-start" onClick={() => setMode("view")}>
              Cancel
            </Button>
          </div>
        )}
        {mode === "report" && (
          // Taller than the chat on a small screen, so it opens at its first line.
          <div ref={startAtTop} className="w-full">
            <p className="pt-1 text-xs text-ink-muted">
              {inClub ? "The club's admins will see this message. The Book Worms team will also see" : "The Book Worms team will see this message and"} up to five before it.
            </p>
            <ReportForm subjectType="message" subjectId={m.id} onCancel={() => setMode("view")} />
          </div>
        )}
      </div>
      <SentTime at={m.created_at} timeZone={timeZone} />
    </li>
  );
}

/** When one line of the chat was sent: past the right edge until you swipe the chat left (swipe-times.ts). */
export function SentTime({ at, timeZone }: { at: string; timeZone: string }) {
  return (
    <time dateTime={at} className="chat-sent absolute top-1/2 left-full pl-3 text-xs whitespace-nowrap text-ink-muted tabular-nums" suppressHydrationWarning>
      {chatTime(at, timeZone)}
    </time>
  );
}

/** A book someone shared by its link: its cover, who wrote it and where it stands in your own library. */
function BookLinkCard({ book }: { book: SharedChatBook }) {
  return (
    <Link href={`/books/${book.id}`} className="flex w-64 max-w-full min-w-0 items-center gap-3 rounded-2xl border border-line bg-surface p-3 text-ink transition-colors hover:border-line-strong">
      <BookCover title={book.title} authors={book.authors} src={book.cover_url} className="w-12" />
      <span className="flex min-w-0 flex-col">
        <span className="line-clamp-2 text-[15px] font-semibold">{book.title}</span>
        {book.authors.length > 0 && <span className="truncate text-sm text-ink-muted">{book.authors.join(", ")}</span>}
        {book.mine && <ShelfMark mine={book.mine} />}
      </span>
    </Link>
  );
}

const startAtTop = (el: HTMLElement | null) => el?.scrollIntoView({ block: "start" });

function Bubble({
  m,
  mine,
  words,
  card,
  filterProfanity,
  onReveal,
}: {
  m: ChatMessage;
  mine: boolean;
  words: string;
  /** The book it shares, under the words. */
  card: ReactNode;
  filterProfanity: boolean;
  onReveal: () => void;
}) {
  if (m.state === "deleted" || m.state === "hidden") {
    return <p className="rounded-2xl border border-line px-3.5 py-2 text-sm text-ink-faint italic">{REPLY_GONE[m.state]}</p>;
  }
  if (m.state === "covered") {
    return (
      <div className="flex flex-col items-start gap-1 rounded-2xl border border-dashed border-line-strong px-3.5 py-2.5 text-sm text-ink-muted">
        <span className="flex gap-2">
          <svg aria-hidden viewBox="0 0 20 20" className="mt-0.5 size-4 shrink-0" fill="none" stroke="currentColor" strokeWidth="1.7" strokeLinecap="round" strokeLinejoin="round">
            <rect x="4" y="9" width="12" height="8" rx="2" />
            <path d="M7 9V6.5a3 3 0 0 1 6 0V9" />
          </svg>
          {coverLine(m.book?.title ?? "a book", m.percent ?? 100)}
        </span>
        {m.can_reveal && (
          <Button size="sm" variant="ghost" edge="start" onClick={onReveal}>
            Show anyway
          </Button>
        )}
      </div>
    );
  }
  // In your own bubble everything is the ink that goes on the theme's color.
  const bubble = (words || m.reply || m.book) && (
    <div className={cn("flex min-w-0 flex-col gap-1 rounded-2xl px-3.5 py-2", mine ? MINE : "border border-line bg-surface text-ink")}>
      {m.reply && (
        <a href={`#message-${m.reply.id}`} className={cn("flex flex-col border-l-2 pl-2 text-xs", mine ? "border-current" : "border-line-strong text-ink-muted hover:text-ink")}>
          <span className="font-medium">{m.reply.author_name ?? "Former member"}</span>
          <span className="line-clamp-2">{m.reply.body ? displayText(m.reply.body, filterProfanity) : REPLY_GONE[m.reply.state]}</span>
        </a>
      )}
      {m.book && (
        <Link href={`/books/${m.book.id}`} className={cn("tap-target self-start text-xs font-semibold hover:underline", !mine && "text-accent")}>
          {m.book.title}
          {m.percent != null && ` · ${percentText(m.percent)}`}
        </Link>
      )}
      {words && (
        <p className="text-[15px] leading-relaxed [overflow-wrap:anywhere] whitespace-pre-line">
          {linkParts(words).map((part, i) =>
            part.href ? (
              <a key={i} href={part.href} target="_blank" rel="noopener noreferrer nofollow" className="underline underline-offset-2">
                {part.text}
              </a>
            ) : (
              part.text
            ),
          )}
        </p>
      )}
    </div>
  );
  return (
    <div className={cn("flex min-w-0 flex-col gap-1", mine ? "items-end" : "items-start", m.hidden && "opacity-60")}>
      {bubble}
      {card}
    </div>
  );
}

/** What you wrote wears your theme's color. */
export const MINE = "bg-accent text-accent-ink";

function EditMessage({ body, onSave, onCancel }: { body: string; onSave: (body: string) => Promise<void>; onCancel: () => void }) {
  const [text, setText] = useState(body);
  const [saving, setSaving] = useState(false);
  return (
    <form
      className="flex w-full max-w-md flex-col gap-2"
      onKeyDown={(e) => e.key === "Escape" && onCancel()}
      onSubmit={async (e) => {
        e.preventDefault();
        if (!text.trim()) return;
        setSaving(true);
        await onSave(text.trim());
        setSaving(false);
      }}
    >
      <Textarea value={text} onChange={(e) => setText(e.target.value)} required maxLength={MESSAGE_LIMIT} aria-label="Edit message" autoFocus className="field-sizing-content max-h-60 min-h-16" />
      <div className="flex gap-2">
        <Button type="submit" size="sm" disabled={saving || !text.trim()}>
          Save
        </Button>
        <Button size="sm" variant="ghost" onClick={onCancel}>
          Cancel
        </Button>
      </div>
    </form>
  );
}
