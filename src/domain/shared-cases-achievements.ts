import { ACHIEVEMENTS, CATEGORY_TITLES, describe, nearest, showcase, toUnlocks, unlockTitle, type AchievementCategory, type AchievementView, type BoardEntry } from "./achievements";
import { ask, type SharedCases } from "./shared-cases-ask";

// Achievements: what each is called and takes, how far along you are, which stand in front, and the
// words of a new one (shared-cases.ts says what these are for).

const row = (key: string, over: Partial<BoardEntry> = {}): BoardEntry => ({
  key,
  category: "milestones",
  position: 0,
  thresholds: [1],
  yearly: false,
  hidden: false,
  value: 0,
  levels: [],
  earned_at: null,
  pinned: false,
  ...over,
});
const at = (day: number) => `2026-12-${day}T10:00:00.5+00:00`;
const LEVELS = [1, 5, 1000, 5000];

const BOARD: BoardEntry[] = [
  // Each at its first level with the next ahead, and each at its last.
  ...Object.keys(ACHIEVEMENTS).flatMap((key) => [
    row(key, { thresholds: LEVELS, value: 2, levels: [1], earned_at: at(10) }),
    row(key, { value: 1, levels: [1], earned_at: at(10) }),
  ]),
  ...(Object.keys(CATEGORY_TITLES) as AchievementCategory[]).map((category) => row("bookworm", { category })),
  row("bookworm", { thresholds: LEVELS, value: 0 }),
  row("bookworm", { thresholds: LEVELS, value: 999.6, levels: [1, 2], earned_at: at(10), pinned: true }),
  row("bookworm", { thresholds: LEVELS, value: 1200, levels: [1, 2], earned_at: at(10) }),
  row("bookworm", { thresholds: LEVELS, value: 4000, levels: [1, 2, 3], earned_at: at(10) }),
  row("bookworm", { thresholds: LEVELS, value: 9000, levels: [1, 2, 3, 4], earned_at: at(10) }),
  row("page_turner", { thresholds: [1000, 10000, 100000], value: -3 }),
  row("on_a_roll", { thresholds: [7, 30], value: 7, levels: [1], earned_at: at(10) }),
  row("goal_getter", { yearly: true, value: 0.4 }),
  row("goal_getter", { yearly: true, value: 1, levels: [2025, 2026], earned_at: at(10) }),
  // One this version doesn't know.
  row("moon_reader", { thresholds: [1, 3], value: 1, levels: [1], earned_at: at(10) }),
  row("moon_reader"),
];

/** Without the website's glyph, which the apps draw their own of. */
function told({ key, name, category, earned, level, levelCount, tone, next, earnedText, earnedAt, pinned }: AchievementView) {
  return { key, name, category, earned, level, levelCount, tone, next, earnedText, earnedAt, pinned };
}

const earned = (key: string, over: Partial<BoardEntry> = {}) => row(key, { value: 1, levels: [1], earned_at: at(10), ...over });
const FRONTS: BoardEntry[][] = [
  [],
  [row("critic"), earned("beginnings")],
  [earned("beginnings"), earned("critic", { earned_at: at(12) }), earned("explorer", { earned_at: at(11) }), earned("regular", { earned_at: at(13) })],
  [earned("critic", { earned_at: at(12) }), earned("beginnings", { pinned: true }), earned("explorer", { earned_at: at(11) }), earned("regular", { earned_at: at(9), pinned: true })],
  // On one day: gold before silver before bronze, and the last level before all.
  [
    earned("bookworm", { thresholds: LEVELS, levels: [1] }),
    earned("critic", { thresholds: LEVELS, levels: [1, 2] }),
    earned("beginnings"),
    earned("cheerleader", { thresholds: LEVELS, levels: [1, 2, 3, 4] }),
  ],
  [earned("bookworm"), earned("critic"), earned("beginnings"), earned("explorer")],
];

const toward = (key: string, value: number, over: Partial<BoardEntry> = {}) => row(key, { thresholds: [100], value, ...over });
const NEAR: BoardEntry[][] = [
  [],
  [toward("critic", 49.9), toward("explorer", 0)],
  [toward("critic", 50)],
  [toward("critic", 50), toward("explorer", 80), toward("regular", 80), toward("beginnings", 100)],
  [toward("night_owl", 90, { category: "hidden" }), toward("critic", 60)],
  [earned("beginnings"), row("goal_getter", { yearly: true, value: 0.75 }), row("overachiever", { yearly: true, value: 1, levels: [2026], earned_at: at(10) })],
];

const CATALOG = [
  { key: "bookworm", thresholds: [1, 10, 25], yearly: false },
  { key: "goal_getter", thresholds: [1], yearly: true },
  { key: "beginnings", thresholds: [1], yearly: false },
  { key: "moon_reader", thresholds: [1, 3], yearly: false },
];
const UNSEEN = [
  { key: "bookworm", level: 1, backfilled: false },
  { key: "bookworm", level: 2, backfilled: true },
  { key: "bookworm", level: 9, backfilled: false },
  { key: "goal_getter", level: 2026, backfilled: false },
  { key: "beginnings", level: 1, backfilled: true },
  { key: "moon_reader", level: 2, backfilled: false },
  // Not in the catalog.
  { key: "critic", level: 2, backfilled: false },
  { key: "sun_reader", level: 1, backfilled: false },
];

export const ACHIEVEMENTS_CASES: Record<string, SharedCases> = {
  achievements: ask("src/domain/achievements.ts", BOARD, (entry) => told(describe(entry))),
  "achievement-kinds": ask("src/domain/achievements.ts", Object.keys(CATEGORY_TITLES) as AchievementCategory[], (kind) => CATEGORY_TITLES[kind]),
  "achievement-front": ask("src/domain/achievements.ts", FRONTS, (board) => showcase(board.map(describe)).map((v) => v.key)),
  "achievement-nearest": ask("src/domain/achievements.ts", NEAR, (board) => nearest(board.map(describe), 0.5)?.key ?? null),
  "achievement-unlock": ask("src/domain/achievements.ts", [{ unseen: UNSEEN, catalog: CATALOG }], ({ unseen, catalog }) =>
    toUnlocks(unseen, catalog).map((u) => ({ title: unlockTitle(u.key, u.level, u.levelCount, u.yearly), text: u.text, backfilled: u.backfilled })),
  ),
};
