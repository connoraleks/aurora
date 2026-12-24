/**
 * Achievement names, descriptions and artwork. Thresholds and awarding live in the database
 * (public.achievements, sync_achievements), so the website and the iPhone app agree; this
 * file only says how each one reads. The iPhone app mirrors it in Achievements.swift.
 */

export type AchievementCategory = "milestones" | "range" | "social" | "competition" | "hidden";

export interface AchievementCopy {
  name: string;
  /** A symbol drawn in the middle of the stamp. */
  glyph: string;
  /** What reaching a level takes, e.g. "Finish 10 books". */
  goal: (threshold: number) => string;
}

const n = (value: number) => value.toLocaleString("en-US");
const plural = (count: number, one: string, many = `${one}s`) => `${n(count)} ${count === 1 ? one : many}`;

// Glyphs are drawn as text (font-display), never as colour emoji: the stamp appends U+FE0E.
export const ACHIEVEMENTS: Record<string, AchievementCopy> = {
  beginnings: { name: "Beginnings", glyph: "❧", goal: () => "Start your first book" },
  bookworm: { name: "Bookworm", glyph: "❦", goal: (t) => (t === 1 ? "Finish your first book" : `Finish ${plural(t, "book")}`) },
  page_turner: { name: "Page turner", glyph: "¶", goal: (t) => `Read ${n(t)} pages, in any format` },
  on_a_roll: { name: "On a roll", glyph: "✦", goal: (t) => `Read ${n(t)} days in a row` },
  ring_closer: { name: "Ring closer", glyph: "◎", goal: (t) => `Close your daily ring on ${plural(t, "day")}` },
  regular: { name: "Regular", glyph: "⁂", goal: (t) => `Read on 5 days a week, ${plural(t, "week")}` },
  goal_getter: { name: "Goal getter", glyph: "★", goal: () => "Reach your yearly reading goal" },
  overachiever: { name: "Overachiever", glyph: "✪", goal: () => "Beat your yearly goal by half again" },
  every_which_way: { name: "Every which way", glyph: "∴", goal: () => "Finish a book on paper, as an ebook and as an audiobook" },
  read_and_listen: { name: "Read and listen", glyph: "♪", goal: () => "Read and listen to the same book" },
  doorstopper: { name: "Doorstopper", glyph: "▮", goal: () => "Finish a book of 600 pages or more" },
  quick_read: { name: "Quick read", glyph: "➶", goal: () => "Finish a book under 150 pages" },
  time_traveller: { name: "Time traveler", glyph: "∞", goal: () => "Finish a book first published before 1900" },
  series_finisher: { name: "Series finisher", glyph: "≡", goal: () => "Finish every book in a series" },
  back_for_more: { name: "Back for more", glyph: "↺", goal: () => "Read a book again, start to finish" },
  explorer: { name: "Explorer", glyph: "✈", goal: (t) => `Finish books in ${n(t)} different genres` },
  critic: { name: "Critic", glyph: "✎", goal: (t) => (t === 1 ? "Write your first review" : `Write ${plural(t, "review")}`) },
  cheerleader: { name: "Cheerleader", glyph: "♥", goal: (t) => `Cheer your friends on ${plural(t, "time")}` },
  crowd_favourite: { name: "Crowd favorite", glyph: "❀", goal: (t) => `Get ${plural(t, "cheer")} from friends` },
  ready_for_book_club: { name: "Ready for book club", glyph: "☕", goal: () => "Finish the club read before the meeting" },
  perfect_attendance: {
    name: "Perfect attendance",
    glyph: "✓",
    goal: (t) => `Say you're going and finish the club read for ${plural(t, "meeting")}`,
  },
  conversation_starter: { name: "Conversation starter", glyph: "❝", goal: (t) => `Start ${plural(t, "discussion")} that get a reply` },
  matchmaker: { name: "Matchmaker", glyph: "⚭", goal: () => "A book from your club's wishlist overlap wins the vote" },
  kingmaker: { name: "Kingmaker", glyph: "♛", goal: () => "Nominate the book that wins a club vote" },
  recruiter: { name: "Recruiter", glyph: "✉", goal: () => "Invite someone who joins your club and shelves a book" },
  buddy_read: { name: "Buddy read", glyph: "⚯", goal: () => "Finish a book within a week of a friend" },
  founding_member: { name: "Founding member", glyph: "⌂", goal: () => "Join a club in its first month and stay a year" },
  pace_setter: { name: "Pace setter", glyph: "➤", goal: () => "Be furthest along in the club read when the meeting starts" },
  photo_finish: { name: "Photo finish", glyph: "◈", goal: () => "Finish a club read within an hour of another member" },
  league_champion: {
    name: "League champion",
    glyph: "♚",
    goal: (t) => (t === 1 ? "Finish a week on top of your friend league" : `Top your friend league for ${plural(t, "week")}`),
  },
  duelist: { name: "Duelist", glyph: "⚔", goal: (t) => (t === 1 ? "Win a duel" : `Win ${plural(t, "duel")}`) },
  good_sport: { name: "Good sport", glyph: "☺", goal: () => "Lose 5 duels and challenge someone again" },
  quest_party: { name: "Quest party", glyph: "⚑", goal: (t) => (t === 1 ? "Help your club complete a quest" : `Help your club complete ${plural(t, "quest")}`) },
  night_owl: { name: "Night owl", glyph: "☾", goal: () => "Read between midnight and 4 am" },
  early_bird: { name: "Early bird", glyph: "☀", goal: () => "Read between 4 and 6 am" },
  weekend_binge: { name: "Weekend binge", glyph: "✺", goal: (t) => `Read ${n(t)} pages over one weekend` },
  comeback: { name: "Comeback", glyph: "↻", goal: () => "Pick reading back up after a month away" },
  know_when_to_fold: { name: "Know when to fold", glyph: "⚑", goal: () => "Put down a book that wasn't for you" },
  new_year: { name: "New year, new shelf", glyph: "✧", goal: () => "Read on the first day of the year" },
};

