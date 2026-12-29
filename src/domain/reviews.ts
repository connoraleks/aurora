/** Ratings, moods and pace for reviews. Pure TypeScript; mirrors the checks in the reviews migration. */

export const MOODS = [
  "adventurous",
  "challenging",
  "dark",
  "emotional",
  "funny",
  "hopeful",
  "informative",
  "inspiring",
  "lighthearted",
  "mysterious",
  "reflective",
  "relaxing",
  "sad",
  "tense",
] as const;
export type Mood = (typeof MOODS)[number];
export const MAX_MOODS = 5;
/** Once that many are picked, so a tap on another isn't left unanswered. */
export const MOODS_FULL = `That's ${MAX_MOODS}. Take one off to pick another.`;

export const PACES = ["slow", "medium", "fast"] as const;
export type Pace = (typeof PACES)[number];

/** Ratings are stored 1–10 (half stars); shown as 0.5–5. */
export function toStars(rating: number): number {
  return Math.round(rating) / 2;
}

export function formatStars(rating: number): string {
  const stars = toStars(rating);
  return `${Number.isInteger(stars) ? stars : stars.toFixed(1)} ${stars === 1 ? "star" : "stars"}`;
}

/** Average of 1–10 ratings in stars, to one decimal, or null with none. */
export function averageStars(ratings: readonly (number | null)[]): number | null {
  const rated = ratings.filter((r): r is number => r != null);
  if (rated.length === 0) return null;
  return Math.round((rated.reduce((a, b) => a + b, 0) / rated.length / 2) * 10) / 10;
}

/** The moods mentioned most across reviews, most common first. */
export function topMoods(lists: readonly (readonly string[])[], limit = 3): Mood[] {
  const counts = new Map<Mood, number>();
  for (const list of lists) for (const m of list) if ((MOODS as readonly string[]).includes(m)) counts.set(m as Mood, (counts.get(m as Mood) ?? 0) + 1);
  return [...counts.entries()]
    .sort((a, b) => b[1] - a[1] || MOODS.indexOf(a[0]) - MOODS.indexOf(b[0]))
    .slice(0, limit)
    .map(([m]) => m);
}

// ---------------------------------------------------------------------------
// Reviews friends can answer: a finished, rated or reviewed book as one card, with the cheers
// on it and the replies under it. Mirrored in ios/Aurora/Domain/ReviewCard.swift.
// ---------------------------------------------------------------------------

/** The longest reply (the database checks the same). */
export const REVIEW_REPLY_MAX = 1000;

export interface ReviewPerson {
  id: string;
  username: string;
  display_name: string;
  avatar_url: string | null;
}

/** One reader's finished, rated or reviewed copy, as review_feed, book_reviews and review_thread return it. */
export interface ReviewCard {
  /** The copy's id: what a cheer or a reply attaches to. */
  id: string;
  user: ReviewPerson;
  book: { id: string; title: string; authors: string[]; cover_url: string | null };
  status: string;
  rating: number | null;
  review: string | null;
  review_has_spoilers: boolean;
  moods: string[];
  pace: Pace | null;
  finished_on: string | null;
  /** When it last belonged in Activity: the review, or the finish after it. */
  at: string;
  /** A buddy's review, held back until you finish too: no stars, words or replies came with it. */
  waits: boolean;
  /** How far you are in the same book while you read it with the spoiler shield on; null otherwise. */
  my_percent: number | null;
  cheers: { emoji: string; from_user: string }[];
  reply_count: number;
  last_reply: { author_id: string; author_name: string; body: string; created_at: string } | null;
}

export interface ReviewReply {
  id: string;
  author: ReviewPerson;
  body: string;
  created_at: string;
}

export interface ReviewThread {
  review: ReviewCard;
  replies: ReviewReply[];
}

/** What a cheer or a reply is about: their words, their stars, or only that they finished. */
export type ReviewPart = "review" | "rating" | "finish";

export function reviewPart(copy: { review: string | null; rating: number | null }): ReviewPart {
  return copy.review ? "review" : copy.rating != null ? "rating" : "finish";
}

const DAY_MS = 86_400_000;

/**
 * Between the reader's name and the book's title in Activity: "finished" for a book they
 * finished that week (the stars and words sit under it), "reviewed" or "rated" for an older
 * one they came back to.
 */
export function reviewVerb(card: Pick<ReviewCard, "status" | "rating" | "review" | "finished_on" | "at">): "didn't finish" | "finished" | "reviewed" | "rated" {
  if (card.status === "did_not_finish") return "didn't finish";
  const finished = card.finished_on ? Date.parse(card.finished_on) : NaN;
  const fresh = !Number.isNaN(finished) && Math.abs(Date.parse(card.at) - finished) <= 8 * DAY_MS;
  if (card.status === "finished" && fresh) return "finished";
  if (card.review) return "reviewed";
  if (card.rating != null) return "rated";
  return "finished";
}

/** The button under a review: "Reply" until somebody has, then how many did. */
export function replyLabel(count: number): string {
  return count <= 0 ? "Reply" : count === 1 ? "1 reply" : `${count} replies`;
}

/**
 * Over a friend's review while you are partway through the same book. `percent` is already
 * rounded down for display (percentText).
 */
export function reviewShieldText(percent: string, firstName: string, hasWords: boolean): string {
  return hasWords
    ? `You're ${percent} through this one. ${firstName}'s review and its replies wait until you finish.`
    : `You're ${percent} through this one. The replies wait until you finish.`;
}

/** A buddy's review, kept back until you finish too. */
export function reviewWaitsText(firstName: string): string {
  return `You're reading this together. What ${firstName} thought opens when you finish too.`;
}

/** What to say when a reply didn't go up, from the database's error. */
export function replyError(message: string | undefined): string {
  if (message?.includes("review_reply_rate_limit")) return "You've written a lot of replies today. Try again tomorrow.";
  if (message?.includes("review not found")) return "That review isn't there anymore.";
  if (message?.includes("review_replies_body_length")) return `Replies can be ${REVIEW_REPLY_MAX} characters at most.`;
  return "Couldn't post your reply. Try again.";
}

/**
 * Reads what the database handed back as cards, dropping anything that isn't one (a card
 * whose reader or book the caller can't see comes back without them).
 */
export function parseReviewCards(rows: unknown): ReviewCard[] {
  if (!Array.isArray(rows)) return [];
  return rows.flatMap((row) => {
    const c = parseReviewCard(row);
    return c ? [c] : [];
  });
}

export function parseReviewCard(row: unknown): ReviewCard | null {
  if (!row || typeof row !== "object") return null;
  const c = row as Partial<ReviewCard>;
  if (!c.id || !c.user?.id || !c.book?.id || !c.at) return null;
  return {
    ...(c as ReviewCard),
    rating: c.rating == null ? null : Number(c.rating),
    my_percent: c.my_percent == null ? null : Number(c.my_percent),
    moods: c.moods ?? [],
    cheers: c.cheers ?? [],
    reply_count: Number(c.reply_count ?? 0),
    last_reply: c.last_reply ?? null,
    waits: c.waits === true,
  };
}
