"use client";

import Link from "next/link";
import { useCallback, useEffect, useMemo, useRef, useState } from "react";
import { BlockPerson } from "@/components/block-person";
import { Alert } from "@/components/ui/alert";
import { Avatar } from "@/components/ui/avatar";
import { BackLink } from "@/components/ui/back-link";
import { BookCover } from "@/components/ui/book-cover";
import { Button } from "@/components/ui/button";
import { menuItem } from "@/components/ui/menu";
import { MoreMenu, MoreMenuItem } from "@/components/ui/more-menu";
import {
  chatRows,
  conversationName,
  eventHref,
  eventLine,
  loadedChat,
  mergeLatest,
  mergeOlder,
  sendProblem,
  writingNote,
  type ChatMessage,
  type ChatPlace,
  type LoadedChat,
  type MessagePage,
  type OpenConversation,
} from "@/domain/chat";
import { loadSharedBooks, sharedBookIds, type SharedChatBook } from "@/lib/chat-books";
import { cn } from "@/lib/cn";
import { browserClient } from "@/lib/supabase/lazy-client";
import { useInboxNews } from "../inbox";
import { ChatComposer } from "./chat-composer";
import { MessageItem, MINE, SentTime } from "./message-item";
import { useSwipeForTimes } from "./swipe-times";

/** A message on its way: shown at the foot of the chat until the real one is there. */
export interface Outgoing {
  clientId: string;
  body: string;
  reply: ChatMessage | null;
  book: ChatPlace | null;
  problem: string | null;
}

/** Asks the database; a failure comes back as its code, for the words. */
export async function ask<T>(name: string, args: Record<string, unknown>): Promise<{ data: T | null; failed: boolean; code?: string }> {
  try {
    const supabase = await browserClient();
    const { data, error } = await supabase.rpc(name, args);
    return error ? { data: null, failed: true, code: error.code } : { data: data as T, failed: false };
  } catch {
    return { data: null, failed: true };
  }
}

/** The cards of the books shared here: the first page's come with it, later ones as they're needed. */
function useSharedBooks(messages: readonly ChatMessage[], first: SharedChatBook[], viewerId: string): ReadonlyMap<string, SharedChatBook> {
  const [books, setBooks] = useState(() => new Map(first.map((b) => [b.id, b])));
  const asked = useRef(new Set(first.map((b) => b.id)));
  useEffect(() => {
    const missing = sharedBookIds(messages).filter((id) => !asked.current.has(id));
    if (missing.length === 0) return;
    missing.forEach((id) => asked.current.add(id));
    void browserClient()
      .then((supabase) => loadSharedBooks(supabase, viewerId, missing))
      .then((found) => found.length > 0 && setBooks((have) => new Map([...have, ...found.map((b) => [b.id, b] as const)])))
      // No card then: the link is still there.
      .catch(() => {});
  }, [messages, viewerId]);
  return books;
}

