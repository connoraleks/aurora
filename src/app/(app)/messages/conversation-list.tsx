"use client";

import Link from "next/link";
import { useCallback, useEffect, useRef, useState } from "react";
import { CountBadge } from "@/components/notification-badges";
import { Alert } from "@/components/ui/alert";
import { Avatar } from "@/components/ui/avatar";
import { BookCover } from "@/components/ui/book-cover";
import { Button, ButtonLink } from "@/components/ui/button";
import { Card } from "@/components/ui/card";
import { EmptyState } from "@/components/ui/empty-state";
import { Input } from "@/components/ui/field";
import { CONVERSATION_PAGE, conversationName, conversationPreview, type Conversation } from "@/domain/chat";
import { shortAge } from "@/domain/notifications";
import { cn } from "@/lib/cn";
import { browserClient } from "@/lib/supabase/lazy-client";
import { useInboxNews } from "./inbox";

const SEARCH_PAUSE_MS = 250;

/** What a conversation is drawn with: the friend's photo, or the book the club is reading. */
export function ConversationPicture({ conversation }: { conversation: Conversation }) {
  const book = conversation.club?.book;
  return (
    <span className="grid w-10 shrink-0 place-items-center">
      {book ? (
        <BookCover title={book.title} authors={book.authors} src={book.cover_url} className="w-8" />
      ) : (
        <Avatar name={conversationName(conversation)} src={conversation.friend?.avatar_url} />
      )}
    </span>
  );
}

/** The Messages list: searchable by name, thirty at a time, and current while it's open. */
export function ConversationList({
  initial,
  viewerId,
  filterProfanity,
  timeZone,
}: {
  initial: Conversation[];
  viewerId: string;
  filterProfanity: boolean;
  timeZone: string;
}) {
  const [query, setQuery] = useState("");
  const [rows, setRows] = useState(initial);
  const [more, setMore] = useState(initial.length >= CONVERSATION_PAGE);
  const [loadingMore, setLoadingMore] = useState(false);
  const [failed, setFailed] = useState(false);
  // Only the newest request may fill the list: an older, slower search must not land on top.
  const asked = useRef(0);

  const load = useCallback(async (search: string, before: string | null, limit: number) => {
    const mine = ++asked.current;
    const supabase = await browserClient().catch(() => null);
    const result = await supabase?.rpc("my_conversations", { p_search: search.trim() || null, p_before: before, p_limit: limit });
    if (mine !== asked.current) return;
    setFailed(!result || !!result.error);
    if (!result || result.error) return;
    const page = (result.data ?? []) as Conversation[];
    setMore(page.length >= limit);
    setRows((have) => (before ? [...have, ...page.filter((c) => !have.some((h) => h.id === c.id))] : page));
  }, []);

  // As many as are on screen, so a refresh never shortens the list under your thumb.
  useInboxNews(() => void load(query, null, Math.min(100, Math.max(CONVERSATION_PAGE, rows.length))));

  const searched = useRef("");
  useEffect(() => {
    if (query === searched.current) return;
    const timer = window.setTimeout(() => {
      searched.current = query;
      void load(query, null, CONVERSATION_PAGE);
    }, SEARCH_PAUSE_MS);
    return () => window.clearTimeout(timer);
  }, [query, load]);

  if (initial.length === 0 && rows.length === 0 && !query) {
    return (
      <EmptyState title="No messages yet" action={<ButtonLink href="/messages/new" size="sm">Message a friend</ButtonLink>}>
        Write to a friend, or join a club and its chat shows up here.
      </EmptyState>
    );
  }

  return (
    <>
      <Input
        type="search"
        value={query}
        onChange={(e) => setQuery(e.target.value)}
        placeholder="Search friends and clubs"
        aria-label="Search your messages by friend or club"
        autoComplete="off"
      />
      {failed && <Alert tone="danger">Couldn&apos;t load your messages. Check your connection.</Alert>}
      {rows.length === 0 ? (
        <EmptyState title="Nobody by that name" action={<ButtonLink href="/messages/new" size="sm">New message</ButtonLink>}>
          You haven&apos;t written with them yet.
        </EmptyState>
      ) : (
        <Card className="overflow-hidden">
          <ul className="flex flex-col divide-y divide-line">
            {rows.map((c) => {
              const unread = c.unread > 0;
              return (
                <li key={c.id}>
                  <Link href={`/messages/${c.id}`} className="flex min-h-16 items-center gap-3 px-card py-3 hover:bg-surface-sunken focus-visible:-outline-offset-2">
                    <ConversationPicture conversation={c} />
                    <span className="flex min-w-0 flex-1 flex-col">
                      <span className="flex items-baseline gap-2">
                        <span className={cn("min-w-0 flex-1 truncate text-[15px] text-ink", unread ? "font-semibold" : "font-medium")}>{conversationName(c)}</span>
                        {c.last && (
                          <time dateTime={c.last.created_at} className="shrink-0 text-xs text-ink-faint" suppressHydrationWarning>
                            {shortAge(c.last.created_at)}
                          </time>
                        )}
                      </span>
                      <span className="flex items-center gap-2">
                        <span className={cn("min-w-0 flex-1 truncate text-sm", unread && !c.muted ? "text-ink" : "text-ink-muted")}>
                          {conversationPreview(c, viewerId, filterProfanity, timeZone)}
                        </span>
                        {c.muted && <span className="shrink-0 text-xs text-ink-faint">Muted</span>}
                        {unread && !c.muted && (
                          <>
                            <CountBadge count={c.unread} />
                            <span className="sr-only">new</span>
                          </>
                        )}
                      </span>
                    </span>
                  </Link>
                </li>
              );
            })}
          </ul>
        </Card>
      )}
      {more && rows.length > 0 && (
        <Button
          variant="secondary"
          size="sm"
          className="self-center"
          disabled={loadingMore}
          onClick={async () => {
            setLoadingMore(true);
            await load(query, rows.at(-1)!.at, CONVERSATION_PAGE);
            setLoadingMore(false);
          }}
        >
          {loadingMore ? "Loading…" : "Show more"}
        </Button>
      )}
    </>
  );
}
