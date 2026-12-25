"use client";

import type { RealtimeChannel, SupabaseClient } from "@supabase/supabase-js";
import { createContext, useContext, useEffect, useRef, useState, type ReactNode } from "react";
import { CHAT_POLL_MS } from "@/domain/chat";
import { browserClient } from "@/lib/supabase/lazy-client";

/** Told which conversation has something new, or null when anything may have. */
type Listener = (conversation: string | null) => void;

const InboxContext = createContext<Set<Listener> | null>(null);

/**
 * The live signal for every Messages page: one private channel per reader, open only while a
 * Messages page is in front. It says that a conversation has something new, never what: the
 * page then asks the database, which decides what this reader may see. While the signal isn't
 * connected the pages ask every 30 seconds instead.
 */
export function Inbox({ viewerId, children }: { viewerId: string; children: ReactNode }) {
  const [listeners] = useState(() => new Set<Listener>());

  useEffect(() => {
    let supabase: SupabaseClient | null = null;
    let channel: RealtimeChannel | null = null;
    let live = false;
    // Goes up with every connect and disconnect, so a connection that took a while to open
    // doesn't stay open after the page went away.
    let turn = 0;
    const tell = (conversation: string | null) => listeners.forEach((listener) => listener(conversation));

    const connect = async () => {
      const mine = ++turn;
      supabase ??= await browserClient().catch(() => null);
      if (!supabase || mine !== turn) return;
      await supabase.realtime.setAuth().catch(() => {});
      if (mine !== turn) return;
      channel = supabase
        .channel(`inbox:${viewerId}`, { config: { private: true } })
        .on("broadcast", { event: "chat" }, ({ payload }) => tell(typeof payload?.conversation === "string" ? payload.conversation : null))
        .subscribe((status) => {
          if (mine !== turn) return;
          const joined = status === "SUBSCRIBED";
          // Whatever came in while it was opening.
          if (joined && !live) tell(null);
          live = joined;
        });
    };
    const disconnect = () => {
      turn++;
      live = false;
      if (channel) void supabase?.removeChannel(channel);
      channel = null;
    };
    const onVisible = () => {
      disconnect();
      if (document.visibilityState !== "visible") return;
      tell(null);
      void connect();
    };

    if (document.visibilityState === "visible") void connect();
    const timer = window.setInterval(() => {
      if (!live && document.visibilityState === "visible") tell(null);
    }, CHAT_POLL_MS);
    document.addEventListener("visibilitychange", onVisible);
    return () => {
      disconnect();
      window.clearInterval(timer);
      document.removeEventListener("visibilitychange", onVisible);
    };
  }, [viewerId, listeners]);

  return <InboxContext.Provider value={listeners}>{children}</InboxContext.Provider>;
}

/** Calls back when a conversation has something new, until the component goes away. */
export function useInboxNews(onNews: Listener) {
  const listeners = useContext(InboxContext);
  const latest = useRef(onNews);
  useEffect(() => {
    latest.current = onNews;
  });
  useEffect(() => {
    if (!listeners) return;
    const listener: Listener = (conversation) => latest.current(conversation);
    listeners.add(listener);
    return () => void listeners.delete(listener);
  }, [listeners]);
}
