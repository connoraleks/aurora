import { readdirSync, readFileSync, statSync } from "node:fs";
import { join } from "node:path";
import { fileURLToPath } from "node:url";
import { describe, expect, it } from "vitest";

/**
 * On iPhone a change that moves something goes through ios/Aurora/Design/Motion.swift
 * (`Motion.run`, `.settles(on:)`, `.fills`, `.rollsNumber`, `.swapsSymbol`, `.pops`), so the app
 * moves one way and stands still with Reduce Motion on. A bare `withAnimation` or
 * `.animation(…, value:)` with its own curve skips both.
 *
 * The readers (Reader, Comics) time their own page turns and are left out, as is Debug.
 */
const root = fileURLToPath(new URL("../../ios/Aurora", import.meta.url));

function swiftFiles(dir: string): string[] {
  return readdirSync(dir).flatMap((name) => {
    const path = join(dir, name);
    if (statSync(path).isDirectory()) return ["Debug", "Reader", "Comics"].includes(name) ? [] : swiftFiles(path);
    return name.endsWith(".swift") ? [path] : [];
  });
}

/** Files with a motion of their own, and why it is not one of the shared ones. */
const OWN_MOTION: Record<string, string> = {
  "Design/Motion.swift": "where the shared motions are made",
  "Design/FinishMomentViews.swift": "the finish moment's confetti and stamp, which check Reduce Motion themselves",
  "Achievements/AchievementViews.swift": "the trophy's card fading in and its stamp, which checks Reduce Motion itself",
  "App/AuroraApp.swift": "the fades of the launch screen",
  "Shelf/CurrentReadsBackdrop.swift": "the backdrop's covers fading in, which is a fade and not a move",
  "Design/AppThemeStore.swift": "the theme book's cover fading in behind the app",
  "Social/SocialHero.swift": "the backdrop's covers fading in",
  "Friends/FriendsView.swift": "the glow on a row a cheer led to, fading out",
  "Shelf/BookDrag.swift": "a drop target lighting up under a dragged book",
  "Shelf/BookcaseViews.swift": "a drop target lighting up under a dragged book",
};

/** What each of those files may hold, so a new bare animation in one of them still fails. */
const OWN_MOTION_COUNT: Record<string, number> = {
  "Design/Motion.swift": 2,
  "Design/FinishMomentViews.swift": 3,
  "Achievements/AchievementViews.swift": 3,
  "App/AuroraApp.swift": 4,
  "Shelf/CurrentReadsBackdrop.swift": 2,
  "Design/AppThemeStore.swift": 1,
  "Social/SocialHero.swift": 1,
  "Friends/FriendsView.swift": 2,
  "Shelf/BookDrag.swift": 2,
  "Shelf/BookcaseViews.swift": 2,
};

/**
 * Lines that animate by hand. A line that names a shared motion (`Motion.settle`) is not one,
 * and `$flag.animation()` on a Toggle's binding is the system's own motion.
 */
function bareAnimations(source: string): string[] {
  return source
    .split("\n")
    .filter((line) => !line.trim().startsWith("//"))
    .filter((line) => /\bwithAnimation\b|\.animation\((?!\))/.test(line) && !line.includes("Motion."));
}

describe("iPhone motion", () => {
  const found = new Map<string, number>();
  for (const path of swiftFiles(root)) {
    const count = bareAnimations(readFileSync(path, "utf8")).length;
    if (count > 0) found.set(path.slice(root.length + 1), count);
  }

  it("goes through Motion.swift, apart from the few with a motion of their own", () => {
    const offenders = [...found.keys()].filter((file) => !(file in OWN_MOTION));
    expect(offenders).toEqual([]);
  });

  it("adds no new bare animation to a file that has its own", () => {
    const grown = [...found].filter(([file, count]) => file in OWN_MOTION && count > OWN_MOTION_COUNT[file]);
    expect(grown).toEqual([]);
  });

  it("names no file that has lost its own motion", () => {
    expect(Object.keys(OWN_MOTION).filter((file) => !found.has(file))).toEqual([]);
    expect(Object.keys(OWN_MOTION_COUNT).sort()).toEqual(Object.keys(OWN_MOTION).sort());
  });
});