export function Chat({
  conversation: opened,
  page,
  shared: sharedAtFirst,
  viewerId,
  filterProfanity,
  timeZone,
}: {
  conversation: OpenConversation;
  page: MessagePage;
  /** The books the first page of messages shares. */
  shared: SharedChatBook[];
  viewerId: string;
  filterProfanity: boolean;
  timeZone: string;
}) {
  const id = opened.id;
  const [conversation, setConversation] = useState<OpenConversation | null>(opened);
  const [chat, setChat] = useState<LoadedChat>(() => loadedChat(page));
  const [outgoing, setOutgoing] = useState<Outgoing[]>([]);
  const [reply, setReply] = useState<ChatMessage | null>(null);
  const [problem, setProblem] = useState<string | null>(null);
  const [loadingOlder, setLoadingOlder] = useState(false);
  const [away, setAway] = useState(false);
  const [blocking, setBlocking] = useState(false);
  const scroller = useRef<HTMLDivElement>(null);

  // One request at a time: news that comes in while one runs asks for one more after it.
  const running = useRef(false);
  const again = useRef<"no" | "messages" | "all">("no");
  const refresh = useCallback(
    async (what: "messages" | "all") => {
      if (running.current) {
        again.current = what === "all" ? "all" : again.current === "all" ? "all" : "messages";
        return;
      }
      running.current = true;
      let next: "messages" | "all" | "no" = what;
      while (next !== "no") {
        const [header, latest] = await Promise.all([
          next === "all" ? ask<OpenConversation>("conversation", { p_conversation: id }) : null,
          ask<MessagePage>("chat_messages", { p_conversation: id }),
        ]);
        // Left the club, or blocked: there's nothing here to read anymore.
        if ((header && !header.failed && !header.data) || latest.code === "42501") {
          setConversation(null);
          break;
        }
        if (header?.data) setConversation(header.data);
        if (latest.data) setChat((have) => mergeLatest(have, latest.data!));
        next = again.current;
        again.current = "no";
      }
      running.current = false;
    },
    [id],
  );
  useInboxNews((which) => {
    if (which === null) void refresh("all");
    else if (which === id) void refresh("messages");
  });

  // Seen, once it has been on screen in front of someone.
  const newest = chat.messages.at(-1)?.id ?? null;
  useEffect(() => {
    if (newest && document.visibilityState === "visible") void ask("read_conversation", { p_conversation: id });
  }, [id, newest]);

  const loadOlder = useCallback(async () => {
    if (!chat.next || loadingOlder) return;
    setLoadingOlder(true);
    const older = await ask<MessagePage>("chat_messages", { p_conversation: id, p_before: chat.next.before, p_before_id: chat.next.before_id });
    if (older.data) setChat((have) => mergeOlder(have, older.data!));
    setProblem(older.failed ? "Couldn't load earlier messages. Try again." : null);
    setLoadingOlder(false);
  }, [chat.next, id, loadingOlder]);

  // Earlier messages load as you reach the top; the button is there for the keyboard and for a retry.
  const top = useRef<HTMLDivElement>(null);
  useEffect(() => {
    if (!top.current || !chat.next || problem) return;
    const watch = new IntersectionObserver((seen) => seen[0]?.isIntersecting && void loadOlder(), { root: scroller.current, rootMargin: "200px" });
    watch.observe(top.current);
    return () => watch.disconnect();
  }, [chat.next, loadOlder, problem]);

  // In the order they were written, even when the first is slow.
  const line = useRef<Promise<void>>(Promise.resolve());
  const deliver = (message: Outgoing) => {
    line.current = line.current.then(async () => {
      const sent = await ask<string>("send_message", {
        p_conversation: id,
        p_body: message.body,
        p_client_id: message.clientId,
        p_reply_to: message.reply?.id ?? null,
        p_book: message.book?.id ?? null,
      });
      if (sent.failed) {
        setOutgoing((all) => all.map((o) => (o.clientId === message.clientId ? { ...o, problem: sendProblem(sent.code) } : o)));
        if (sent.code === "42501") void refresh("all");
        return;
      }
      await refresh("messages");
    });
  };
  const send = (body: string, book: ChatPlace | null) => {
    const message: Outgoing = { clientId: crypto.randomUUID(), body, reply, book, problem: null };
    setOutgoing((all) => [...all, message]);
    setReply(null);
    scroller.current?.scrollTo({ top: 0 });
    deliver(message);
  };
  const retry = (message: Outgoing) => {
    setOutgoing((all) => all.map((o) => (o.clientId === message.clientId ? { ...o, problem: null } : o)));
    deliver(message);
  };

  /** Changes a message, then shows it as the database has it. */
  const change = useCallback(
    async (name: string, args: Record<string, unknown>, otherwise: string) => {
      const result = await ask(name, args);
      setProblem(result.failed ? otherwise : null);
      await refresh("messages");
      return !result.failed;
    },
    [refresh],
  );

  const arrived = useMemo(() => new Set(chat.messages.map((m) => m.client_id).filter(Boolean)), [chat.messages]);
  const waiting = outgoing.filter((o) => !arrived.has(o.clientId));
  const shared = useSharedBooks(chat.messages, sharedAtFirst, viewerId);
  const swipe = useSwipeForTimes();
  const rows = useMemo(() => chatRows(chat.messages, { timeZone }), [chat.messages, timeZone]);

  if (!conversation) {
    return (
      <div className="mx-auto flex max-w-3xl flex-col gap-4">
        <BackLink href="/messages" label="Messages" />
        <Alert>This chat isn&apos;t open to you anymore.</Alert>
      </div>
    );
  }

  const name = conversationName(conversation);
  const club = conversation.club;
  const about = club ? `/clubs/${club.id}` : conversation.friend ? `/people/${conversation.friend.username}` : null;
  const blockedNote = writingNote(conversation.writing, name);
  const isAdmin = club?.role === "owner" || club?.role === "admin";

  const book = club?.book;
  // Only what the name doesn't say: a friend's @name is on their page.
  const detail = [club && `${club.members} ${club.members === 1 ? "member" : "members"}${book ? ` · Reading ${book.title}` : ""}`, conversation.muted && "Muted"].filter(Boolean).join(" · ");
  const title = (
    <>
      {/* With very large text there's room for the name or the photo: the name stays. */}
      <span className="hidden shrink-0 @min-[10rem]:block">
        {book ? (
          <BookCover title={book.title} authors={book.authors} src={book.cover_url} className="w-8" />
        ) : (
          <Avatar name={name} src={conversation.friend?.avatar_url} className="size-11" />
        )}
      </span>
      <span className="glass floating-pane flex min-h-11 min-w-0 flex-col justify-center rounded-full px-4 py-1 transition-colors group-hover:border-line-strong">
        <span data-page-name className="truncate text-[15px] leading-tight font-semibold text-ink">{name}</span>
        {detail && <span className="truncate text-xs text-ink-muted">{detail}</span>}
      </span>
    </>
  );

  return (
    // Fills the window under the header: the chat scrolls inside it and the box to write in stays
    // put. On a phone the tab bar steps aside (globals.css, data-chat).
    <div data-chat className="mx-auto -mt-4 -mb-32 flex h-[calc(100dvh-5.5rem)] max-w-3xl flex-col sm:-mt-6 sm:-mb-16 sm:h-[calc(100dvh-6rem)]">
      {blocking && conversation.friend && (
        <div className="pt-3">
          <BlockPerson person={conversation.friend} onCancel={() => setBlocking(false)} />
        </div>
      )}

      <div className="relative min-h-0 flex-1">
        {/* Over the messages, which fade out under it: no bar, and nothing to line up with the clock. */}
        <header className="pointer-events-none absolute inset-x-0 top-0 z-10 flex items-center gap-2 *:pointer-events-auto">
          <BackLink href="/messages" label="Messages" floating />
          <h1 className="pointer-events-none! @container min-w-0 flex-1">
            {about ? (
              <Link href={about} aria-label={club ? `${name}, open the club` : `${name}, view profile`} className="group pointer-events-auto flex w-fit max-w-full items-center gap-2 rounded-full">
                {title}
              </Link>
            ) : (
              <span className="flex w-fit max-w-full items-center gap-2">{title}</span>
            )}
          </h1>
          <MoreMenu label={`More for ${name}`} className="glass floating-pane size-11! text-ink">
            {about && (
              <Link role="menuitem" href={about} className={menuItem}>
                {club ? "Open the club" : "View profile"}
              </Link>
            )}
            <MoreMenuItem
              onSelect={async () => {
                const result = await ask("mute_conversation", { p_conversation: id, p_muted: !conversation.muted });
                if (result.failed) setProblem("Couldn't change that. Try again.");
                else setConversation({ ...conversation, muted: !conversation.muted });
              }}
            >
              {conversation.muted ? "Unmute" : "Mute"}
            </MoreMenuItem>
            {conversation.friend && (
              <MoreMenuItem danger onSelect={() => setBlocking(true)}>
                Block
              </MoreMenuItem>
            )}
          </MoreMenu>
        </header>
        {/* Drawn from the foot up, so it opens on the newest message, and earlier ones that load
            in above don't move what you're reading. */}
        <div
          ref={scroller}
          onScroll={(e) => setAway(e.currentTarget.scrollTop < -400)}
          className="chat-scroller -mx-5 flex h-full flex-col-reverse overflow-x-hidden overflow-y-auto overscroll-contain px-5"
          {...swipe}
          tabIndex={0}
          role="log"
          aria-label={`Messages with ${name}`}
        >
          <div className="chat-pulled mt-auto flex flex-col pt-16 pb-4">
            {chat.next ? (
              <div ref={top} className="flex justify-center pb-4">
                <Button size="sm" variant="secondary" disabled={loadingOlder} onClick={() => void loadOlder()}>
                  {loadingOlder ? "Loading…" : "Earlier messages"}
                </Button>
              </div>
            ) : (
              <p className="px-6 pb-4 text-center text-sm text-ink-muted">
                {club ? `This is the start of ${name}'s chat. Members can read all of it.` : `This is the start of your messages with ${name}. Only the two of you can read them.`}
                {" "}Pick a book with the book button to keep a message covered until the other{club ? "s get" : " gets"} there.
              </p>
            )}
            <ul className="flex flex-col">
              {rows.map((row) => {
                if (row.type === "time") {
                  return (
                    <li key={row.key} className="pt-5 pb-2 text-center text-xs font-medium text-ink-faint" suppressHydrationWarning>
                      {row.label}
                    </li>
                  );
                }
                const m = row.message;
                if (m.kind === "event") {
                  if (!m.event) return null;
                  const words = eventLine(m.event, m.author?.id === viewerId ? "You" : (m.author?.display_name ?? "Former member"), timeZone);
                  const href = club ? eventHref(m.event, club.id, m.author) : null;
                  return (
                    <li key={row.key} className="relative px-6 py-2 text-center text-xs text-balance text-ink-muted">
                      {href ? (
                        <Link href={href} className="tap-target underline decoration-line-strong underline-offset-4 hover:text-ink">
                          {words}
                        </Link>
                      ) : (
                        words
                      )}
                      <SentTime at={m.created_at} timeZone={timeZone} />
                    </li>
                  );
                }
                return (
                  <MessageItem
                    key={row.key}
                    message={m}
                    first={row.first}
                    inClub={!!club}
                    isAdmin={isAdmin}
                    canWrite={conversation.writing === "yes"}
                    viewerId={viewerId}
                    filterProfanity={filterProfanity}
                    timeZone={timeZone}
                    books={conversation.books}
                    shared={shared}
                    onReply={setReply}
                    change={change}
                  />
                );
              })}
              {waiting.map((o) => (
                <li key={o.clientId} className="flex flex-col items-end gap-1 pt-3">
                  <p className={cn("max-w-[80%] rounded-2xl px-3.5 py-2 text-[15px] leading-relaxed break-words whitespace-pre-line opacity-70", MINE)}>{o.body}</p>
                  {o.problem ? (
                    <span role="alert" className="flex flex-wrap items-center justify-end gap-x-1 text-xs text-danger">
                      {o.problem}
                      <Button size="sm" variant="ghost" onClick={() => retry(o)}>
                        Try again
                      </Button>
                      <Button size="sm" variant="ghost" edge="end" onClick={() => setOutgoing((all) => all.filter((x) => x.clientId !== o.clientId))}>
                        Remove
                      </Button>
                    </span>
                  ) : (
                    <span className="text-xs text-ink-faint">Sending…</span>
                  )}
                </li>
              ))}
            </ul>
          </div>
        </div>
        {away && (
          <Button size="sm" variant="secondary" className="absolute bottom-3 left-1/2 -translate-x-1/2 animate-pop-in bg-surface-raised" onClick={() => scroller.current?.scrollTo({ top: 0 })}>
            Latest messages
          </Button>
        )}
      </div>

      {problem && (
        <Alert tone="danger" className="mb-2">
          {problem}
        </Alert>
      )}
      {blockedNote ? (
        <p className="border-t border-line pt-4 pb-[max(1.25rem,env(safe-area-inset-bottom))] text-center text-sm text-ink-muted">
          {blockedNote}
          {conversation.writing === "off_me" && (
            <>
              {" "}
              <Link href="/settings#privacy" className="underline underline-offset-4 hover:text-ink">
                Open Settings
              </Link>
            </>
          )}
        </p>
      ) : (
        <ChatComposer name={name} books={conversation.books} reply={reply} onCancelReply={() => setReply(null)} onSend={send} />
      )}
    </div>
  );
}
