// "Reading now" presence and cheers: shared rules for the website and the iPhone app
// (ios/Aurora/Services/SocialAPI.swift mirrors these).

/** The iPhone reader refreshes presence every couple of minutes while a book is open. */
export const PRESENCE_HEARTBEAT_SECONDS = 120;
/** A heartbeat older than this means they put the book down (or lost signal). */
export const PRESENCE_FRESH_SECONDS = 5 * 60;

export const CHEERS = ["clap", "fire", "party"] as const;
export type Cheer = (typeof CHEERS)[number];

export const CHEER_EMOJI: Record<Cheer, string> = { clap: "👏", fire: "🔥", party: "🎉" };
export const CHEER_LABEL: Record<Cheer, string> = { clap: "Applause", fire: "On fire", party: "Celebrate" };

export function isCheer(value: unknown): value is Cheer {
  return typeof value === "string" && (CHEERS as readonly string[]).includes(value);
}

/** Whether a presence heartbeat is recent enough to show the green ring. */
export function isReadingNow(updatedAt: string | Date, now: Date = new Date()): boolean {
  const t = typeof updatedAt === "string" ? Date.parse(updatedAt) : updatedAt.getTime();
  if (Number.isNaN(t)) return false;
  const age = (now.getTime() - t) / 1000;
  return age >= -60 && age <= PRESENCE_FRESH_SECONDS;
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
