import { percentText } from "./progress";
import { listedShort } from "./words";

// "Reading now" presence and cheers: shared rules for the website and the iPhone app
// (ios/Aurora/Services/SocialAPI.swift mirrors these).

/** The iPhone reader refreshes presence every couple of minutes while a book is open. */
export const PRESENCE_HEARTBEAT_SECONDS = 120;
/** A heartbeat older than this means they put the book down (or lost signal). */
export const PRESENCE_FRESH_SECONDS = 5 * 60;
/**
 * A progress log made outside the reader (widget +, Audible screenshot share, log sheet) counts
 * as reading now for this long. Set by the database (migration 20270223000100).
 */
export const PRESENCE_LOG_FRESH_SECONDS = 15 * 60;

/** Where a presence came from: the reader's heartbeat, or a progress log. */
export type PresenceVia = "reader" | "log";

export const CHEERS = ["clap", "fire", "party"] as const;
export type Cheer = (typeof CHEERS)[number];

export const CHEER_EMOJI: Record<Cheer, string> = { clap: "👏", fire: "🔥", party: "🎉" };
export const CHEER_LABEL: Record<Cheer, string> = { clap: "Applause", fire: "On fire", party: "Celebrate" };

export function isCheer(value: unknown): value is Cheer {
  return typeof value === "string" && (CHEERS as readonly string[]).includes(value);
}

/** Whether a presence is recent enough to show the green ring. */
export function isReadingNow(updatedAt: string | Date, now: Date = new Date(), via: PresenceVia = "reader"): boolean {
  const t = typeof updatedAt === "string" ? Date.parse(updatedAt) : updatedAt.getTime();
  if (Number.isNaN(t)) return false;
  const age = (now.getTime() - t) / 1000;
  return age >= -60 && age <= (via === "log" ? PRESENCE_LOG_FRESH_SECONDS : PRESENCE_FRESH_SECONDS);
}

/** "for 12 min", from when the sitting started. */
export function readingFor(startedAt: string | Date, now: Date = new Date()): string {
  const t = typeof startedAt === "string" ? Date.parse(startedAt) : startedAt.getTime();
  const minutes = Math.max(0, Math.round((now.getTime() - t) / 60000));
  if (minutes < 1) return "just started";
  if (minutes < 60) return `for ${minutes} min`;
  const h = Math.floor(minutes / 60);
  const m = minutes % 60;
  return m === 0 ? `for ${h} h` : `for ${h} h ${m} min`;
}

/** "logged just now", "logged 4m ago": a presence that came from a progress log. */
export function loggedAgo(at: string | Date, now: Date = new Date()): string {
  const t = typeof at === "string" ? Date.parse(at) : at.getTime();
  const minutes = Math.max(0, Math.floor((now.getTime() - t) / 60000));
  return minutes < 1 ? "logged just now" : `logged ${minutes}m ago`;
}

/** Under a "reading now" name: "for 12 min" from the reader, "logged 4m ago" from a log. */
export function presenceCaption(
  row: { via?: PresenceVia | null; started_at: string; updated_at: string },
  now: Date = new Date(),
): string {
  return row.via === "log" ? loggedAgo(row.updated_at, now) : readingFor(row.started_at, now);
}

export interface CheerRow {
  emoji: string;
  from_user: string;
}

export interface CheerCount {
  cheer: Cheer;
  count: number;
  mine: boolean;
}

/** One entry per cheer kind, in display order, with how many and whether the viewer gave it. */
export function tallyCheers(rows: readonly CheerRow[], viewerId: string | null): CheerCount[] {
  return CHEERS.map((cheer) => {
    const these = rows.filter((r) => r.emoji === cheer);
    return { cheer, count: these.length, mine: viewerId != null && these.some((r) => r.from_user === viewerId) };
  });
}

/** A cheer someone gave you, as much of it as grouping needs. */
export interface ReceivedCheer {
  emoji: string;
  created_at: string;
  from: { id: string } | null;
  /** The progress log cheered (its id), the achievement, the finished or reviewed copy, or the shelf. */
  event: { id: number | string } | null;
  achievement: { id: number | string } | null;
  copy?: { id: string } | null;
  shelf?: { id: string } | null;
}

export interface CheerGroup<C extends ReceivedCheer> {
  /** The progress log, achievement, review or shelf cheered: "e:<id>", "a:<id>", "r:<id>" or "s:<id>". */
  key: string;
  /** The newest cheer in the group, which says what was cheered. */
  latest: C;
  /** Everyone who cheered it, newest first, each once. */
  people: NonNullable<C["from"]>[];
  /** The kinds given, in display order. */
  emojis: Cheer[];
}

/**
 * Cheers you received, one group per thing cheered (a progress log, an achievement, a review or a shelf), newest
 * first: "Gavin and Ana cheered your progress in Dune" once instead of a line per person.
 * Rows in Social's Friend activity on the website and the iPhone app (CheerHistory).
 */
export function groupCheers<C extends ReceivedCheer>(cheers: readonly C[]): CheerGroup<C>[] {
  type Person = NonNullable<C["from"]>;
  const groups = new Map<string, { latest: C; people: Person[]; kinds: Set<Cheer> }>();
  const sorted = [...cheers].sort((a, b) => b.created_at.localeCompare(a.created_at));
  for (const c of sorted) {
    const from = c.from as Person | null;
    if (!from || !isCheer(c.emoji)) continue;
    const key = c.event ? `e:${c.event.id}` : c.achievement ? `a:${c.achievement.id}` : c.copy ? `r:${c.copy.id}` : c.shelf ? `s:${c.shelf.id}` : null;
    if (!key) continue;
    const group = groups.get(key) ?? { latest: c, people: [], kinds: new Set<Cheer>() };
    if (!group.people.some((p) => p.id === from.id)) group.people.push(from);
    group.kinds.add(c.emoji);
    groups.set(key, group);
  }
  return [...groups].map(([key, g]) => ({
    key,
    latest: g.latest,
    people: g.people,
    emojis: CHEERS.filter((k) => g.kinds.has(k)),
  }));
}

/**
 * Where you were in the book when they cheered: "at 75%". Nothing for a finish (the row
 * already says "your finish of") or a stamp. Mirrors CheerHistory.place in the iPhone app.
 */
export function cheerPlace(latest: { event?: { percent: number; book: unknown } | null }): string | null {
  const event = latest.event;
  if (!event || !event.book || event.percent >= 100) return null;
  return `at ${percentText(event.percent)}`;
}

/** "Gavin", "Gavin and Ana", "Gavin, Ana and Leo", "Gavin, Ana and 3 others". */
export function cheerNames(names: readonly string[]): string {
  return listedShort(names, { rest: "others" });
}
