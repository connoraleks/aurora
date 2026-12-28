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
