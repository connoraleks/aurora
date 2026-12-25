/**
 * Passages: a spot in a club's book that members commented on or reacted to, from the iPhone
 * reader, the audiobook player or the discussion page. The database keeps the spoiler rule
 * (20270325000600_passages.sql); this words and arranges what it returns. The iPhone app has the
 * same in ios/Aurora/Domain/Passages.swift.
 */

import { chapterAt } from "./chapters";
import type { ChapterSpan, Thread, ThreadComment } from "./discussion";
import { percentText, reachPercent, toPercent } from "./progress";

/** The kinds the database accepts (passage_reactions_kind), in display order. */
export const PASSAGE_REACTIONS = [
  { kind: "love", emoji: "❤️", label: "Love" },
  { kind: "laugh", emoji: "😂", label: "Funny" },
  { kind: "wow", emoji: "😮", label: "Wow" },
  { kind: "sad", emoji: "😢", label: "Sad" },
  { kind: "fire", emoji: "🔥", label: "Fire" },
  { kind: "hmm", emoji: "🤔", label: "Hmm" },
  { kind: "cry", emoji: "😭", label: "Sobbing" },
  { kind: "angry", emoji: "😡", label: "Angry" },
  { kind: "scared", emoji: "😱", label: "Scared" },
  { kind: "clap", emoji: "👏", label: "Applause" },
  { kind: "heart_eyes", emoji: "😍", label: "Adore" },
  { kind: "skull", emoji: "💀", label: "Dead" },
  { kind: "eyes", emoji: "👀", label: "Eyes" },
  { kind: "broken", emoji: "💔", label: "Heartbroken" },
  { kind: "party", emoji: "🎉", label: "Celebrate" },
  { kind: "sparkle", emoji: "✨", label: "Beautiful" },
  { kind: "agree", emoji: "💯", label: "Agree" },
] as const;
export type PassageReactionKind = (typeof PASSAGE_REACTIONS)[number]["kind"];
export const PASSAGE_REACTION_KINDS = PASSAGE_REACTIONS.map((r) => r.kind) as [PassageReactionKind, ...PassageReactionKind[]];

export type PassageKind = "text" | "pages" | "chapter" | "audio";

export interface Passage {
  id: string;
  kind: PassageKind;
  /** The words picked, for a `text` passage. */
  quote: string | null;
  /** The chapter it is in (or that it is). */
  label: string | null;
  from_percent: number;
  anchor_percent: number;
  created_at: string;
  comment_count: number;
  reactions: { kind: string; count: number; mine: boolean }[];
}

/** The emoji and name of a reaction, or null for one a newer app added. */
export function passageReaction(kind: string) {
  return PASSAGE_REACTIONS.find((r) => r.kind === kind) ?? null;
}

/** "Page 112", "Pages 108 to 109", in the viewer's own copy (`totalPages`), else a percent. */
export function pagesText(from: number, to: number, totalPages: number | null): string {
  if (!totalPages) return percentText(to);
  const last = Math.max(1, Math.round((to / 100) * totalPages));
  const first = Math.min(last, Math.round((from / 100) * totalPages) + 1);
  return first === last ? `Page ${last}` : `Pages ${first} to ${last}`;
}

/** What a passage with no words to quote is about. */
export function passagePlace(p: Pick<Passage, "kind" | "label" | "from_percent" | "anchor_percent">, totalPages: number | null): string {
  if (p.kind === "chapter" && p.label) return p.label;
  if (p.kind === "audio") return `Heard at ${percentText(p.anchor_percent)}`;
  return pagesText(p.from_percent, p.anchor_percent, totalPages);
}

/** One entry of the discussion: a passage with the threads about it, or a thread on its own. */
export type DiscussionItem<T extends ThreadComment> =
  | { passage: Passage; threads: Thread<T>[] }
  | { passage: null; threads: [Thread<T>] };

