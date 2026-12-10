// Club race line and leaderboard: shared rules for the website and the iPhone app
// (ios/Aurora/Clubs/RaceViews.swift mirrors these).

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

export interface RaceMarker {
  user_id: string;
  /** 0–100, where to draw them on the line. */
  position: number;
  /** 0 on the line; 1, 2… stacked above when people are close together. */
  stack: number;
}

/**
 * Places everyone on one line. People within `gap` percent of each other stack upwards
 * instead of covering one another; the leader of each cluster sits on the line.
 */
export function raceMarkers(rows: readonly RaceRow[], gap = 6): RaceMarker[] {
  const sorted = [...rows]
    .map((r) => ({ user_id: r.user_id, position: r.finished ? 100 : Math.min(100, Math.max(0, r.percent)) }))
    .sort((a, b) => b.position - a.position);
  const markers: RaceMarker[] = [];
  let anchor = Number.POSITIVE_INFINITY;
  let stack = 0;
  for (const r of sorted) {
    if (anchor - r.position < gap) {
      stack += 1;
    } else {
      anchor = r.position;
      stack = 0;
    }
    markers.push({ ...r, stack });
  }
  return markers;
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
