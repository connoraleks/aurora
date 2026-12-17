/**
 * Club superlatives: a few friendly titles a club hands out for its last 90 days. Off until
 * the owner or an admin switches them on (clubs.superlatives). The database works out who
 * holds each title (public.club_superlatives): only firsts, a real lead, at most two members
 * sharing one, and never a title for doing least. This file names the titles and says why
 * someone holds one. The iPhone app mirrors it (ios/Aurora/Domain/ClubSuperlatives.swift).
 */

export const SUPERLATIVE_KEYS = ["talker", "regular", "finisher", "page_turner", "tastemaker"] as const;
export type SuperlativeKey = (typeof SUPERLATIVE_KEYS)[number];

/** How far back the titles look. */
export const SUPERLATIVE_DAYS = 90;
/** A club hands out titles once it has this many members. */
export const SUPERLATIVE_MEMBERS = 3;

export const SUPERLATIVE_TITLES: Record<SuperlativeKey, string> = {
  talker: "Conversation starter",
  regular: "Meeting regular",
  finisher: "Sees books through",
  page_turner: "Page turner",
  tastemaker: "Tastemaker",
};

export interface Superlative {
  key: SuperlativeKey;
  amount: number;
  /** One member, or two who share the title. */
  holders: string[];
}

export interface ClubSuperlatives {
  enabled: boolean;
  /** The viewer is the owner or an admin. */
  canEdit: boolean;
  members: number;
  titles: Superlative[];
}

export const NO_SUPERLATIVES: ClubSuperlatives = { enabled: false, canEdit: false, members: 0, titles: [] };

function isKey(value: unknown): value is SuperlativeKey {
  return typeof value === "string" && (SUPERLATIVE_KEYS as readonly string[]).includes(value);
}

/** What the database answered, with anything this app doesn't know left out. */
export function parseClubSuperlatives(raw: unknown): ClubSuperlatives {
  if (!raw || typeof raw !== "object") return NO_SUPERLATIVES;
  const row = raw as { enabled?: unknown; can_edit?: unknown; members?: unknown; titles?: unknown };
  const titles: Superlative[] = [];
  for (const entry of Array.isArray(row.titles) ? row.titles : []) {
    if (!entry || typeof entry !== "object") continue;
    const { key, amount, holders } = entry as { key?: unknown; amount?: unknown; holders?: unknown };
    const count = Number(amount);
    const who = Array.isArray(holders) ? holders.filter((h): h is string => typeof h === "string").slice(0, 2) : [];
    if (!isKey(key) || !Number.isFinite(count) || count <= 0 || who.length === 0) continue;
    if (titles.some((t) => t.key === key)) continue;
    titles.push({ key, amount: Math.floor(count), holders: who });
  }
  // Always in the app's own order, whatever order they came in.
  titles.sort((a, b) => SUPERLATIVE_KEYS.indexOf(a.key) - SUPERLATIVE_KEYS.indexOf(b.key));
  const members = Number(row.members);
  return {
    enabled: row.enabled === true,
    canEdit: row.can_edit === true,
    members: Number.isFinite(members) && members > 0 ? Math.floor(members) : 0,
    titles,
  };
}

const plural = (n: number, one: string, many: string) => `${n.toLocaleString("en-US")} ${n === 1 ? one : many}`;

/** Why someone holds a title: "12 comments", or "12 comments each" when two share it. */
export function superlativeReason(title: Superlative): string {
  const n = title.amount;
  const line =
    title.key === "talker"
      ? plural(n, "comment", "comments")
      : title.key === "regular"
        ? `Going to ${plural(n, "meeting", "meetings")}`
        : title.key === "finisher"
          ? `Finished ${plural(n, "club book", "club books")}`
          : title.key === "page_turner"
            ? `Read ${plural(n, "page", "pages")}`
            : plural(n, "pick the club voted in", "picks the club voted in");
  return title.holders.length > 1 ? `${line} each` : line;
}

/** "Ana", or "Ana and Ben" for a shared title. */
export function holderNames(names: string[]): string {
  return names.length > 1 ? `${names[0]} and ${names[1]}` : (names[0] ?? "");
}

/** What the card says when there are no titles to show, or null when there are. */
export function superlativesNote(state: ClubSuperlatives): string | null {
  if (state.titles.length > 0) return null;
  if (state.members < SUPERLATIVE_MEMBERS) return `Titles start once the club has ${SUPERLATIVE_MEMBERS} members.`;
  return "No titles yet. They show up as the club talks, meets and reads.";
}