/** The discussion in book order, with the threads about one passage kept together under it. */
export function arrangeDiscussion<T extends ThreadComment & { passage_id: string | null }>(threads: Thread<T>[], passages: Passage[]): DiscussionItem<T>[] {
  const about = new Map<string, Thread<T>[]>(passages.map((p) => [p.id, []]));
  const items: { at: number; since: string; item: DiscussionItem<T> }[] = [];
  for (const t of threads) {
    const group = t.comment.passage_id ? about.get(t.comment.passage_id) : undefined;
    if (group) group.push(t);
    else items.push({ at: t.comment.anchor_percent, since: t.comment.created_at, item: { passage: null, threads: [t] } });
  }
  for (const p of passages) {
    const group = about.get(p.id)!.sort((a, b) => a.comment.created_at.localeCompare(b.comment.created_at));
    // A passage whose only comment was deleted has nothing to show.
    if (group.length > 0 || p.reactions.length > 0) items.push({ at: p.anchor_percent, since: p.created_at, item: { passage: p, threads: group } });
  }
  return items.sort((a, b) => a.at - b.at || a.since.localeCompare(b.since)).map((i) => i.item);
}

// ---------------------------------------------------------------------------
// What a new comment is about
// ---------------------------------------------------------------------------

/** Where a comment goes: a passage to mark, or (`book`) the discussion itself at a percent. */
export interface Spot {
  kind: "pages" | "chapter" | "book";
  from: number;
  to: number;
  /** The chapter it is in. */
  label: string | null;
}

export interface AboutChoice {
  key: string;
  label: string;
  /** Null when it needs more from the writer: the pages, or a percent. */
  spot: Spot | null;
}

/** The chapter a place is in, among those given (the ones the reader has reached). */
export function chapterLabel(chapters: ChapterSpan[], percent: number): string | null {
  const chapter = chapterAt(chapters, percent);
  return chapter && percent <= chapter.endPercent ? chapter.title : null;
}

/** Pages of the writer's copy as a spot. The end is where the page's own log would put you. */
export function pagesSpot(first: number, last: number, totalPages: number, chapters: ChapterSpan[]): Spot {
  const from = toPercent({ kind: "page", page: Math.min(first, last) - 1, totalPages });
  const to = toPercent({ kind: "page", page: Math.max(first, last), totalPages });
  return { kind: "pages", from, to, label: chapterLabel(chapters, to) };
}

export function percentSpot(percent: number, chapters: ChapterSpan[]): Spot {
  if (percent <= 0 || percent >= 100) return { kind: "book", from: percent, to: percent, label: null };
  return { kind: "pages", from: percent, to: percent, label: chapterLabel(chapters, percent) };
}

/**
 * What a new comment can be about: where the writer is (first, and picked to start with), pages
 * they name, or a chapter they have reached, latest first.
 */
export function aboutChoices(chapters: ChapterSpan[], viewerPercent: number, totalPages: number | null): AboutChoice[] {
  const page = totalPages ? Math.round((viewerPercent / 100) * totalPages) : 0;
  const here: AboutChoice =
    viewerPercent >= 100
      ? { key: "here", label: "The whole book", spot: percentSpot(100, chapters) }
      : viewerPercent <= 0
        ? { key: "here", label: "The start", spot: percentSpot(0, chapters) }
        : page > 0
          ? { key: "here", label: `Page ${page}, where I am`, spot: { ...pagesSpot(page, page, totalPages!, chapters), to: Math.max(viewerPercent, pagesSpot(page, page, totalPages!, chapters).to) } }
          : { key: "here", label: `${percentText(viewerPercent)}, where I am`, spot: percentSpot(viewerPercent, chapters) };
  return [
    here,
    totalPages ? { key: "pages", label: "A page or pages", spot: null } : { key: "percent", label: "Another place", spot: null },
    ...chapters
      .filter((c) => c.startPercent <= viewerPercent)
      .reverse()
      .map((c) => ({ key: `chapter-${c.index}`, label: c.title, spot: { kind: "chapter" as const, from: c.startPercent, to: c.endPercent, label: c.title } })),
  ];
}

/** When clubmates get to read it. Rounded up, so by the time their app says 41% it has opened. */
export function opensText(spot: Pick<Spot, "kind" | "to">): string {
  if (spot.to <= 0) return "Everyone in the club can read this.";
  if (spot.to >= 100) return "Opens for each person once they finish the book.";
  if (spot.kind === "chapter") return "Opens for each person once they finish this chapter.";
  return `Opens for each person at ${reachPercent(spot.to)}%.`;
}
