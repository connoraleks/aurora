"use client";

import Link from "next/link";
import { useCallback, useEffect, useMemo, useRef, useState } from "react";
import { BlockPerson } from "@/components/block-person";
import { Alert } from "@/components/ui/alert";
import { BackLink } from "@/components/ui/back-link";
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
import { browserClient } from "@/lib/supabase/lazy-client";
import { ConversationPicture } from "../conversation-list";
import { useInboxNews } from "../inbox";
import { ChatComposer } from "./chat-composer";
import { MessageItem } from "./message-item";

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

export function Chat({
  conversation: opened,
  page,
  viewerId,
  filterProfanity,
  timeZone,
}: {
  conversation: OpenConversation;
  page: MessagePage;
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

  return (
    // Fills the window under the header: the chat scrolls inside it and the box to write in stays
    // put. On a phone the tab bar steps aside (globals.css, data-chat).
    <div data-chat className="mx-auto -mt-4 -mb-32 flex h-[calc(100dvh-5.5rem)] max-w-3xl flex-col sm:-mt-6 sm:-mb-16 sm:h-[calc(100dvh-6rem)]">
      <header className="flex items-center gap-3 border-b border-line pb-3">
        <div className="flex min-w-0 flex-1 flex-col gap-2">
          <BackLink href="/messages" label="Messages" />
          <div className="flex items-center gap-3">
            <ConversationPicture conversation={conversation} />
            <div className="flex min-w-0 flex-col">
              <h1 className="truncate font-display text-xl font-semibold tracking-tight text-ink">
                {about ? (
                  <Link href={about} className="hover:text-accent">
                    {name}
                  </Link>
                ) : (
                  name
                )}
              </h1>
              <p className="truncate text-sm text-ink-muted">
                {club ? `${club.members} ${club.members === 1 ? "member" : "members"}${club.book ? ` · Reading ${club.book.title}` : ""}` : `@${conversation.friend?.username ?? ""}`}
                {conversation.muted && " · Muted"}
              </p>
            </div>
          </div>
        </div>
        <MoreMenu label={`More for ${name}`} className="-mr-1.5 self-end">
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
      {blocking && conversation.friend && (
        <div className="pt-3">
          <BlockPerson person={conversation.friend} onCancel={() => setBlocking(false)} />
        </div>
      )}

      <div className="relative min-h-0 flex-1">
        {/* Drawn from the foot up, so it opens on the newest message, and earlier ones that load
            in above don't move what you're reading. */}
        <div
          ref={scroller}
          onScroll={(e) => setAway(e.currentTarget.scrollTop < -400)}
          className="-mx-5 flex h-full flex-col-reverse overflow-y-auto overscroll-contain px-5"
          tabIndex={0}
          role="log"
          aria-label={`Messages with ${name}`}
        >
          <div className="mt-auto flex flex-col py-4">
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
                if (row.type === "day") {
                  return (
                    <li key={row.key} className="py-3 text-center text-xs font-medium text-ink-faint" suppressHydrationWarning>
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
                    <li key={row.key} className="px-6 py-2 text-center text-xs text-balance text-ink-muted">
                      {href ? (
                        <Link href={href} className="tap-target underline decoration-line-strong underline-offset-4 hover:text-ink">
                          {words}
                        </Link>
                      ) : (
                        words
                      )}
                    </li>
                  );
                }
                return (
                  <MessageItem
                    key={row.key}
                    message={m}
                    first={row.first}
                    last={row.last}
                    inClub={!!club}
                    isAdmin={isAdmin}
                    canWrite={conversation.writing === "yes"}
                    viewerId={viewerId}
                    filterProfanity={filterProfanity}
                    timeZone={timeZone}
                    books={conversation.books}
                    onReply={setReply}
                    change={change}
                  />
                );
              })}
              {waiting.map((o) => (
                <li key={o.clientId} className="flex flex-col items-end gap-1 pt-3">
                  <p className="max-w-[80%] rounded-2xl bg-accent-soft px-3.5 py-2 text-[15px] leading-relaxed break-words whitespace-pre-line text-ink opacity-70">{o.body}</p>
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