export const CATEGORY_TITLES: Record<AchievementCategory, string> = {
  milestones: "Milestones",
  range: "Range",
  social: "Friends and clubs",
  competition: "Competition",
  hidden: "Surprises",
};

/** One row of public.achievement_board(). */
export interface BoardEntry {
  key: string;
  category: AchievementCategory;
  position: number;
  thresholds: number[];
  yearly: boolean;
  hidden: boolean;
  value: number;
  /** Levels reached, or years for yearly achievements. */
  levels: number[];
  earned_at: string | null;
  pinned: boolean;
}

export type Tone = "locked" | "bronze" | "silver" | "gold" | "aurora";

/** Colour of a stamp: the top level is aurora; one-off and yearly achievements are gold. */
export function tone(level: number, levelCount: number): Tone {
  if (level <= 0) return "locked";
  if (levelCount <= 1) return "gold";
  if (level >= levelCount) return "aurora";
  const tones: Tone[] = ["bronze", "silver", "gold"];
  return tones[Math.min(2, Math.floor(((level - 1) * 3) / (levelCount - 1)))];
}

export interface AchievementView {
  key: string;
  name: string;
  glyph: string;
  category: AchievementCategory;
  earned: boolean;
  /** Highest level reached (0 if none); for yearly ones, how many years. */
  level: number;
  levelCount: number;
  tone: Tone;
  /** What the next level takes, or null when every level is reached. */
  next: { goal: string; value: number; target: number; fraction: number } | null;
  /** What was earned, e.g. "Finish 10 books" or "2024, 2025". */
  earnedText: string | null;
  earnedAt: string | null;
  pinned: boolean;
}

