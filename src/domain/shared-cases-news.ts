import { compareVersions } from "./app-store-updates.mjs";
import { ask, type SharedCases } from "./shared-cases-ask";
import { popupFirst, popupOrder, releaseLabel, releasesToShow, type WhatsNewItem, type WhatsNewRelease } from "./whats-new";

// What's new, and which version is newer (shared-cases.ts says what these are for).

const item = (title: string, headline?: true): WhatsNewItem => ({ title, how: "How.", icon: "star", headline });
const release = (id: string, liveAt: string): WhatsNewRelease => ({ id, liveAt, items: [item(id)] });

/** Not in order, and with both kinds of id: a day's letter from before, and a time with a name. */
const RELEASES = [
  release("2026-12-12", "2026-12-12T12:00:00Z"),
  release("2026-12-29t18:00:00z-2026-12-29-search", "2026-12-29T18:00:00Z"),
  release("2026-12-20", "2026-12-20T12:00:00Z"),
  release("2026-12-29g", "2026-12-29T16:30:00.250Z"),
];

interface NewsQuestion {
  seenId?: string;
  joinedAt?: string;
  builtAt?: string;
  now: string;
}

const NEW_YEAR = "2026-12-31T00:00:00Z";
const list = (size: number, ...headlines: number[]) => Array.from({ length: size }, (_, n) => item(`${n}`, headlines.includes(n) || undefined));

export const NEWS_CASES: Record<string, SharedCases> = {
  "news-to-show": ask<{ releases: WhatsNewRelease[] } & NewsQuestion, string[]>(
    "src/domain/whats-new.ts",
    (
      [
        { now: NEW_YEAR },
        { now: NEW_YEAR, seenId: "2026-12-20" },
        { now: NEW_YEAR, seenId: "2026-12-29g" },
        { now: NEW_YEAR, seenId: "2026-12-29t18:00:00z-2026-12-29-search" },
        { now: NEW_YEAR, joinedAt: "2026-12-20T12:00:00Z" },
        { now: NEW_YEAR, joinedAt: "2026-12-20T11:59:59.999Z" },
        { now: NEW_YEAR, joinedAt: "2026-12-30T00:00:00+02:00" },
        { now: NEW_YEAR, builtAt: "2026-12-29T17:00:00Z" },
        { now: NEW_YEAR, builtAt: "2026-12-29T17:00:00Z", seenId: "2026-12-29g" },
        { now: NEW_YEAR, builtAt: "2027-02-01T00:00:00Z", seenId: "2026-12-12" },
        { now: "2026-12-29T17:00:00Z" },
        { now: "2027-01-26T12:00:00Z" },
        { now: "2027-01-26T12:00:01Z" },
        { now: "2027-06-01T00:00:00Z" },
      ] satisfies NewsQuestion[]
    ).map((question) => ({ releases: RELEASES, ...question })),
    ({ releases, seenId, joinedAt, builtAt, now }) =>
      releasesToShow(releases, { seenId: seenId ?? null, joinedAt: joinedAt ?? null, builtAt: builtAt ? new Date(builtAt) : null, now: new Date(now) }).map((r) => r.id),
  ),
  "news-first": ask("src/domain/whats-new.ts", [0, 1, 6, 7, 8, 9, 33], popupFirst),
  "news-order": ask("src/domain/whats-new.ts", [list(0), list(8, 5), list(9, 4, 7), list(9)], (items) => popupOrder(items).map((i) => i.title)),
  "news-label": ask("src/domain/whats-new.ts", ["2026-12-29T23:59:59Z", "2027-01-01T00:00:00Z", "2026-07-04T05:00:00.250Z", "2026-12-31T22:00:00-05:00"], (liveAt) => releaseLabel({ liveAt })),
  "version-compare": ask(
    "src/domain/app-store-updates.mjs",
    [["1.10.0", "1.9"], ["1.1", "1.1.0"], ["1.0.9", "1.1.0"], ["0.1", "0.1.1"], ["2", "1.99.99"], ["1.4.0", "1.4.0"]],
    ([a, b]) => Math.sign(compareVersions(a, b)),
  ),
};
