// Club race line and leaderboard: shared rules for the website and the iPhone app
// (ios/Aurora/Clubs/RaceViews.swift mirrors these).

import { wholePercent } from "./progress";

export interface RaceRow {
  user_id: string;
  percent: number;
  week_ago_percent: number;
  finished: boolean;
}

/** Clubmates who moved from behind you to ahead of you in the last week. */
export function passedYou(rows: readonly RaceRow[], viewerId: string | null): string[] {
  const me = rows.find((r) => r.user_id === viewerId);
  if (!me || me.finished || me.percent <= 0 || me.percent >= 100) return [];
  return rows
    .filter((r) => r.user_id !== viewerId && r.percent > me.percent && r.week_ago_percent < me.percent)
    .sort((a, b) => b.percent - a.percent)
    .map((r) => r.user_id);
}

export interface RaceSpot {
  /** One person's photo, or several people standing behind one "+4". */
  user_ids: string[];
  /** 0–100, their real place in the book. */
  position: number;
}

/** This many at the same place all get a photo; more than that and only the first three do. */
const TOGETHER = 4;

/**
 * Who stands on the line, furthest ahead first. Nobody is drawn on top of anybody: `raceLeft`
 * keeps the photos apart. When a crowd is at the same place (all the finishers of a big club),
 * three of them show and the rest are one "+4". You come first among people at your place.
 */
export function raceSpots(rows: readonly RaceRow[], viewerId: string | null): RaceSpot[] {
  const sorted = rows
    .map((r) => ({ user_id: r.user_id, position: r.finished ? 100 : Math.min(100, Math.max(0, r.percent)) }))
    .sort((a, b) => b.position - a.position);
  const spots: RaceSpot[] = [];
  for (let i = 0; i < sorted.length; ) {
    const place = wholePercent(sorted[i].position);
    const here = sorted.slice(i).filter((r) => wholePercent(r.position) === place);
    i += here.length;
    here.sort((a, b) => Number(b.user_id === viewerId) - Number(a.user_id === viewerId));
    const shown = here.length > TOGETHER ? 3 : here.length;
    for (const r of here.slice(0, shown)) spots.push({ user_ids: [r.user_id], position: r.position });
    if (here.length > shown) spots.push({ user_ids: here.slice(shown).map((r) => r.user_id), position: here[here.length - 1].position });
  }
  return spots;
}

/**
 * CSS for how far along the line a photo's middle goes. The one ahead keeps their real place and
 * whoever is close behind steps back until the photos stand side by side; at the start of the
 * line, where there is no room behind, people line up forward instead. `gap` is a CSS length, so
 * the browser works it out for any width.
 */
export function raceLeft(spots: readonly RaceSpot[], index: number, gap: string): string {
  const behind = spots.slice(0, index + 1).map((s, i) => `${s.position}% - ${index - i} * ${gap}`);
  return `max(${spots.length - 1 - index} * ${gap}, min(${behind.join(", ")}))`;
}

export interface BoardRow {
  user_id: string;
  days_this_week: number;
  books_this_year: number;
  streak: number;
}

/** Most days read this week first, then longest streak, then books this year. */
export function rankBoard<T extends BoardRow>(rows: readonly T[]): T[] {
  return [...rows].sort(
    (a, b) => b.days_this_week - a.days_this_week || b.streak - a.streak || b.books_this_year - a.books_this_year,
  );
}
