"use client";

import { useEffect, useRef } from "react";
import {
  TELEMETRYDECK_URL,
  USAGE_CONTEXT_COOKIE,
  USAGE_SCREENS_SEEN,
  USAGE_STATS_OPT_OUT,
  USAGE_THEMES,
  buildSignal,
  countScreenOnce,
  encodeUsageContext,
  fromList,
  layoutForWidth,
  screenName,
  type AccountAge,
  type PayloadArgs,
  type ScreenName,
  type UsageContext,
  type UsageEvent,
  type UsagePayloads,
} from "@/domain/usage-stats";

/**
 * Usage stats sent from the browser: screens, and the few things only the browser sees (a
 * store link followed, a search that found nothing, an error on screen). What's sent and why
 * is in src/domain/usage-stats.ts. `<UsageStats>` in the signed-in layout sets this up;
 * until it has, or when stats are off, every call here does nothing.
 */
export interface UsageConfig {
  appId: string;
  clientUser: string;
  testMode: boolean;
  version: string;
  accountAge: AccountAge;
}

let config: UsageConfig | null = null;
/** Signals asked for before the layout's effect ran (a child's effect runs first). */
let waiting: (() => void)[] = [];

export function configureUsage(next: UsageConfig | null) {
  config = next;
  const queued = waiting;
  waiting = [];
  if (next) for (const send of queued) send();
}

/** One id per browser tab, so TelemetryDeck can tell visits apart. Not tied to the person. */
function sessionId(): string {
  const key = "aurora-usage-session";
  let id = sessionStorage.getItem(key);
  if (!id) {
    id = crypto.randomUUID();
    sessionStorage.setItem(key, id);
  }
  return id;
}

export function usageContext(accountAge: AccountAge): UsageContext {
  return {
    layout: layoutForWidth(window.innerWidth),
    theme: fromList(USAGE_THEMES, document.documentElement.dataset.theme, "night"),
    accountAge,
  };
}

/** Lets server actions send the same details: a small cookie holding three fixed words. */
export function storeUsageContext(context: UsageContext) {
  const value = encodeUsageContext(context);
  if (document.cookie.split("; ").includes(`${USAGE_CONTEXT_COOKIE}=${value}`)) return;
  document.cookie = `${USAGE_CONTEXT_COOKIE}=${value}; path=/; max-age=31536000; samesite=lax`;
}

/** Mirrors the account's switch into the cookie the server reads. */
export function storeUsageOptOut(off: boolean) {
  document.cookie = off
    ? `${USAGE_STATS_OPT_OUT}=off; path=/; max-age=31536000; samesite=lax`
    : `${USAGE_STATS_OPT_OUT}=; path=/; max-age=0; samesite=lax`;
}

const SWITCH_MOVED = "aurora-usage-switch-moved";

/**
 * Before the switch was saved on the account it lived in this browser's cookie alone. True
 * when this browser had it off and the account hasn't been told: the caller then saves that
 * to the account (and calls `switchMoved`) instead of letting the account switch it back on.
 */
export function deviceOptOutToCarryOver(accountOff: boolean): boolean {
  try {
    if (localStorage.getItem(SWITCH_MOVED)) return false;
    if (!accountOff && document.cookie.split("; ").includes(`${USAGE_STATS_OPT_OUT}=off`)) return true;
    localStorage.setItem(SWITCH_MOVED, "1");
  } catch {
    // No storage: nothing to carry over.
  }
  return false;
}

export function switchMoved() {
  try {
    localStorage.setItem(SWITCH_MOVED, "1");
  } catch {
    // Asked again next visit.
  }
}

export function currentScreen(): ScreenName {
  return screenName(window.location.pathname);
}

function post<E extends UsageEvent>(type: E, payload: UsagePayloads[E] | undefined) {
  if (!config) return;
  try {
    const signal = buildSignal({
      appID: config.appId,
      clientUser: config.clientUser,
      sessionID: sessionId(),
      type,
      platform: "web",
      appVersion: config.version,
      context: usageContext(config.accountAge),
      testMode: config.testMode,
      payload,
    });
    fetch(TELEMETRYDECK_URL, {
      method: "POST",
      headers: { "Content-Type": "application/json; charset=utf-8" },
      body: JSON.stringify([signal]),
      keepalive: true,
    }).catch(() => {});
  } catch {
    // Stats are best-effort: private browsing without storage, say.
  }
}

/** Count something that happened in the browser. */
export function trackClient<E extends UsageEvent>(type: E, ...payload: PayloadArgs<E>) {
  const send = () => post(type, payload[0] as UsagePayloads[E] | undefined);
  if (config) send();
  else if (waiting.length < 20) waiting.push(send);
}

/** Count this screen, the first time today (see countScreenOnce). */
export function trackScreen(name: ScreenName) {
  if (!config) return;
  try {
    const day = new Date().toLocaleDateString("en-CA");
    const { send, next } = countScreenOnce(localStorage.getItem(USAGE_SCREENS_SEEN), name, day, config.clientUser.slice(0, 12));
    if (!send) return;
    localStorage.setItem(USAGE_SCREENS_SEEN, next);
  } catch {
    return;
  }
  post("Screen.viewed", { "Screen.name": name });
}

/**
 * Counts a search that came up empty: once per visit to the search screen, and only after the
 * empty answer has stood for two seconds, so half-typed words don't count. The words are never sent.
 */
export function useNoResultsSignal(kind: UsagePayloads["Search.noResults"]["Search.kind"], empty: boolean) {
  const sent = useRef(false);
  useEffect(() => {
    if (!empty || sent.current) return;
    const timer = setTimeout(() => {
      sent.current = true;
      trackClient("Search.noResults", { "Search.kind": kind });
    }, 2000);
    return () => clearTimeout(timer);
  }, [kind, empty]);
}
