"use client";

import { useEffect, useRef } from "react";
import { localToday } from "@/domain/days";
import {
  TELEMETRYDECK_URL,
  USAGE_OFF_ON_ACCOUNT,
  USAGE_OFF_ON_DEVICE,
  USAGE_STATS_OPT_OUT,
  USAGE_THEMES,
  buildSignal,
  countScreenOnce,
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
 *
 * Nothing here is saved in the browser: the visit id and the list of screens already counted
 * live in memory and go when the page does. The one cookie is the reader's own "off" switch.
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

/**
 * One id per page load, so TelemetryDeck can tell visits apart. Not tied to the person, and
 * kept in memory only: nothing is written to the device for stats (no cookie, no storage),
 * which is what EU cookie rules ask of anything a site doesn't strictly need.
 */
let visitId: string | null = null;
function sessionId(): string {
  visitId ??= crypto.randomUUID();
  return visitId;
}

/** What the browser can see for itself: read each time, never saved. */
function usageContext(accountAge: AccountAge): UsageContext {
  return {
    layout: layoutForWidth(window.innerWidth),
    theme: fromList(USAGE_THEMES, document.documentElement.dataset.theme, "night"),
    accountAge,
  };
}

const hasCookie = (value: string) => document.cookie.split("; ").includes(`${USAGE_STATS_OPT_OUT}=${value}`);

/**
 * Copies the account's switch into the cookie the server reads: there while stats are off,
 * gone while they are on. Written only when it would change.
 */
export function storeUsageOptOut(off: boolean) {
  if (off) {
    if (hasCookie(USAGE_OFF_ON_ACCOUNT)) return;
    document.cookie = `${USAGE_STATS_OPT_OUT}=${USAGE_OFF_ON_ACCOUNT}; path=/; max-age=31536000; samesite=lax`;
  } else if (hasCookie(USAGE_OFF_ON_ACCOUNT) || hasCookie(USAGE_OFF_ON_DEVICE)) {
    document.cookie = `${USAGE_STATS_OPT_OUT}=; path=/; max-age=0; samesite=lax`;
  }
}

/**
 * Before the switch was saved on the account it lived in this browser's cookie alone, with
 * the value "off". True when this browser still holds that older choice and the account
 * hasn't been told: the caller then saves it to the account instead of letting the account
 * switch stats back on. Once the account says off, `storeUsageOptOut` rewrites the cookie as
 * a copy of the account, so the older value is only ever carried over once.
 */
export function deviceOptOutToCarryOver(accountOff: boolean): boolean {
  return !accountOff && hasCookie(USAGE_OFF_ON_DEVICE);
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
    // Stats are best-effort.
  }
}

/** Count something that happened in the browser. */
export function trackClient<E extends UsageEvent>(type: E, ...payload: PayloadArgs<E>) {
  const send = () => post(type, payload[0] as UsagePayloads[E] | undefined);
  if (config) send();
  else if (waiting.length < 20) waiting.push(send);
}

/** The screens already counted today in this visit (see countScreenOnce). Memory only. */
let screensSeen: string | null = null;

/** Count this screen, the first time it is opened in this visit (and again on a new day). */
export function trackScreen(name: ScreenName) {
  if (!config) return;
  const day = localToday();
  const { send, next } = countScreenOnce(screensSeen, name, day, config.clientUser.slice(0, 12));
  if (!send) return;
  screensSeen = next;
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