export function describe(entry: BoardEntry): AchievementView {
  const copy = ACHIEVEMENTS[entry.key] ?? { name: entry.key, glyph: "✦", goal: () => "" };
  const levelCount = entry.yearly ? 1 : entry.thresholds.length;
  const level = entry.yearly ? entry.levels.length : (entry.levels.at(-1) ?? 0);
  const earned = level > 0;
  const nextThreshold = entry.yearly ? (earned ? null : 1) : (entry.thresholds[level] ?? null);
  const value = Number(entry.value);
  return {
    key: entry.key,
    name: copy.name,
    glyph: copy.glyph,
    category: entry.category,
    earned,
    level,
    levelCount,
    tone: entry.yearly ? (earned ? "gold" : "locked") : tone(level, levelCount),
    next:
      nextThreshold === null
        ? null
        : {
            goal: copy.goal(nextThreshold),
            value: Math.min(value, nextThreshold),
            target: nextThreshold,
            fraction: Math.max(0, Math.min(1, value / nextThreshold)),
          },
    earnedText: !earned
      ? null
      : entry.yearly
        ? `${copy.goal(1)}: ${entry.levels.join(", ")}`
        : copy.goal(entry.thresholds[level - 1]),
    earnedAt: entry.earned_at,
    pinned: entry.pinned,
  };
}

/**
 * The front of the trophy case: pinned ones first, then the most recently earned, then the
 * highest tiers, up to `count`.
 */
export function showcase(views: readonly AchievementView[], count = 3): AchievementView[] {
  const earned = views.filter((v) => v.earned);
  const rank = (v: AchievementView) => (v.tone === "aurora" ? 4 : v.tone === "gold" ? 3 : v.tone === "silver" ? 2 : 1);
  return [...earned]
    .sort(
      (a, b) =>
        Number(b.pinned) - Number(a.pinned) ||
        (b.earnedAt ?? "").localeCompare(a.earnedAt ?? "") ||
        rank(b) - rank(a),
    )
    .slice(0, count);
}

/**
 * The achievement closest to its next level, for an "almost there" nudge. Only counts ones at
 * least `minFraction` of the way, so the nudge means something.
 */
export function nearest(views: readonly AchievementView[], minFraction = 0): AchievementView | null {
  let best: AchievementView | null = null;
  for (const v of views) {
    if (!v.next || v.next.fraction <= 0 || v.next.fraction < minFraction || v.next.fraction >= 1 || v.category === "hidden") continue;
    if (!best || v.next.fraction > best.next!.fraction) best = v;
  }
  return best;
}

/** Text for an unlock: "Bookworm" or "Bookworm, Level 2". */
export function unlockTitle(key: string, level: number, levelCount: number, yearly: boolean): string {
  const name = ACHIEVEMENTS[key]?.name ?? key;
  if (yearly) return `${name} ${level}`;
  return levelCount > 1 && level > 1 ? `${name}, Level ${level}` : name;
}

/** A newly earned achievement level, as the unlock stamp shows it. */
export interface Unlock {
  key: string;
  level: number;
  levelCount: number;
  yearly: boolean;
  backfilled: boolean;
  /** What it took, e.g. "Finish 10 books". */
  text: string;
}

/** sync_achievements() rows (what the reader hasn't seen yet) with the catalog's thresholds. */
export function toUnlocks(
  unseen: { key: string; level: number; backfilled: boolean }[],
  catalog: { key: string; thresholds: number[]; yearly: boolean }[],
): Unlock[] {
  const byKey = new Map(catalog.map((a) => [a.key, a]));
  return unseen.map((u) => {
    const entry = byKey.get(u.key);
    const yearly = entry?.yearly ?? false;
    const threshold = yearly ? 1 : (entry?.thresholds[u.level - 1] ?? 1);
    return {
      key: u.key,
      level: u.level,
      levelCount: entry?.thresholds.length ?? 1,
      yearly,
      backfilled: u.backfilled,
      text: ACHIEVEMENTS[u.key]?.goal(threshold) ?? "",
    };
  });
}

/**
 * The unlocks not on screen yet or already closed. The database keeps returning an unlock until
 * it's marked seen, and checks run while a card is up, so the same one comes back a few times.
 * `announced` remembers what has been shown (it is added to here).
 */
export function newUnlocks(unseen: readonly Unlock[], announced: Set<string>): Unlock[] {
  return unseen.filter((u) => {
    const id = `${u.key}-${u.level}`;
    if (announced.has(id)) return false;
    announced.add(id);
    return true;
  });
}
