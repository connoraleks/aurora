import { loggedAgo, readingFor } from "@/domain/social";
import { percentText } from "./progress";

/**
 * What a friend is up to, for the Friends bar and the friends list: reading right now, or the
 * last progress they logged. Same rules as FriendStatus in the iPhone app.
 */
export interface FriendStatus<B extends { title: string } = { title: string }> {
  /**
   * A book open in the app right now, or one they logged in the last few minutes
   * (loggedAt set: the widget, an Audible screenshot, the log sheet).
   */
  reading: { book: B; startedAt: string; loggedAt?: string | null } | null;
  /** Their newest progress, when you can see any. */
  latest: { book: B; percent: number; at: string } | null;
  /** When they last had the app or website open (or cheered, commented...), when you may see it. */
  activeAt?: string | null;
}

const NONE: FriendStatus<never> = { reading: null, latest: null, activeAt: null };

/**
 * One status per friend from who is reading now and the recent activity (any order).
 * Friends with neither are left out; statusOf() answers for them.
 */
export function friendStatuses<B extends { title: string }>(
  reading: { userId: string; book: B; startedAt: string; loggedAt?: string | null }[],
  activity: { userId: string; book: B; percent: number; at: string }[],
  active: { userId: string; at: string }[] = [],
): Map<string, FriendStatus<B>> {
  const map = new Map<string, FriendStatus<B>>();
  const entry = (id: string) => {
    let s = map.get(id);
    if (!s) map.set(id, (s = { reading: null, latest: null, activeAt: null }));
    return s;
  };
  for (const r of reading) {
    const s = entry(r.userId);
    if (!s.reading || r.startedAt > s.reading.startedAt) s.reading = { book: r.book, startedAt: r.startedAt, loggedAt: r.loggedAt ?? null };
  }
  for (const a of activity) {
    const s = entry(a.userId);
    if (!s.latest || a.at > s.latest.at) s.latest = { book: a.book, percent: a.percent, at: a.at };
  }
  for (const a of active) {
    const s = entry(a.userId);
    if (!s.activeAt || a.at > s.activeAt) s.activeAt = a.at;
  }
  return map;
}

export function statusOf<B extends { title: string }>(statuses: Map<string, FriendStatus<B>>, id: string): FriendStatus<B> {
  return statuses.get(id) ?? NONE;
}

/** How long ago, short enough for a chip: "now", "12m", "2h", "3d", "5w", "1y". */
export function shortAgo(at: string | Date, now: Date = new Date()): string {
  const t = typeof at === "string" ? Date.parse(at) : at.getTime();
  const minutes = Math.max(0, Math.floor((now.getTime() - t) / 60000));
  if (minutes < 1) return "now";
  if (minutes < 60) return `${minutes}m`;
  const hours = Math.floor(minutes / 60);
  if (hours < 24) return `${hours}h`;
  const days = Math.floor(hours / 24);
  if (days < 7) return `${days}d`;
  if (days < 365) return `${Math.floor(days / 7)}w`;
  return `${Math.floor(days / 365)}y`;
}

/** "18 min", "1 h 5 min", "just started": how long a book has been open. */
export function readingTime(startedAt: string | Date, now: Date = new Date()): string {
  return readingFor(startedAt, now).replace(/^for /, "");
}

/** How a "reading now" shows beside a name: "18 min" in the reader, "4m ago" from a log. */
function readingCaption(reading: NonNullable<FriendStatus["reading"]>, now: Date): string {
  if (reading.loggedAt) return loggedAgo(reading.loggedAt, now).replace(/^logged /, "");
  return readingTime(reading.startedAt, now);
}

/** When they were last around: the newer of their last progress and their last time in the app. */
export function lastSeenAt(status: FriendStatus): string | null {
  const a = status.latest?.at ?? null;
  const b = status.activeAt ?? null;
  if (!a || !b) return a ?? b;
  return Date.parse(b) > Date.parse(a) ? b : a;
}

/** Under a friend's photo in the Friends bar: "18 min" while reading, else "2h ago" (last seen). */
export function chipCaption(status: FriendStatus, now: Date = new Date()): string | null {
  if (status.reading) return readingCaption(status.reading, now);
  const at = lastSeenAt(status);
  if (!at) return null;
  const ago = shortAgo(at, now);
  return ago === "now" ? "just now" : `${ago} ago`;
}

/**
 * A friend's row in the list: "The Salt Road · 18 min" while reading, else
 * "62% through The Salt Road · 2h" or "Finished The Salt Road · 1d", or "Active 3h ago" with
 * no progress to show. Null when there is nothing to say (the row shows their @username
 * instead). Percents round down.
 */
export function statusLine(status: FriendStatus, now: Date = new Date()): string | null {
  if (status.reading) return `${status.reading.book.title} · ${readingCaption(status.reading, now)}`;
  const latest = status.latest;
  if (!latest) {
    if (!status.activeAt) return null;
    const ago = shortAgo(status.activeAt, now);
    return ago === "now" ? "Active just now" : `Active ${ago} ago`;
  }
  const ago = shortAgo(latest.at, now);
  return latest.percent >= 100
    ? `Finished ${latest.book.title} · ${ago}`
    : `${percentText(latest.percent)} through ${latest.book.title} · ${ago}`;
}

/**
 * Friends in the order the bar and the list show them: reading now first (whoever opened a
 * book last leads), then whoever was around last (progress or time in the app), then everyone
 * else by name.
 */
export function orderFriends<P extends { id: string; display_name: string }>(friends: P[], statuses: Map<string, FriendStatus>): P[] {
  const rank = (s: FriendStatus) => (s.reading ? 0 : lastSeenAt(s) ? 1 : 2);
  return [...friends].sort((a, b) => {
    const sa = statusOf(statuses, a.id);
    const sb = statusOf(statuses, b.id);
    if (rank(sa) !== rank(sb)) return rank(sa) - rank(sb);
    if (sa.reading && sb.reading && sa.reading.startedAt !== sb.reading.startedAt) return sb.reading.startedAt.localeCompare(sa.reading.startedAt);
    if (!sa.reading) {
      const ta = Date.parse(lastSeenAt(sa) ?? "");
      const tb = Date.parse(lastSeenAt(sb) ?? "");
      if (ta !== tb && !Number.isNaN(ta) && !Number.isNaN(tb)) return tb - ta;
    }
    return a.display_name.localeCompare(b.display_name);
  });
}

/** Friends whose name or @username matches what was typed (two letters or more). */
export function matchFriends<P extends { username: string; display_name: string }>(friends: P[], query: string): P[] {
  const q = query.trim().toLowerCase().replace(/^@/, "");
  if (q.length < 2) return [];
  return friends.filter((f) => f.display_name.toLowerCase().includes(q) || f.username.toLowerCase().startsWith(q.replace(/ /g, "_")));
}
