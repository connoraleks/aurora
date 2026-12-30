/**
 * Where a row held by hand goes in a list whose rows can be of different heights. `tall` is how
 * much of the list each row takes, the gap under it included. The iPhone's is `RowPlaces` in
 * ios/Aurora/Design/RankList.swift.
 */

/** Past a neighbor once over half of it. */
export function placeAt(from: number, moved: number, tall: number[]): number {
  const step = moved < 0 ? -1 : 1;
  let at = from;
  let left = Math.abs(moved);
  while (tall[at + step] !== undefined && left > tall[at + step] / 2) {
    at += step;
    left -= tall[at];
  }
  return at;
}

/** How far the row at `index` moves to make room for one `held` tall on its way between places. */
export function makesRoom(index: number, from: number, to: number, held: number): number {
  if (index > from && index <= to) return -held;
  if (index < from && index >= to) return held;
  return 0;
}

/** How far the row can go to be first, and to be last. */
export function reach(from: number, tall: number[]): { up: number; down: number } {
  const sum = (rows: number[]) => rows.reduce((a, b) => a + b, 0);
  return { up: sum(tall.slice(0, from)), down: sum(tall.slice(from + 1)) };
}

/** The list with the one at `from` moved to `to` (0 is first), or as it was when there's no such place. */
export function moveItem<T>(list: T[], from: number, to: number): T[] {
  if (from === to || from < 0 || to < 0 || from >= list.length || to >= list.length) return list;
  const next = [...list];
  next.splice(to, 0, ...next.splice(from, 1));
  return next;
}
