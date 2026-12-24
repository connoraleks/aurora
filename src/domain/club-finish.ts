/**
 * A club finish: a picture of a book the club has finished, with everyone's rating as a dot on
 * one line of five stars, how much the club agreed, and what it reads next. This holds its words
 * and where each dot goes; src/lib/share-card.tsx draws it. Mirrored on iPhone in
 * ios/Aurora/Domain/ClubFinish.swift (the words only).
 *
 * The picture leaves the club, so it names nobody: a dot is a rating without its reader. It has
 * only the ratings the person sharing it can see in the app, and never one from a private book.
 */

import type { ClubLook } from "./club-look";
import { averageStars } from "./reviews";

export interface ClubFinishCardData {
  clubName: string;
  title: string;
  author: string | null;
  coverUrl: string | null;
  /** Members' ratings, 1 to 10 (half stars), in no order. */
  ratings: number[];
  /** What the club is on now or has lined up. */
  next: { title: string; status: "current" | "upcoming" } | null;
  look?: ClubLook;
}

/** One rating is only that reader's; the picture is about how a club compares. */
export const CLUB_FINISH_MIN_RATINGS = 2;

export const clubFinishEyebrow = (d: Pick<ClubFinishCardData, "clubName">) => `${d.clubName.trim()} finished`;

/** How much the club agreed, by how far apart its highest and lowest ratings are. */
export function clubFinishVerdict(ratings: readonly number[]): string {
  const apart = (Math.max(...ratings) - Math.min(...ratings)) / 2;
  if (apart === 0) return "We gave it exactly the same.";
  if (apart <= 1) return "We all agreed on this one.";
  if (apart < 3) return "We mostly agreed.";
  return "We couldn't agree on this one.";
}

export const clubFinishAverage = (ratings: readonly number[]) => ({ amount: averageStars(ratings)!.toFixed(1), label: `stars from ${ratings.length} of us` });

export const clubFinishNext = (next: NonNullable<ClubFinishCardData["next"]>) => (next.status === "current" ? "Now reading" : "Next up");

export interface RatingDot {
  /** 1 to 10. */
  rating: number;
  /** Its place in the pile of the same rating, from the line up. */
  level: number;
}

/** The dots, lowest rating first: the same rating piles up. */
export function ratingDots(ratings: readonly number[]): RatingDot[] {
  const piles = new Map<number, number>();
  return [...ratings]
    .sort((a, b) => a - b)
    .map((rating) => {
      const level = piles.get(rating) ?? 0;
      piles.set(rating, level + 1);
      return { rating, level };
    });
}

/** How big a dot can be: as big as asked for unless the tallest pile wouldn't fit. */
export function dotSize(dots: readonly RatingDot[], { most, height }: { most: number; height: number }): number {
  const tallest = Math.max(...dots.map((d) => d.level)) + 1;
  return Math.min(most, Math.floor(height / tallest));
}

export const CLUB_FINISH = {
  /** On its button. */
  label: "Share how we rated it",
  /** Under the picture. */
  note: "Shows the club's name and each rating as a dot, never whose it is. Ratings of private books stay off.",
  alt: "The book your club finished, with everyone's rating as a dot on one line",
} as const;
