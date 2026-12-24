/**
 * Arranging club discussion for display. Comments arrive ordered by anchor then time;
 * replies nest under their parent. A reply whose parent the viewer can't see (blocked
 * author, hidden by an admin) is shown at the top level instead of disappearing.
 */

import { percentText, reachPercent } from "./progress";

export interface ThreadComment {
  id: string;
  parent_id: string | null;
  anchor_percent: number;
  created_at: string;
  deleted_at: string | null;
}

export interface Thread<T extends ThreadComment> {
  comment: T;
  replies: T[];
  /** True when this is a reply whose parent isn't visible to the viewer. */
  orphan: boolean;
}

export function buildThreads<T extends ThreadComment>(comments: T[]): Thread<T>[] {
  const byId = new Map(comments.map((c) => [c.id, c]));
  const rootOf = (c: T): T => {
    let current = c;
    const seen = new Set<string>();
    while (current.parent_id && byId.has(current.parent_id) && !seen.has(current.id)) {
      seen.add(current.id);
      current = byId.get(current.parent_id)!;
    }
    return current;
  };

  const threads = new Map<string, Thread<T>>();
  for (const c of comments) {
    const root = rootOf(c);
    if (!threads.has(root.id)) {
      threads.set(root.id, { comment: root, replies: [], orphan: root.parent_id != null });
    }
    if (root.id !== c.id) threads.get(root.id)!.replies.push(c);
  }

  const result = [...threads.values()]
    // A deleted comment only stays as a placeholder while it has replies.
    .filter((t) => !t.comment.deleted_at || t.replies.some((r) => !r.deleted_at));
  for (const t of result) {
    t.replies = t.replies.filter((r) => !r.deleted_at).sort((a, b) => a.created_at.localeCompare(b.created_at));
  }
  return result.sort(
    (a, b) => a.comment.anchor_percent - b.comment.anchor_percent || a.comment.created_at.localeCompare(b.comment.created_at),
  );
}

/** "Up to 34%" or "Ch. 12 · 34%" for a comment's spoiler level. */
export function anchorText(percent: number, label: string | null): string {
  const pct = percent <= 0 ? "Start" : percent >= 100 ? "The end" : percentText(percent);
  return label ? `${label} · ${pct}` : pct;
}

/** The chip on a comment: the chapter it was tagged with when there is one, else the percent. */
export function anchorChip(percent: number, label: string | null): string {
  return label?.trim() || anchorText(percent, null);
}

// ---------------------------------------------------------------------------
// Spoiler level, chapter first
// ---------------------------------------------------------------------------

export interface ChapterSpan {
  index: number;
  title: string;
  startPercent: number;
  endPercent: number;
}

export interface ChapterChoice {
  title: string;
  /** The comment unlocks once a reader has finished this chapter. Rounded up, never early. */
  anchor: number;
  /** The chapter the writer is in right now. */
  current: boolean;
}

/**
 * The chapters a writer can tag a comment with: every chapter they have reached, and for a
 * reply only those from the parent's chapter on (a reply never unlocks before its parent).
 * `selected` is where the picker starts: the writer's own chapter, or the parent's for a reply.
 * Mirrored by DiscussionCopy.chapterChoices in the iPhone app.
 */
export function chapterChoices(
  chapters: ChapterSpan[],
  viewerPercent: number,
  floor = 0,
): { choices: ChapterChoice[]; selected: number } {
  const reached = chapters.filter((c) => c.startPercent <= viewerPercent);
  const currentIndex = reached.length > 0 ? reached[reached.length - 1].index : -1;
  const minAnchor = Math.min(100, Math.ceil(floor));
  const choices = reached
    .map((c) => ({ title: c.title, anchor: reachPercent(c.endPercent), current: c.index === currentIndex && viewerPercent < 100 }))
    .filter((c) => c.anchor >= minAnchor);
  if (choices.length === 0) return { choices, selected: -1 };
  return { choices, selected: floor > 0 ? 0 : choices.length - 1 };
}

// ---------------------------------------------------------------------------
// New markers
// ---------------------------------------------------------------------------

/** What "new" means for this sitting, from visit_discussion(). */
export interface DiscussionNews {
  /** Comments posted after this are new. Null on a first visit with nothing to compare to. */
  newSince: string | null;
  /** Comments anchored past this have been unlocked by the reader's progress since last time. */
  unlockedFrom: number | null;
}

export function isNewComment(
  comment: { author_id: string | null; anchor_percent: number; created_at: string; deleted_at: string | null },
  news: DiscussionNews,
  viewerId: string,
): boolean {
  if (comment.author_id === viewerId || comment.deleted_at) return false;
  if (news.newSince && new Date(comment.created_at).getTime() > new Date(news.newSince).getTime()) return true;
  return news.unlockedFrom != null && comment.anchor_percent > news.unlockedFrom;
}

/** "4 comments unlocked since you were last here", or null when your reading unlocked none. */
export function unlockedMessage(
  comments: { author_id: string | null; anchor_percent: number; created_at: string; deleted_at: string | null }[],
  news: DiscussionNews,
  viewerId: string,
): string | null {
  if (news.unlockedFrom == null) return null;
  const from = news.unlockedFrom;
  const n = comments.filter((c) => c.author_id !== viewerId && !c.deleted_at && c.anchor_percent > from).length;
  if (n === 0) return null;
  return `${n} ${n === 1 ? "comment" : "comments"} unlocked since you were last here`;
}

// ---------------------------------------------------------------------------
// Reactions
// ---------------------------------------------------------------------------

/** The kinds the database accepts (comment_reactions_kind), in display order. */
export const REACTIONS = ["love", "laugh", "same", "wow"] as const;
export type ReactionKind = (typeof REACTIONS)[number];

export const REACTION_LABELS: Record<ReactionKind, string> = {
  love: "Love",
  laugh: "Laugh",
  same: "Same",
  wow: "Wow",
};

export interface ReactionTally {
  kind: ReactionKind;
  count: number;
  mine: boolean;
}

/** One entry per kind, in display order, with how many readers chose it and whether you did. */
export function tallyReactions(reactions: { kind: string; user_id: string }[], viewerId: string): ReactionTally[] {
  return REACTIONS.map((kind) => {
    const of = reactions.filter((r) => r.kind === kind);
    return { kind, count: of.length, mine: of.some((r) => r.user_id === viewerId) };
  });
}

/**
 * Why a comment wasn't posted. The database refuses it (42501) only when the writer isn't in the
 * club anymore, so nothing else asks about that. Mirrors DiscussionCopy.postProblem on iPhone.
 */
export function postProblem(code?: string | null): string {
  return `Couldn't post that. ${code === "42501" ? "Are you still in this club?" : "Try again."}`;
}

/** The website couldn't be reached at all, so the comment never left the page. */
export const POST_OFFLINE = "Couldn't post that. Check your connection and try again.";
